/*
 * Container Image and Runtime Configuration Assessor | Containerization
 * PostgreSQL 14+ evidence store and scoring function.
 */
CREATE SCHEMA IF NOT EXISTS day_111_containerization;
CREATE TABLE IF NOT EXISTS day_111_containerization.assessments(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 subject VARCHAR(120) NOT NULL UNIQUE CHECK(length(btrim(subject))>0),
 topic VARCHAR(120) NOT NULL, description TEXT NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS day_111_containerization.checks(
 id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id BIGINT NOT NULL REFERENCES day_111_containerization.assessments(id) ON DELETE CASCADE,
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
CREATE INDEX IF NOT EXISTS idx_111_checks_assessment ON day_111_containerization.checks(assessment_id);
CREATE INDEX IF NOT EXISTS idx_111_checks_failed ON day_111_containerization.checks(assessment_id,passed) WHERE passed=FALSE;

CREATE OR REPLACE FUNCTION day_111_containerization.evaluate(p_id BIGINT)
RETURNS TABLE(assessment_id BIGINT,subject VARCHAR,topic VARCHAR,total_checks BIGINT,
 passed_checks BIGINT,score_percent NUMERIC,status TEXT,failed_checks JSONB)
LANGUAGE SQL STABLE AS $$
 SELECT a.id,a.subject,a.topic,COUNT(ch.id),COUNT(ch.id) FILTER(WHERE ch.passed),
   COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0),
   CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END,
   COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('name',ch.check_name,'type',ch.check_type,'rationale',ch.rationale))
       FILTER(WHERE ch.id IS NOT NULL AND NOT ch.passed),'[]'::JSONB)
 FROM day_111_containerization.assessments a LEFT JOIN day_111_containerization.checks ch ON ch.assessment_id=a.id
 WHERE a.id=p_id GROUP BY a.id,a.subject,a.topic;
$$;

INSERT INTO day_111_containerization.assessments(subject,topic,description)
VALUES("Production platform review","Containerization","A container release assessment combining image measurements with runtime-hardening controls.")
ON CONFLICT(subject) DO UPDATE SET topic=EXCLUDED.topic,description=EXCLUDED.description;

INSERT INTO day_111_containerization.checks(assessment_id,check_type,check_name,observed,operator,target,passed,rationale)
SELECT a.id,v.check_type,v.check_name,v.observed,v.operator,v.target,v.passed,v.rationale
FROM day_111_containerization.assessments a
CROSS JOIN (VALUES
        ('metric',"critical_vulnerabilities",0,"==",0,true,"No unresolved critical image vulnerability should be accepted by the standard release gate."),
        ('metric',"high_vulnerabilities",2,"==",0,false,"High-severity findings need remediation or formally approved, time-bound exceptions."),
        ('metric',"image_age_days",12,"<=",30,true,"Images should be rebuilt regularly to incorporate base-image and package updates."),
        ('metric',"image_layers_mb",185,"<=",250,true,"A sensible image-size budget reduces transfer time and unnecessary software."),
        ('control',"base_image_pinned_by_digest",NULL,NULL,NULL,true,"Use an immutable image digest so builds do not silently change when a tag moves."),
        ('control',"container_runs_as_non_root",NULL,NULL,NULL,true,"Avoid running application processes with root privileges."),
        ('control',"read_only_root_filesystem_enabled",NULL,NULL,NULL,true,"Make the root filesystem read-only where the workload permits it."),
        ('control',"health_check_defined",NULL,NULL,NULL,true,"Expose a meaningful health signal for runtime supervision."),
        ('control',"secrets_excluded_from_image",NULL,NULL,NULL,false,"Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments.")
) AS v(check_type,check_name,observed,operator,target,passed,rationale)
WHERE a.subject="Production platform review"
ON CONFLICT(assessment_id,check_name) DO UPDATE SET
 check_type=EXCLUDED.check_type,observed=EXCLUDED.observed,operator=EXCLUDED.operator,
 target=EXCLUDED.target,passed=EXCLUDED.passed,rationale=EXCLUDED.rationale,verified_at=CURRENT_TIMESTAMP;

CREATE OR REPLACE VIEW day_111_containerization.assessment_report AS
SELECT a.id,a.subject,a.topic,COUNT(ch.id) total_checks,
 COUNT(ch.id) FILTER(WHERE ch.passed) passed_checks,
 COALESCE(ROUND(100.0*COUNT(ch.id) FILTER(WHERE ch.passed)/NULLIF(COUNT(ch.id),0),2),0) score_percent,
 CASE WHEN COUNT(ch.id)=0 THEN 'NO_EVIDENCE' WHEN BOOL_AND(ch.passed) THEN 'PASS' ELSE 'ACTION_REQUIRED' END status
FROM day_111_containerization.assessments a LEFT JOIN day_111_containerization.checks ch ON ch.assessment_id=a.id
GROUP BY a.id,a.subject,a.topic;

SELECT * FROM day_111_containerization.assessment_report WHERE subject="Production platform review";
SELECT r.failed_checks FROM day_111_containerization.assessments a
CROSS JOIN LATERAL day_111_containerization.evaluate(a.id) r WHERE a.subject="Production platform review";
