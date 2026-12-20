/* Infrastructure Plan and Policy Compliance Evaluator | Infrastructure as Code | PostgreSQL 14+ */
CREATE SCHEMA IF NOT EXISTS day_114_infrastructure_as_code;
CREATE TABLE IF NOT EXISTS day_114_infrastructure_as_code.assessments(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,subject VARCHAR(120) UNIQUE NOT NULL,
 topic VARCHAR(120) NOT NULL,description TEXT NOT NULL,created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS day_114_infrastructure_as_code.checks(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id BIGINT NOT NULL REFERENCES day_114_infrastructure_as_code.assessments(id) ON DELETE CASCADE,
 check_type VARCHAR(10) NOT NULL CHECK(check_type IN('metric','control')),
 check_name VARCHAR(120) NOT NULL,observed NUMERIC(18,4),operator VARCHAR(2),target NUMERIC(18,4),
 passed BOOLEAN NOT NULL,rationale TEXT NOT NULL,verified_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
 CHECK((check_type='metric' AND observed IS NOT NULL AND operator IN('<','<=','==','>=','>') AND target IS NOT NULL)
 OR(check_type='control' AND observed IS NULL AND operator IS NULL AND target IS NULL)),
 CHECK(check_type<>'metric' OR CASE operator WHEN '<' THEN observed<target WHEN '<=' THEN observed<=target
 WHEN '==' THEN observed=target WHEN '>=' THEN observed>=target WHEN '>' THEN observed>target END=passed),
 UNIQUE(assessment_id,check_name));
CREATE INDEX IF NOT EXISTS idx_114_checks_assessment ON day_114_infrastructure_as_code.checks(assessment_id);
CREATE OR REPLACE FUNCTION day_114_infrastructure_as_code.evaluate(p_id BIGINT)
RETURNS TABLE(id BIGINT,subject VARCHAR,topic VARCHAR,total BIGINT,passed BIGINT,score NUMERIC,status TEXT,failures JSONB)
LANGUAGE SQL STABLE AS $$
 SELECT a.id,a.subject,a.topic,COUNT(k.id),COUNT(k.id) FILTER(WHERE k.passed),
 COALESCE(ROUND(100.0*COUNT(k.id) FILTER(WHERE k.passed)/NULLIF(COUNT(k.id),0),2),0),
 CASE WHEN COUNT(k.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(k.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END,
 COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('check',k.check_name,'reason',k.rationale)) FILTER(WHERE k.id IS NOT NULL AND NOT k.passed),'[]'::JSONB)
 FROM day_114_infrastructure_as_code.assessments a LEFT JOIN day_114_infrastructure_as_code.checks k ON k.assessment_id=a.id
 WHERE a.id=p_id GROUP BY a.id,a.subject,a.topic;
$$;
INSERT INTO day_114_infrastructure_as_code.assessments(subject,topic,description)VALUES("Production platform review","Infrastructure as Code","A pre-apply infrastructure plan assessment that reports policy violations and control gaps.")
ON CONFLICT(subject)DO UPDATE SET topic=EXCLUDED.topic,description=EXCLUDED.description;
INSERT INTO day_114_infrastructure_as_code.checks(assessment_id,check_type,check_name,observed,operator,target,passed,rationale)
SELECT a.id,v.* FROM day_114_infrastructure_as_code.assessments a CROSS JOIN(VALUES
('metric',"public_storage_resources",1,"==",0,false,"Public storage resources should be explicitly approved and protected by access policy."),
('metric',"unencrypted_resources",0,"==",0,true,"Data stores and communication paths must use the required encryption controls."),
('metric',"unapproved_changes",1,"==",0,false,"Every infrastructure change must be linked to an authorized review and change record."),
('metric',"drifted_resources",3,"==",0,false,"Unexpected live changes should be reconciled before the next deployment."),
('control',"plan_reviewed_before_apply",NULL,NULL,NULL,true,"Review the generated plan before making infrastructure changes."),
('control',"policy_as_code_checks_enabled",NULL,NULL,NULL,true,"Evaluate security and compliance rules automatically in the pipeline."),
('control',"remote_state_encrypted_and_locked",NULL,NULL,NULL,true,"Protect state confidentiality and prevent concurrent state corruption."),
('control',"secret_scanning_enabled_for_templates",NULL,NULL,NULL,false,"Detect embedded credentials and sensitive values before a plan is applied."),
('control',"module_versions_are_pinned",NULL,NULL,NULL,true,"Pin reusable module versions to make infrastructure changes reproducible.")
)v(check_type,check_name,observed,operator,target,passed,rationale)
WHERE a.subject="Production platform review"
ON CONFLICT(assessment_id,check_name)DO UPDATE SET check_type=EXCLUDED.check_type,observed=EXCLUDED.observed,
operator=EXCLUDED.operator,target=EXCLUDED.target,passed=EXCLUDED.passed,rationale=EXCLUDED.rationale,verified_at=CURRENT_TIMESTAMP;
CREATE OR REPLACE VIEW day_114_infrastructure_as_code.report AS SELECT a.id,a.subject,a.topic,COUNT(k.id) total,
COUNT(k.id) FILTER(WHERE k.passed) passed,
COALESCE(ROUND(100.0*COUNT(k.id) FILTER(WHERE k.passed)/NULLIF(COUNT(k.id),0),2),0) score,
CASE WHEN COUNT(k.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(k.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END status
FROM day_114_infrastructure_as_code.assessments a LEFT JOIN day_114_infrastructure_as_code.checks k ON k.assessment_id=a.id GROUP BY a.id,a.subject,a.topic;
SELECT * FROM day_114_infrastructure_as_code.report WHERE subject="Production platform review";
SELECT e.failures FROM day_114_infrastructure_as_code.assessments a CROSS JOIN LATERAL day_114_infrastructure_as_code.evaluate(a.id)e WHERE a.subject="Production platform review";
