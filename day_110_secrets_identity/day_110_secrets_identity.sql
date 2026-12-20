/*
 * Identity Access and Secret Lifecycle Auditor
 * Topic: Secrets and Identity
 * PostgreSQL 14+
 *
 * This script creates a small evidence register, inserts repeatable sample
 * checks, and exposes a function and view for assessment reporting.
 * It does not connect to external security or cloud services.
 */

CREATE SCHEMA IF NOT EXISTS day_110_secrets_identity;

CREATE TABLE IF NOT EXISTS day_110_secrets_identity.assessments (
    assessment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subject VARCHAR(120) NOT NULL UNIQUE,
    topic VARCHAR(120) NOT NULL,
    description TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT subject_not_blank CHECK (length(btrim(subject)) > 0)
);

CREATE TABLE IF NOT EXISTS day_110_secrets_identity.assessment_checks (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    assessment_id BIGINT NOT NULL REFERENCES day_110_secrets_identity.assessments(assessment_id)
        ON DELETE CASCADE,
    check_type VARCHAR(10) NOT NULL
        CHECK (check_type IN ('metric', 'control')),
    check_name VARCHAR(120) NOT NULL,
    observed_value NUMERIC(18, 4),
    comparison_operator VARCHAR(2),
    target_value NUMERIC(18, 4),
    passed BOOLEAN NOT NULL,
    rationale TEXT NOT NULL,
    verified_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT valid_check_evidence CHECK (
        (check_type = 'metric'
            AND observed_value IS NOT NULL
            AND comparison_operator IN ('<', '<=', '==', '>=', '>')
            AND target_value IS NOT NULL)
        OR
        (check_type = 'control'
            AND observed_value IS NULL
            AND comparison_operator IS NULL
            AND target_value IS NULL)
    ),
    CONSTRAINT metric_result_matches_comparison CHECK (
        check_type <> 'metric'
        OR CASE comparison_operator
            WHEN '<' THEN observed_value < target_value
            WHEN '<=' THEN observed_value <= target_value
            WHEN '==' THEN observed_value = target_value
            WHEN '>=' THEN observed_value >= target_value
            WHEN '>' THEN observed_value > target_value
           END = passed
    ),
    CONSTRAINT one_named_check_per_assessment UNIQUE (assessment_id, check_name)
);

CREATE INDEX IF NOT EXISTS idx_assessment_checks_assessment
    ON day_110_secrets_identity.assessment_checks(assessment_id);

CREATE INDEX IF NOT EXISTS idx_assessment_checks_failed
    ON day_110_secrets_identity.assessment_checks(assessment_id, passed)
    WHERE passed = FALSE;

CREATE OR REPLACE FUNCTION day_110_secrets_identity.evaluate_assessment(p_assessment_id BIGINT)
RETURNS TABLE (
    assessment_id BIGINT,
    subject VARCHAR,
    topic VARCHAR,
    total_checks BIGINT,
    passed_checks BIGINT,
    score_percent NUMERIC,
    status TEXT,
    failed_checks JSONB
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        a.assessment_id,
        a.subject::VARCHAR,
        a.topic::VARCHAR,
        COUNT(c.check_id) AS total_checks,
        COUNT(c.check_id) FILTER (WHERE c.passed) AS passed_checks,
        COALESCE(
            ROUND(
                100.0 * COUNT(c.check_id) FILTER (WHERE c.passed)
                / NULLIF(COUNT(c.check_id), 0),
                2
            ),
            0
        ) AS score_percent,
        CASE
            WHEN COUNT(c.check_id) = 0 THEN 'NO_EVIDENCE'
            WHEN BOOL_AND(c.passed) THEN 'PASS'
            ELSE 'ACTION_REQUIRED'
        END AS status,
        COALESCE(
            JSONB_AGG(
                JSONB_BUILD_OBJECT(
                    'check_name', c.check_name,
                    'check_type', c.check_type,
                    'rationale', c.rationale
                )
            ) FILTER (WHERE c.check_id IS NOT NULL AND NOT c.passed),
            '[]'::JSONB
        ) AS failed_checks
    FROM day_110_secrets_identity.assessments AS a
    LEFT JOIN day_110_secrets_identity.assessment_checks AS c
        ON c.assessment_id = a.assessment_id
    WHERE a.assessment_id = p_assessment_id
    GROUP BY a.assessment_id, a.subject, a.topic;
$$;

INSERT INTO day_110_secrets_identity.assessments (subject, topic, description)
VALUES (
    "Production platform review",
    "Secrets and Identity",
    "An identity and secret hygiene audit with lifecycle thresholds and control evidence."
)
ON CONFLICT (subject) DO UPDATE
SET topic = EXCLUDED.topic,
    description = EXCLUDED.description;

INSERT INTO day_110_secrets_identity.assessment_checks (
    assessment_id, check_type, check_name,
    observed_value, comparison_operator, target_value,
    passed, rationale
)
SELECT
    a.assessment_id,
    v.check_type,
    v.check_name,
    v.observed_value,
    v.comparison_operator,
    v.target_value,
    v.passed,
    v.rationale
FROM day_110_secrets_identity.assessments AS a
CROSS JOIN (
    VALUES
        ('metric', "oldest_active_secret_age_days", 74, "<=", 60, false, "Production secrets should be rotated within the approved maximum age for their risk class."),
        ('metric', "secret_rotation_sla_days", 30, "<=", 30, true, "The configured rotation interval must not exceed the approved rotation service level."),
        ('metric', "stale_privileged_identities", 2, "==", 0, false, "Unused privileged identities must be disabled or removed after ownership verification."),
        ('control', "multifactor_authentication_enabled", NULL, NULL, NULL, true, "Require strong multifactor authentication for human privileged access."),
        ('control', "least_privilege_roles_reviewed", NULL, NULL, NULL, false, "Remove broad roles and grant only the permissions needed for a defined task."),
        ('control', "secret_store_used", NULL, NULL, NULL, true, "Keep credentials in a managed secret store rather than source code or plain configuration."),
        ('control', "identity_activity_audited", NULL, NULL, NULL, true, "Record access, role changes, secret retrieval, and administrative actions."),
        ('control', "revocation_and_rotation_tested", NULL, NULL, NULL, true, "Demonstrate that compromised credentials can be rotated and revoked without unsafe downtime.")
) AS v(
    check_type, check_name, observed_value,
    comparison_operator, target_value, passed, rationale
)
WHERE a.subject = "Production platform review"
ON CONFLICT (assessment_id, check_name) DO UPDATE
SET check_type = EXCLUDED.check_type,
    observed_value = EXCLUDED.observed_value,
    comparison_operator = EXCLUDED.comparison_operator,
    target_value = EXCLUDED.target_value,
    passed = EXCLUDED.passed,
    rationale = EXCLUDED.rationale,
    verified_at = CURRENT_TIMESTAMP;

CREATE OR REPLACE VIEW day_110_secrets_identity.assessment_report AS
SELECT
    a.assessment_id,
    a.subject,
    a.topic,
    COUNT(c.check_id) AS total_checks,
    COUNT(c.check_id) FILTER (WHERE c.passed) AS passed_checks,
    COALESCE(
        ROUND(100.0 * COUNT(c.check_id) FILTER (WHERE c.passed)
            / NULLIF(COUNT(c.check_id), 0), 2),
        0
    ) AS score_percent,
    CASE
        WHEN COUNT(c.check_id) = 0 THEN 'NO_EVIDENCE'
        WHEN BOOL_AND(c.passed) THEN 'PASS'
        ELSE 'ACTION_REQUIRED'
    END AS status
FROM day_110_secrets_identity.assessments AS a
LEFT JOIN day_110_secrets_identity.assessment_checks AS c
    ON c.assessment_id = a.assessment_id
GROUP BY a.assessment_id, a.subject, a.topic;

-- Inspect the supplied example assessment.
SELECT *
FROM day_110_secrets_identity.assessment_report
WHERE subject = "Production platform review";

-- Expand failed checks into an actionable evidence list.
SELECT result.failed_checks
FROM day_110_secrets_identity.assessments AS a
CROSS JOIN LATERAL day_110_secrets_identity.evaluate_assessment(a.assessment_id) AS result
WHERE a.subject = "Production platform review";
