/*
 * SCALABILITY ENGINEERING
 * Vertical and horizontal scaling governance.
 *
 * PostgreSQL 14+
 *
 * Domain:
 * Organizations
 *   -> Infrastructure clusters
 *      -> Compute instances
 *      -> Resource metrics
 *      -> Scaling policies
 *      -> Scaling events
 *      -> Capacity planning
 *      -> Scaling decisions
 *
 * Execute as a database owner in a development database.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS scalability;

SET search_path TO scalability, public;

-- =========================================================
-- DOMAIN TYPES
-- =========================================================

CREATE TYPE scaling_mode AS ENUM (
    'VERTICAL',
    'HORIZONTAL'
);

CREATE TYPE instance_status AS ENUM (
    'ACTIVE',
    'DRAINING',
    'INACTIVE',
    'FAILED'
);

CREATE TYPE scaling_action AS ENUM (
    'SCALE_UP',
    'SCALE_DOWN',
    'SCALE_OUT',
    'SCALE_IN',
    'NO_CHANGE'
);

CREATE TYPE decision_status AS ENUM (
    'APPROVED',
    'REJECTED',
    'EXECUTED',
    'FAILED',
    'COOLDOWN'
);

-- =========================================================
-- ORGANIZATIONS AND INFRASTRUCTURE
-- =========================================================

CREATE TABLE organizations (
    organization_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    organization_name VARCHAR(150) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE infrastructure_clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    organization_id BIGINT NOT NULL
        REFERENCES organizations(organization_id),
    cluster_name VARCHAR(120) NOT NULL,
    region VARCHAR(80) NOT NULL,
    environment VARCHAR(20) NOT NULL
        CHECK (
            environment IN (
                'DEVELOPMENT',
                'TEST',
                'STAGING',
                'PRODUCTION'
            )
        ),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, cluster_name)
);

CREATE TABLE compute_instances (
    instance_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES infrastructure_clusters(cluster_id),
    instance_name VARCHAR(120) NOT NULL UNIQUE,
    cpu_cores INTEGER NOT NULL CHECK (cpu_cores > 0),
    memory_gb NUMERIC(10,2) NOT NULL CHECK (memory_gb > 0),
    monthly_cost NUMERIC(14,2) NOT NULL
        CHECK (monthly_cost >= 0),
    capacity_rps NUMERIC(14,2) GENERATED ALWAYS AS
        (cpu_cores * 100.0) STORED,
    status instance_status NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_instances_cluster_status
    ON compute_instances(cluster_id, status);

-- =========================================================
-- SCALING POLICIES
-- =========================================================

CREATE TABLE scaling_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    cluster_id BIGINT NOT NULL UNIQUE
        REFERENCES infrastructure_clusters(cluster_id),
    cpu_upper NUMERIC(5,2) NOT NULL
        CHECK (cpu_upper > 0 AND cpu_upper <= 100),
    cpu_lower NUMERIC(5,2) NOT NULL
        CHECK (cpu_lower >= 0 AND cpu_lower < 100),
    memory_upper NUMERIC(5,2) NOT NULL
        CHECK (memory_upper > 0 AND memory_upper <= 100),
    target_utilization NUMERIC(5,2) NOT NULL
        CHECK (
            target_utilization > 0
            AND target_utilization <= 100
        ),
    latency_upper_ms NUMERIC(12,2) NOT NULL
        CHECK (latency_upper_ms > 0),
    min_instances INTEGER NOT NULL
        CHECK (min_instances >= 1),
    max_instances INTEGER NOT NULL
        CHECK (max_instances >= min_instances),
    max_vertical_cores INTEGER NOT NULL
        CHECK (max_vertical_cores >= 1),
    max_vertical_memory_gb NUMERIC(10,2) NOT NULL
        CHECK (max_vertical_memory_gb > 0),
    maximum_monthly_cost NUMERIC(14,2) NOT NULL
        CHECK (maximum_monthly_cost >= 0),
    cooldown_seconds INTEGER NOT NULL DEFAULT 60
        CHECK (cooldown_seconds >= 0),
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (cpu_lower < cpu_upper)
);

-- =========================================================
-- METRICS
-- =========================================================

CREATE TABLE resource_metrics (
    metric_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES infrastructure_clusters(cluster_id),
    incoming_rps NUMERIC(14,2) NOT NULL
        CHECK (incoming_rps >= 0),
    cpu_percent NUMERIC(5,2) NOT NULL
        CHECK (cpu_percent BETWEEN 0 AND 100),
    memory_percent NUMERIC(5,2) NOT NULL
        CHECK (memory_percent BETWEEN 0 AND 100),
    latency_ms NUMERIC(12,2) NOT NULL
        CHECK (latency_ms >= 0),
    error_rate NUMERIC(5,2) NOT NULL
        CHECK (error_rate BETWEEN 0 AND 100),
    measured_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_metrics_cluster_time
    ON resource_metrics(cluster_id, measured_at DESC);

-- =========================================================
-- SCALING DECISIONS AND AUDIT
-- =========================================================

CREATE TABLE scaling_decisions (
    decision_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    cluster_id BIGINT NOT NULL
        REFERENCES infrastructure_clusters(cluster_id),
    metric_id BIGINT NOT NULL
        REFERENCES resource_metrics(metric_id),
    policy_id BIGINT NOT NULL
        REFERENCES scaling_policies(policy_id),
    mode scaling_mode NOT NULL,
    action scaling_action NOT NULL,
    status decision_status NOT NULL,
    reason TEXT NOT NULL,
    previous_instance_count INTEGER NOT NULL
        CHECK (previous_instance_count >= 0),
    projected_instance_count INTEGER NOT NULL
        CHECK (projected_instance_count >= 0),
    previous_monthly_cost NUMERIC(14,2) NOT NULL
        CHECK (previous_monthly_cost >= 0),
    projected_monthly_cost NUMERIC(14,2) NOT NULL
        CHECK (projected_monthly_cost >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_decisions_cluster_time
    ON scaling_decisions(cluster_id, created_at DESC);

CREATE TABLE scaling_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    decision_id BIGINT NOT NULL
        REFERENCES scaling_decisions(decision_id),
    instance_id BIGINT
        REFERENCES compute_instances(instance_id),
    event_action scaling_action NOT NULL,
    old_cpu_cores INTEGER,
    new_cpu_cores INTEGER,
    old_memory_gb NUMERIC(10,2),
    new_memory_gb NUMERIC(10,2),
    old_status instance_status,
    new_status instance_status,
    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =========================================================
-- VALIDATION TRIGGER
-- =========================================================

CREATE OR REPLACE FUNCTION validate_scaling_policy()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.cpu_lower >= NEW.cpu_upper THEN
        RAISE EXCEPTION
            'CPU lower threshold must be below upper threshold';
    END IF;

    IF NEW.min_instances > NEW.max_instances THEN
        RAISE EXCEPTION
            'Minimum instances cannot exceed maximum instances';
    END IF;

    IF NEW.target_utilization <= 0 THEN
        RAISE EXCEPTION
            'Target utilization must be positive';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_scaling_policy
BEFORE INSERT OR UPDATE ON scaling_policies
FOR EACH ROW
EXECUTE FUNCTION validate_scaling_policy();

-- =========================================================
-- INSTANCE STATE VALIDATION
-- =========================================================

CREATE OR REPLACE FUNCTION validate_instance_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NOT (
            (OLD.status = 'ACTIVE'
                AND NEW.status IN ('DRAINING', 'FAILED'))
            OR
            (OLD.status = 'DRAINING'
                AND NEW.status IN ('INACTIVE', 'FAILED'))
            OR
            (OLD.status = 'FAILED'
                AND NEW.status = 'ACTIVE')
        ) THEN
            RAISE EXCEPTION
                'Invalid instance state transition: % -> %',
                OLD.status, NEW.status;
        END IF;
    END IF;

    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_instance_transition
BEFORE UPDATE ON compute_instances
FOR EACH ROW
EXECUTE FUNCTION validate_instance_transition();

-- =========================================================
-- CAPACITY PLANNING FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION required_instances(
    p_incoming_rps NUMERIC,
    p_capacity_per_instance NUMERIC,
    p_target_utilization NUMERIC
)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
STRICT
AS $$
BEGIN
    IF p_incoming_rps < 0
       OR p_capacity_per_instance <= 0
       OR p_target_utilization <= 0
       OR p_target_utilization > 100 THEN
        RAISE EXCEPTION 'Invalid capacity planning inputs';
    END IF;

    RETURN GREATEST(
        1,
        CEIL(
            p_incoming_rps /
            (
                p_capacity_per_instance *
                p_target_utilization / 100
            )
        )::INTEGER
    );
END;
$$;

-- =========================================================
-- CLUSTER CAPACITY FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION cluster_capacity(
    p_cluster_id BIGINT
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(SUM(capacity_rps), 0)
    FROM compute_instances
    WHERE cluster_id = p_cluster_id
      AND status = 'ACTIVE';
$$;

-- =========================================================
-- COST FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION cluster_monthly_cost(
    p_cluster_id BIGINT
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(SUM(monthly_cost), 0)
    FROM compute_instances
    WHERE cluster_id = p_cluster_id
      AND status = 'ACTIVE';
$$;

-- =========================================================
-- MERGE-LIKE ATOMIC SCALING DECISION
-- This procedure evaluates metrics and records a decision.
-- Provisioning is recorded separately from execution.
-- =========================================================

CREATE OR REPLACE PROCEDURE evaluate_scaling(
    p_cluster_id BIGINT,
    p_metric_id BIGINT,
    p_mode scaling_mode
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_policy scaling_policies%ROWTYPE;
    v_metrics resource_metrics%ROWTYPE;
    v_count INTEGER;
    v_cost NUMERIC;
    v_action scaling_action := 'NO_CHANGE';
    v_status decision_status := 'APPROVED';
    v_reason TEXT := 'Capacity within configured limits';
    v_projected_count INTEGER;
    v_projected_cost NUMERIC;
    v_overloaded BOOLEAN;
    v_underutilized BOOLEAN;
    v_last_scaling TIMESTAMPTZ;
BEGIN
    -- Lock policy to serialize competing decisions for one cluster.
    SELECT *
    INTO v_policy
    FROM scaling_policies
    WHERE cluster_id = p_cluster_id
      AND enabled = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'No enabled scaling policy for cluster %',
            p_cluster_id;
    END IF;

    SELECT *
    INTO v_metrics
    FROM resource_metrics
    WHERE metric_id = p_metric_id
      AND cluster_id = p_cluster_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Metrics do not belong to the specified cluster';
    END IF;

    SELECT
        COUNT(*)::INTEGER,
        COALESCE(SUM(monthly_cost), 0)
    INTO v_count, v_cost
    FROM compute_instances
    WHERE cluster_id = p_cluster_id
      AND status = 'ACTIVE';

    IF v_count = 0 THEN
        RAISE EXCEPTION 'Cluster has no active instances';
    END IF;

    SELECT MAX(created_at)
    INTO v_last_scaling
    FROM scaling_decisions
    WHERE cluster_id = p_cluster_id
      AND status = 'EXECUTED';

    IF v_last_scaling IS NOT NULL
       AND EXTRACT(EPOCH FROM (NOW() - v_last_scaling))
           < v_policy.cooldown_seconds THEN
        v_status := 'COOLDOWN';
        v_reason := 'Scaling cooldown is active';
    ELSE
        v_overloaded :=
            v_metrics.cpu_percent >= v_policy.cpu_upper
            OR v_metrics.memory_percent >= v_policy.memory_upper
            OR v_metrics.latency_ms >= v_policy.latency_upper_ms;

        v_underutilized :=
            v_metrics.cpu_percent <= v_policy.cpu_lower
            AND v_metrics.memory_percent < 50
            AND v_metrics.latency_ms < v_policy.latency_upper_ms / 2;

        IF p_mode = 'HORIZONTAL' THEN
            IF v_overloaded THEN
                IF v_count >= v_policy.max_instances THEN
                    v_status := 'REJECTED';
                    v_reason := 'Maximum instance count reached';
                ELSIF v_cost + 200 >
                      v_policy.maximum_monthly_cost THEN
                    v_status := 'REJECTED';
                    v_reason := 'Monthly cost limit exceeded';
                ELSE
                    v_action := 'SCALE_OUT';
                    v_projected_count := v_count + 1;
                    v_projected_cost := v_cost + 200;
                    v_reason := 'Additional instance required';
                END IF;

            ELSIF v_underutilized THEN
                IF v_count <= v_policy.min_instances THEN
                    v_reason := 'Minimum instance count reached';
                ELSE
                    v_action := 'SCALE_IN';
                    v_projected_count := v_count - 1;
                    v_projected_cost := v_cost - 200;
                    v_reason := 'Low resource utilization';
                END IF;
            END IF;

        ELSE
            IF v_overloaded THEN
                v_action := 'SCALE_UP';
                v_projected_count := v_count;
                v_projected_cost := v_cost * 2;
                v_reason := 'Vertical resource increase requested';

                IF v_projected_cost >
                   v_policy.maximum_monthly_cost THEN
                    v_action := 'NO_CHANGE';
                    v_status := 'REJECTED';
                    v_reason := 'Vertical scaling exceeds budget';
                END IF;
            ELSIF v_underutilized THEN
                v_action := 'SCALE_DOWN';
                v_projected_count := v_count;
                v_projected_cost := v_cost / 2;
                v_reason := 'Vertical resource reduction requested';
            END IF;
        END IF;
    END IF;

    IF v_action = 'NO_CHANGE' THEN
        v_projected_count := v_count;
        v_projected_cost := v_cost;
    END IF;

    INSERT INTO scaling_decisions (
        cluster_id,
        metric_id,
        policy_id,
        mode,
        action,
        status,
        reason,
        previous_instance_count,
        projected_instance_count,
        previous_monthly_cost,
        projected_monthly_cost
    )
    VALUES (
        p_cluster_id,
        p_metric_id,
        v_policy.policy_id,
        p_mode,
        v_action,
        v_status,
        v_reason,
        v_count,
        v_projected_count,
        v_cost,
        v_projected_cost
    );
END;
$$;

-- =========================================================
-- EXECUTION PROCEDURE
-- Executes a previously approved horizontal scaling action.
-- All database changes occur within the caller transaction.
-- =========================================================

CREATE OR REPLACE PROCEDURE execute_horizontal_scaling(
    p_decision_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_decision scaling_decisions%ROWTYPE;
    v_instance_id BIGINT;
    v_instance compute_instances%ROWTYPE;
BEGIN
    SELECT *
    INTO v_decision
    FROM scaling_decisions
    WHERE decision_id = p_decision_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Scaling decision not found';
    END IF;

    IF v_decision.status <> 'APPROVED' THEN
        RAISE EXCEPTION
            'Decision is not approved for execution';
    END IF;

    IF v_decision.mode <> 'HORIZONTAL' THEN
        RAISE EXCEPTION
            'This procedure handles horizontal scaling only';
    END IF;

    IF v_decision.action = 'SCALE_OUT' THEN
        INSERT INTO compute_instances (
            cluster_id,
            instance_name,
            cpu_cores,
            memory_gb,
            monthly_cost
        )
        VALUES (
            v_decision.cluster_id,
            'autoscaled-' || p_decision_id,
            4,
            16,
            200
        )
        RETURNING instance_id INTO v_instance_id;

        INSERT INTO scaling_events (
            decision_id,
            instance_id,
            event_action,
            new_cpu_cores,
            new_memory_gb,
            new_status,
            event_details
        )
        VALUES (
            p_decision_id,
            v_instance_id,
            'SCALE_OUT',
            4,
            16,
            'ACTIVE',
            '{"operation":"provision"}'::JSONB
        );

    ELSIF v_decision.action = 'SCALE_IN' THEN
        SELECT *
        INTO v_instance
        FROM compute_instances
        WHERE cluster_id = v_decision.cluster_id
          AND status = 'ACTIVE'
        ORDER BY monthly_cost ASC, instance_id ASC
        LIMIT 1
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'No active instance available';
        END IF;

        IF (
            SELECT COUNT(*)
            FROM compute_instances
            WHERE cluster_id = v_decision.cluster_id
              AND status = 'ACTIVE'
        ) <= (
            SELECT min_instances
            FROM scaling_policies
            WHERE policy_id = v_decision.policy_id
        ) THEN
            RAISE EXCEPTION 'Minimum instance count would be violated';
        END IF;

        UPDATE compute_instances
        SET status = 'DRAINING'
        WHERE instance_id = v_instance.instance_id;

        UPDATE compute_instances
        SET status = 'INACTIVE'
        WHERE instance_id = v_instance.instance_id;

        INSERT INTO scaling_events (
            decision_id,
            instance_id,
            event_action,
            old_cpu_cores,
            old_memory_gb,
            old_status,
            new_status,
            event_details
        )
        VALUES (
            p_decision_id,
            v_instance.instance_id,
            'SCALE_IN',
            v_instance.cpu_cores,
            v_instance.memory_gb,
            'ACTIVE',
            'INACTIVE',
            '{"operation":"drain_and_terminate"}'::JSONB
        );

    ELSE
        RAISE EXCEPTION
            'Decision does not represent a horizontal scaling action';
    END IF;

    UPDATE scaling_decisions
    SET status = 'EXECUTED'
    WHERE decision_id = p_decision_id;
END;
$$;

-- =========================================================
-- REPORTING VIEWS
-- =========================================================

CREATE VIEW cluster_capacity_report AS
SELECT
    c.cluster_id,
    c.cluster_name,
    c.environment,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'ACTIVE'
    ) AS active_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'FAILED'
    ) AS failed_instances,
    COALESCE(SUM(i.cpu_cores) FILTER (
        WHERE i.status = 'ACTIVE'
    ), 0) AS total_cpu_cores,
    COALESCE(SUM(i.memory_gb) FILTER (
        WHERE i.status = 'ACTIVE'
    ), 0) AS total_memory_gb,
    cluster_capacity(c.cluster_id) AS capacity_rps,
    cluster_monthly_cost(c.cluster_id) AS monthly_cost
FROM infrastructure_clusters c
LEFT JOIN compute_instances i
    ON i.cluster_id = c.cluster_id
GROUP BY c.cluster_id;

CREATE VIEW scaling_decision_report AS
SELECT
    d.decision_id,
    c.cluster_name,
    d.mode,
    d.action,
    d.status,
    d.reason,
    d.previous_instance_count,
    d.projected_instance_count,
    d.previous_monthly_cost,
    d.projected_monthly_cost,
    d.created_at
FROM scaling_decisions d
JOIN infrastructure_clusters c
    ON c.cluster_id = d.cluster_id;

-- =========================================================
-- SAMPLE DATA
-- =========================================================

INSERT INTO organizations (organization_name)
VALUES
    ('Enterprise Technology Group'),
    ('Research Infrastructure Unit');

INSERT INTO infrastructure_clusters (
    organization_id,
    cluster_name,
    region,
    environment
)
VALUES
    (1, 'production-api', 'ap-south-1', 'PRODUCTION'),
    (1, 'staging-api', 'ap-south-1', 'STAGING'),
    (2, 'research-compute', 'eu-central-1', 'DEVELOPMENT');

INSERT INTO compute_instances (
    cluster_id,
    instance_name,
    cpu_cores,
    memory_gb,
    monthly_cost
)
VALUES
    (1, 'prod-node-01', 4, 16, 200),
    (1, 'prod-node-02', 4, 16, 200),
    (1, 'prod-node-03', 4, 16, 200),
    (2, 'stage-node-01', 2, 8, 100),
    (2, 'stage-node-02', 2, 8, 100),
    (3, 'research-node-01', 8, 32, 400);

INSERT INTO scaling_policies (
    cluster_id,
    cpu_upper,
    cpu_lower,
    memory_upper,
    target_utilization,
    latency_upper_ms,
    min_instances,
    max_instances,
    max_vertical_cores,
    max_vertical_memory_gb,
    maximum_monthly_cost,
    cooldown_seconds
)
VALUES
    (1, 75, 30, 80, 60, 250, 2, 10, 32, 128, 10000, 60),
    (2, 75, 30, 80, 60, 250, 2, 5, 16, 64, 3000, 60),
    (3, 80, 25, 85, 65, 400, 1, 8, 64, 256, 20000, 120);

INSERT INTO resource_metrics (
    cluster_id,
    incoming_rps,
    cpu_percent,
    memory_percent,
    latency_ms,
    error_rate
)
VALUES
    (1, 1200, 92, 88, 450, 4),
    (1, 250, 20, 25, 50, 0.1),
    (1, 600, 55, 60, 120, 0.5),
    (2, 100, 15, 20, 40, 0),
    (3, 2500, 85, 90, 600, 5);

-- =========================================================
-- SAMPLE SCALING EVALUATIONS
-- =========================================================

CALL evaluate_scaling(
    1,
    1,
    'HORIZONTAL'
);

CALL evaluate_scaling(
    1,
    2,
    'HORIZONTAL'
);

CALL evaluate_scaling(
    1,
    3,
    'VERTICAL'
);

-- =========================================================
-- ELIGIBILITY AND CAPACITY QUERIES
-- =========================================================

-- Required number of instances at a target utilization.
SELECT required_instances(3000, 400, 60)
    AS required_instance_count;

-- Cluster capacity and infrastructure expenditure.
SELECT *
FROM cluster_capacity_report
ORDER BY cluster_id;

-- Scaling decision history.
SELECT *
FROM scaling_decision_report
ORDER BY created_at DESC;

-- Recent high-utilization clusters.
SELECT
    cluster_id,
    AVG(cpu_percent) AS average_cpu,
    MAX(memory_percent) AS maximum_memory,
    AVG(latency_ms) AS average_latency
FROM resource_metrics
WHERE measured_at >= NOW() - INTERVAL '24 hours'
GROUP BY cluster_id
HAVING AVG(cpu_percent) >= 70
ORDER BY average_cpu DESC;

-- CTE: identify clusters with insufficient effective capacity.
WITH active_capacity AS (
    SELECT
        cluster_id,
        COUNT(*) AS active_instances,
        SUM(capacity_rps) AS total_capacity,
        SUM(monthly_cost) AS monthly_cost
    FROM compute_instances
    WHERE status = 'ACTIVE'
    GROUP BY cluster_id
),
latest_metrics AS (
    SELECT DISTINCT ON (cluster_id)
        cluster_id,
        incoming_rps,
        cpu_percent,
        memory_percent
    FROM resource_metrics
    ORDER BY cluster_id, measured_at DESC
)
SELECT
    c.cluster_name,
    a.active_instances,
    a.total_capacity,
    m.incoming_rps,
    CASE
        WHEN a.total_capacity = 0 THEN 'UNAVAILABLE'
        WHEN m.incoming_rps > a.total_capacity THEN 'OVERLOADED'
        WHEN m.incoming_rps > a.total_capacity * 0.75
            THEN 'HIGH_LOAD'
        ELSE 'SUFFICIENT'
    END AS capacity_status
FROM infrastructure_clusters c
JOIN active_capacity a
    ON a.cluster_id = c.cluster_id
JOIN latest_metrics m
    ON m.cluster_id = c.cluster_id;

-- =========================================================
-- TRANSACTIONAL EXECUTION EXAMPLE
-- =========================================================

-- The first approved horizontal scale-out decision is executed.
-- This block rolls back if provisioning or state validation fails.

DO $$
DECLARE
    v_decision_id BIGINT;
BEGIN
    SELECT decision_id
    INTO v_decision_id
    FROM scaling_decisions
    WHERE cluster_id = 1
      AND action = 'SCALE_OUT'
      AND status = 'APPROVED'
    ORDER BY decision_id
    LIMIT 1;

    IF v_decision_id IS NOT NULL THEN
        CALL execute_horizontal_scaling(v_decision_id);
    END IF;
END;
$$;

COMMIT;

-- =========================================================
-- ADDITIONAL OPERATIONAL QUERIES
-- =========================================================

-- Failed and inactive infrastructure inventory.
SELECT
    cluster_id,
    instance_name,
    cpu_cores,
    memory_gb,
    status
FROM scalability.compute_instances
WHERE status IN ('FAILED', 'INACTIVE');

-- Monthly expenditure by organization.
SELECT
    o.organization_name,
    SUM(i.monthly_cost) AS monthly_cost
FROM scalability.organizations o
JOIN scalability.infrastructure_clusters c
    ON c.organization_id = o.organization_id
JOIN scalability.compute_instances i
    ON i.cluster_id = c.cluster_id
WHERE i.status = 'ACTIVE'
GROUP BY o.organization_id, o.organization_name
ORDER BY monthly_cost DESC;

-- Scaling action distribution.
SELECT
    mode,
    action,
    status,
    COUNT(*) AS decision_count
FROM scalability.scaling_decisions
GROUP BY mode, action, status
ORDER BY mode, action, status;

-- Unexecuted decisions requiring operational attention.
SELECT *
FROM scalability.scaling_decision_report
WHERE status IN ('APPROVED', 'FAILED', 'REJECTED');
