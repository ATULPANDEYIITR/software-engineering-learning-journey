/*
 * Cloud-Native Service Readiness and Resilience Evaluator | Cloud-Native Engineering
 * PostgreSQL 14+ evidence store and scoring function.
 */
CREATE SCHEMA IF NOT EXISTS day_113_cloud_native_engineering;
CREATE TABLE IF NOT EXISTS day_113_cloud_native_engineering.assessments(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 subject VARCHAR(120) NOT NULL UNIQUE CHECK(length(btrim(subject))>0),
 topic VARCHAR(120) NOT NULL, description TEXT NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS day_113_cloud_native_engineering.checks(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id BIGINT NOT NULL REFERENCES day_113_cloud_native_engineering.assessments(id) ON DELETE CASCADE,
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
CREATE INDEX IF NOT EXISTS idx_113_checks_assessment ON day_113_cloud_native_engineering.checks(assessment_id);
CREATE INDEX IF NOT EXISTS idx_113_checks_failed ON day_113_cloud_native_engineering.checks(assessment_id,passed) WHERE passed=FALSE;

CREATE OR REPLACE FUNCTION day_113_cloud_native_engineering.evaluate(p_id BIGINT)
RETURNS TABLE(assessment_id BIGINT,subject VARCHAR,topic VARCHAR,total_checks BIGINT,
 passed_checks BIGINT,score_percent NUMERIC,status TEXT,failed_checks JSONB)
LANGUAGE SQL STABLE AS $$
 SELECT a.id,a.subject,a.topic,COUNT(ch.id),COUNT(ch.id) FILTER(WHERE ch.passed),
   COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0),
   CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END,
   COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('name',ch.check_name,'type',ch.check_type,'rationale',ch.rationale))
       FILTER(WHERE ch.id IS NOT NULL AND NOT ch.passed),'[]'::JSONB)
 FROM day_113_cloud_native_engineering.assessments a LEFT JOIN day_113_cloud_native_engineering.checks ch ON ch.assessment_id=a.id
 WHERE a.id=p_id GROUP BY a.id,a.subject,a.topic;
$$;

INSERT INTO day_113_cloud_native_engineering.assessments(subject,topic,description)
VALUES("Production platform review","Cloud-Native Engineering","A service-readiness model that evaluates cloud-native operational capabilities alongside measurable elasticity and recovery targets.")
ON CONFLICT(subject) DO UPDATE SET topic=EXCLUDED.topic,description=EXCLUDED.description;

INSERT INTO day_113_cloud_native_engineering.checks(assessment_id,check_type,check_name,observed,operator,target,passed,rationale)
SELECT a.id,v.check_type,v.check_name,v.observed,v.operator,v.target,v.passed,v.rationale
FROM day_113_cloud_native_engineering.assessments a
CROSS JOIN (VALUES
        ('metric',"maximum_autoscaling_instances",8,">=",5,true,"The configured scale range should support forecast peak demand with headroom."),
        ('metric',"dependency_recovery_seconds",42,"<=",60,true,"The service should recover from a transient dependency failure within the agreed budget."),
        ('metric',"monthly_cost_estimate",12800,"<=",15000,true,"The design should remain within the approved cost envelope under the stated workload."),
        ('metric',"availability_zones_used",2,">=",2,true,"Critical components should span independent failure zones where supported."),
        ('control',"managed_database_backup_and_restore_verified",NULL,NULL,NULL,true,"Confirm managed backup retention and perform restoration exercises."),
        ('control',"autoscaling_signal_is_meaningful",NULL,NULL,NULL,true,"Scale on suitable workload signals rather than CPU alone when CPU is not the limiting resource."),
        ('control',"timeouts_retries_and_backoff_configured",NULL,NULL,NULL,true,"Use bounded timeouts, capped retries, and backoff to avoid retry storms."),
        ('control',"logs_metrics_and_traces_correlated",NULL,NULL,NULL,true,"Use consistent service identity and trace context across dependencies."),
        ('control',"data_residency_and_region_constraints_reviewed",NULL,NULL,NULL,false,"Validate data location, cross-region transfer, and service availability obligations.")
) AS v(check_type,check_name,observed,operator,target,passed,rationale)
WHERE a.subject="Production platform review"
ON CONFLICT(assessment_id,check_name) DO UPDATE SET
 check_type=EXCLUDED.check_type,observed=EXCLUDED.observed,operator=EXCLUDED.operator,
 target=EXCLUDED.target,passed=EXCLUDED.passed,rationale=EXCLUDED.rationale,verified_at=CURRENT_TIMESTAMP;

CREATE OR REPLACE VIEW day_113_cloud_native_engineering.assessment_report AS
SELECT a.id,a.subject,a.topic,COUNT(ch.id) total_checks,
 COUNT(ch.id) FILTER(WHERE ch.passed) passed_checks,
 COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0) score_percent,
 CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END status
FROM day_113_cloud_native_engineering.assessments a LEFT JOIN day_113_cloud_native_engineering.checks ch ON ch.assessment_id=a.id
GROUP BY a.id,a.subject,a.topic;

SELECT * FROM day_113_cloud_native_engineering.assessment_report WHERE subject="Production platform review";
SELECT r.failed_checks FROM day_113_cloud_native_engineering.assessments a
CROSS JOIN LATERAL day_113_cloud_native_engineering.evaluate(a.id) r WHERE a.subject="Production platform review";
