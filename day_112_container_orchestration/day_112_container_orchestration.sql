/*
 * Kubernetes Workload Deployment Readiness Evaluator | Container Orchestration
 * PostgreSQL 14+ evidence store and scoring function.
 */
CREATE SCHEMA IF NOT EXISTS day_112_container_orchestration;
CREATE TABLE IF NOT EXISTS day_112_container_orchestration.assessments(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 subject VARCHAR(120) NOT NULL UNIQUE CHECK(length(btrim(subject))>0),
 topic VARCHAR(120) NOT NULL, description TEXT NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS day_112_container_orchestration.checks(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id BIGINT NOT NULL REFERENCES day_112_container_orchestration.assessments(id) ON DELETE CASCADE,
 check_type VARCHAR(10) NOT NULL CHECK(check_type IN('metric','control')),
 check_name VARCHAR(120) NOT NULL,
 observed NUMERIC(18,4), operator VARCHAR(2), target NUMERIC(18,4),
 passed BOOLEAN NOT NULL, rationale TEXT NOT NULL,
 verified_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CHECK((check_type='metric' AND observed IS NOT NULL AND operator IN('<','<=','==','>=','>') AND target IS NOT NULL)
    OR (check_type='control' AND observed IS NULL AND operator IS NULL AND target IS NULL)),
 CHECK(check_type<>'metric' OR
    CASE operator WHEN '<' THEN observed<target WHEN '<=' THEN observed<=target
      WHEN '==' THEN observed=target WHEN '>=' THEN observed>=target WHEN '>' THEN observed>target END = passed),
 UNIQUE(assessment_id,check_name)
);
CREATE INDEX IF NOT EXISTS idx_112_checks_assessment ON day_112_container_orchestration.checks(assessment_id);
CREATE INDEX IF NOT EXISTS idx_112_checks_failed ON day_112_container_orchestration.checks(assessment_id,passed) WHERE passed=FALSE;

CREATE OR REPLACE FUNCTION day_112_container_orchestration.evaluate(p_id BIGINT)
RETURNS TABLE(assessment_id BIGINT,subject VARCHAR,topic VARCHAR,total_checks BIGINT,
 passed_checks BIGINT,score_percent NUMERIC,status TEXT,failed_checks JSONB)
LANGUAGE SQL STABLE AS $$
 SELECT a.id,a.subject,a.topic,COUNT(ch.id),COUNT(ch.id) FILTER(WHERE ch.passed),
   COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0),
   CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END,
   COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('name',ch.check_name,'type',ch.check_type,'rationale',ch.rationale))
       FILTER(WHERE ch.id IS NOT NULL AND NOT ch.passed),'[]'::JSONB)
 FROM day_112_container_orchestration.assessments a LEFT JOIN day_112_container_orchestration.checks ch ON ch.assessment_id=a.id
 WHERE a.id=p_id GROUP BY a.id,a.subject,a.topic;
$$;

INSERT INTO day_112_container_orchestration.assessments(subject,topic,description)
VALUES("Production platform review","Container Orchestration","A Kubernetes deployment-readiness evaluator using workload metrics and cluster-control evidence.")
ON CONFLICT(subject) DO UPDATE SET topic=EXCLUDED.topic,description=EXCLUDED.description;

INSERT INTO day_112_container_orchestration.checks(assessment_id,check_type,check_name,observed,operator,target,passed,rationale)
SELECT a.id,v.check_type,v.check_name,v.observed,v.operator,v.target,v.passed,v.rationale
FROM day_112_container_orchestration.assessments a
CROSS JOIN (VALUES
        ('metric',"desired_replicas",3,">=",3,true,"The workload should have the minimum number of replicas required by its availability design."),
        ('metric',"unavailable_replicas",0,"==",0,true,"The rollout should not leave replicas unavailable at the assessment point."),
        ('metric',"containers_with_resource_limits_pct",92,">=",100,false,"All production containers should have resource limits to constrain noisy-neighbour effects."),
        ('metric',"readiness_probe_coverage_pct",100,">=",100,true,"Traffic should be sent only to pods that have passed readiness checks."),
        ('control',"service_accounts_use_least_privilege",NULL,NULL,NULL,true,"Avoid default or broadly privileged service accounts."),
        ('control',"network_policies_restrict_traffic",NULL,NULL,NULL,false,"Define allowed ingress and egress paths between namespaces and workloads."),
        ('control',"pod_security_context_configured",NULL,NULL,NULL,true,"Set non-root execution and drop unnecessary Linux capabilities."),
        ('control',"pod_disruption_budget_defined",NULL,NULL,NULL,true,"Protect minimum service capacity during voluntary disruptions."),
        ('control',"rolling_update_and_rollback_tested",NULL,NULL,NULL,true,"Verify rollout health checks and a tested rollback path.")
) AS v(check_type,check_name,observed,operator,target,passed,rationale)
WHERE a.subject="Production platform review"
ON CONFLICT(assessment_id,check_name) DO UPDATE SET
 check_type=EXCLUDED.check_type,observed=EXCLUDED.observed,operator=EXCLUDED.operator,
 target=EXCLUDED.target,passed=EXCLUDED.passed,rationale=EXCLUDED.rationale,verified_at=CURRENT_TIMESTAMP;

CREATE OR REPLACE VIEW day_112_container_orchestration.assessment_report AS
SELECT a.id,a.subject,a.topic,COUNT(ch.id) total_checks,
 COUNT(ch.id) FILTER(WHERE ch.passed) passed_checks,
 COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0) score_percent,
 CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END status
FROM day_112_container_orchestration.assessments a LEFT JOIN day_112_container_orchestration.checks ch ON ch.assessment_id=a.id
GROUP BY a.id,a.subject,a.topic;

SELECT * FROM day_112_container_orchestration.assessment_report WHERE subject="Production platform review";
SELECT r.failed_checks FROM day_112_container_orchestration.assessments a
CROSS JOIN LATERAL day_112_container_orchestration.evaluate(a.id) r WHERE a.subject="Production platform review";
