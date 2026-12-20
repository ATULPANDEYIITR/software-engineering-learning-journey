/* DevSecOps Pipeline Security Gate Evaluator | DevSecOps | PostgreSQL 14+ */
CREATE SCHEMA IF NOT EXISTS day_115_devsecops;
CREATE TABLE IF NOT EXISTS day_115_devsecops.assessments(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,subject VARCHAR(120) UNIQUE NOT NULL,
 topic VARCHAR(120) NOT NULL,description TEXT NOT NULL,created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS day_115_devsecops.checks(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id BIGINT NOT NULL REFERENCES day_115_devsecops.assessments(id) ON DELETE CASCADE,
 check_type VARCHAR(10) NOT NULL CHECK(check_type IN('metric','control')),
 check_name VARCHAR(120) NOT NULL,observed NUMERIC(18,4),operator VARCHAR(2),target NUMERIC(18,4),
 passed BOOLEAN NOT NULL,rationale TEXT NOT NULL,verified_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
 CHECK((check_type='metric' AND observed IS NOT NULL AND operator IN('<','<=','==','>=','>') AND target IS NOT NULL)
 OR(check_type='control' AND observed IS NULL AND operator IS NULL AND target IS NULL)),
 CHECK(check_type<>'metric' OR CASE operator WHEN '<' THEN observed<target WHEN '<=' THEN observed<=target
 WHEN '==' THEN observed=target WHEN '>=' THEN observed>=target WHEN '>' THEN observed>target END=passed),
 UNIQUE(assessment_id,check_name));
CREATE INDEX IF NOT EXISTS idx_115_checks_assessment ON day_115_devsecops.checks(assessment_id);
CREATE OR REPLACE FUNCTION day_115_devsecops.evaluate(p_id BIGINT)
RETURNS TABLE(id BIGINT,subject VARCHAR,topic VARCHAR,total BIGINT,passed BIGINT,score NUMERIC,status TEXT,failures JSONB)
LANGUAGE SQL STABLE AS $$
 SELECT a.id,a.subject,a.topic,COUNT(k.id),COUNT(k.id) FILTER(WHERE k.passed),
 COALESCE(ROUND(100.0*COUNT(k.id) FILTER(WHERE k.passed)/NULLIF(COUNT(k.id),0),2),0),
 CASE WHEN COUNT(k.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(k.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END,
 COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('check',k.check_name,'reason',k.rationale)) FILTER(WHERE k.id IS NOT NULL AND NOT k.passed),'[]'::JSONB)
 FROM day_115_devsecops.assessments a LEFT JOIN day_115_devsecops.checks k ON k.assessment_id=a.id
 WHERE a.id=p_id GROUP BY a.id,a.subject,a.topic;
$$;
INSERT INTO day_115_devsecops.assessments(subject,topic,description)VALUES("Production platform review","DevSecOps","A pipeline release gate that combines security and quality metrics with verifiable supply-chain controls.")
ON CONFLICT(subject)DO UPDATE SET topic=EXCLUDED.topic,description=EXCLUDED.description;
INSERT INTO day_115_devsecops.checks(assessment_id,check_type,check_name,observed,operator,target,passed,rationale)
SELECT a.id,v.* FROM day_115_devsecops.assessments a CROSS JOIN(VALUES
('metric',"unresolved_critical_security_findings",0,"==",0,true,"Critical security findings must block a release unless an approved emergency exception exists."),
('metric',"automated_test_pass_pct",98,">=",95,true,"The build should meet the agreed automated test pass threshold."),
('metric',"unresolved_high_dependency_vulnerabilities",2,"==",0,false,"High-risk vulnerable dependencies require remediation or a documented exception."),
('metric',"build_provenance_coverage_pct",100,">=",100,true,"Released artifacts should be traceable to a controlled source revision and build process."),
('control',"static_application_security_testing_enabled",NULL,NULL,NULL,true,"Run and triage static application security testing in the pipeline."),
('control',"secret_scanning_enabled",NULL,NULL,NULL,true,"Detect credentials before they enter repository history or artifacts."),
('control',"software_bill_of_materials_generated",NULL,NULL,NULL,true,"Generate and retain an SBOM for each release artifact."),
('control',"release_artifacts_signed_and_verified",NULL,NULL,NULL,false,"Sign build outputs and verify signatures before deployment."),
('control',"branch_protection_and_required_reviews_enabled",NULL,NULL,NULL,true,"Require controlled review and status checks before protected branch changes.")
)v(check_type,check_name,observed,operator,target,passed,rationale)
WHERE a.subject="Production platform review"
ON CONFLICT(assessment_id,check_name)DO UPDATE SET check_type=EXCLUDED.check_type,observed=EXCLUDED.observed,
operator=EXCLUDED.operator,target=EXCLUDED.target,passed=EXCLUDED.passed,rationale=EXCLUDED.rationale,verified_at=CURRENT_TIMESTAMP;
CREATE OR REPLACE VIEW day_115_devsecops.report AS SELECT a.id,a.subject,a.topic,COUNT(k.id) total,
COUNT(k.id) FILTER(WHERE k.passed) passed,
COALESCE(ROUND(100.0*COUNT(k.id) FILTER(WHERE k.passed)/NULLIF(COUNT(k.id),0),2),0) score,
CASE WHEN COUNT(k.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(k.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END status
FROM day_115_devsecops.assessments a LEFT JOIN day_115_devsecops.checks k ON k.assessment_id=a.id GROUP BY a.id,a.subject,a.topic;
SELECT * FROM day_115_devsecops.report WHERE subject="Production platform review";
SELECT e.failures FROM day_115_devsecops.assessments a CROSS JOIN LATERAL day_115_devsecops.evaluate(a.id)e WHERE a.subject="Production platform review";
