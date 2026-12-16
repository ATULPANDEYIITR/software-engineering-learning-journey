/*
 * Disaster Recovery Planning and Readiness Evaluator.
 * PostgreSQL 14+
 *
 * Features:
 * 1. Disaster recovery plan storage.
 * 2. Backup retention tracking.
 * 3. RPO and RTO evaluation.
 * 4. Recovery strategy evaluation.
 * 5. Compliance reporting.
 */

CREATE SCHEMA IF NOT EXISTS disaster_recovery;

CREATE TABLE IF NOT EXISTS disaster_recovery.recovery_plans (
    plan_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    workload VARCHAR(100) NOT NULL,

    target_rpo_minutes NUMERIC(12, 2) NOT NULL,
    target_rto_minutes NUMERIC(12, 2) NOT NULL,

    backup_interval_minutes NUMERIC(12, 2) NOT NULL,
    replication_lag_minutes NUMERIC(12, 2) NOT NULL DEFAULT 0,

    restore_time_minutes NUMERIC(12, 2) NOT NULL,
    failover_time_minutes NUMERIC(12, 2) NOT NULL,

    recovery_strategy VARCHAR(30) NOT NULL,

    retention_days INTEGER NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_rpo CHECK (
        target_rpo_minutes > 0
        AND target_rpo_minutes <= 525600
    ),

    CONSTRAINT valid_rto CHECK (
        target_rto_minutes > 0
        AND target_rto_minutes <= 525600
    ),

    CONSTRAINT valid_backup_interval CHECK (
        backup_interval_minutes > 0
        AND backup_interval_minutes <= 525600
    ),

    CONSTRAINT valid_replication_lag CHECK (
        replication_lag_minutes >= 0
        AND replication_lag_minutes <= 525600
    ),

    CONSTRAINT valid_restore_time CHECK (
        restore_time_minutes >= 0
        AND restore_time_minutes <= 525600
    ),

    CONSTRAINT valid_failover_time CHECK (
        failover_time_minutes >= 0
        AND failover_time_minutes <= 525600
    ),

    CONSTRAINT valid_retention CHECK (
        retention_days BETWEEN 1 AND 3650
    ),

    CONSTRAINT valid_strategy CHECK (
        recovery_strategy IN (
            'backup-restore',
            'warm-standby',
            'hot-standby'
        )
    ),

    CONSTRAINT valid_standby_replication CHECK (
        recovery_strategy = 'backup-restore'
        OR replication_lag_minutes > 0
    )
);


CREATE OR REPLACE FUNCTION disaster_recovery.evaluate_plan(
    p_plan_id BIGINT
)
RETURNS TABLE (
    workload VARCHAR,
    recovery_strategy VARCHAR,
    target_rpo NUMERIC,
    achieved_rpo NUMERIC,
    target_rto NUMERIC,
    achieved_rto NUMERIC,
    rpo_compliant BOOLEAN,
    rto_compliant BOOLEAN,
    overall_compliant BOOLEAN,
    recommendation TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_plan disaster_recovery.recovery_plans%ROWTYPE;

    v_achieved_rpo NUMERIC;
    v_achieved_rto NUMERIC;

    v_rpo_pass BOOLEAN;
    v_rto_pass BOOLEAN;

    v_recommendations TEXT[];
BEGIN

    SELECT *
    INTO v_plan
    FROM disaster_recovery.recovery_plans
    WHERE plan_id = p_plan_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Recovery plan % does not exist.', p_plan_id;
    END IF;

    CASE v_plan.recovery_strategy

        WHEN 'backup-restore' THEN

            v_achieved_rpo := v_plan.backup_interval_minutes;

            v_achieved_rto :=
                v_plan.restore_time_minutes
                + v_plan.failover_time_minutes;

        WHEN 'warm-standby' THEN

            v_achieved_rpo := v_plan.replication_lag_minutes;

            v_achieved_rto :=
                (v_plan.restore_time_minutes * 0.25)
                + v_plan.failover_time_minutes;

        WHEN 'hot-standby' THEN

            v_achieved_rpo := v_plan.replication_lag_minutes;

            v_achieved_rto := v_plan.failover_time_minutes;

        ELSE
            RAISE EXCEPTION 'Unsupported recovery strategy.';
    END CASE;

    v_rpo_pass := v_achieved_rpo <= v_plan.target_rpo_minutes;

    v_rto_pass := v_achieved_rto <= v_plan.target_rto_minutes;

    v_recommendations := ARRAY[]::TEXT[];

    IF NOT v_rpo_pass THEN
        v_recommendations := array_append(
            v_recommendations,
            'Reduce backup interval or replication lag.'
        );
    END IF;

    IF NOT v_rto_pass THEN
        v_recommendations := array_append(
            v_recommendations,
            'Reduce restoration or failover duration.'
        );
    END IF;

    IF v_plan.retention_days < 30 THEN
        v_recommendations := array_append(
            v_recommendations,
            'Consider extending backup retention to at least 30 days.'
        );
    END IF;

    IF v_plan.recovery_strategy = 'backup-restore' THEN
        v_recommendations := array_append(
            v_recommendations,
            'Consider warm or hot standby for faster recovery.'
        );
    END IF;

    v_recommendations := array_append(
        v_recommendations,
        'Perform periodic backup restoration and disaster recovery tests.'
    );

    RETURN QUERY
    SELECT
        v_plan.workload,
        v_plan.recovery_strategy,
        v_plan.target_rpo_minutes,
        v_achieved_rpo,
        v_plan.target_rto_minutes,
        v_achieved_rto,
        v_rpo_pass,
        v_rto_pass,
        v_rpo_pass AND v_rto_pass,
        array_to_string(v_recommendations, ' ');

END;
$$;


-- Insert an example disaster recovery plan.

INSERT INTO disaster_recovery.recovery_plans (
    workload,
    target_rpo_minutes,
    target_rto_minutes,
    backup_interval_minutes,
    replication_lag_minutes,
    restore_time_minutes,
    failover_time_minutes,
    recovery_strategy,
    retention_days
)
VALUES (
    'Production Database',
    15,
    60,
    10,
    2,
    120,
    5,
    'warm-standby',
    30
);


-- Evaluate the most recently inserted plan.

SELECT *
FROM disaster_recovery.evaluate_plan(
    (
        SELECT MAX(plan_id)
        FROM disaster_recovery.recovery_plans
    )
);


-- Display all registered disaster recovery plans.

SELECT
    plan_id,
    workload,
    recovery_strategy,
    target_rpo_minutes,
    target_rto_minutes,
    backup_interval_minutes,
    replication_lag_minutes,
    retention_days,
    created_at
FROM disaster_recovery.recovery_plans
ORDER BY plan_id DESC;


-- Compliance summary across all registered plans.

SELECT
    COUNT(*) AS total_plans,
    COUNT(*) FILTER (
        WHERE result.overall_compliant
    ) AS compliant_plans,
    COUNT(*) FILTER (
        WHERE NOT result.overall_compliant
    ) AS non_compliant_plans
FROM disaster_recovery.recovery_plans AS plans
CROSS JOIN LATERAL
    disaster_recovery.evaluate_plan(plans.plan_id) AS result;


-- Index for workload-based recovery plan searches.

CREATE INDEX IF NOT EXISTS idx_recovery_plans_workload
ON disaster_recovery.recovery_plans(workload);

-- Index for strategy-based reporting.

CREATE INDEX IF NOT EXISTS idx_recovery_plans_strategy
ON disaster_recovery.recovery_plans(recovery_strategy);
