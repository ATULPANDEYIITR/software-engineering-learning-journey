-- Fault Tolerance, Redundancy and Graceful Degradation
-- PostgreSQL 14+
--
-- This script models:
-- Services, components, replicas, health monitoring, failures,
-- recovery events, circuit breakers, fallback data, requests,
-- and operational metrics.

BEGIN;

CREATE SCHEMA IF NOT EXISTS resilience;

SET search_path TO resilience, public;

CREATE TYPE component_state AS ENUM (
    'HEALTHY',
    'DEGRADED',
    'FAILED',
    'RECOVERING'
);

CREATE TYPE failure_type AS ENUM (
    'NONE',
    'NETWORK',
    'TIMEOUT',
    'OVERLOAD',
    'INTERNAL',
    'DEPENDENCY'
);

CREATE TYPE circuit_state AS ENUM (
    'CLOSED',
    'OPEN',
    'HALF_OPEN'
);

CREATE TYPE request_mode AS ENUM (
    'NORMAL',
    'DEGRADED',
    'FALLBACK',
    'UNAVAILABLE'
);

CREATE TYPE request_state AS ENUM (
    'PENDING',
    'PROCESSING',
    'SUCCEEDED',
    'FAILED',
    'DEGRADED'
);

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_name VARCHAR(120) NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    minimum_healthy_components INTEGER NOT NULL DEFAULT 1,
    redundancy_required BOOLEAN NOT NULL DEFAULT TRUE,
    degradation_allowed BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_minimum_components
        CHECK (minimum_healthy_components >= 1)
);

CREATE TABLE components (
    component_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL
        REFERENCES services(service_id) ON DELETE CASCADE,
    component_name VARCHAR(120) NOT NULL,
    component_role VARCHAR(30) NOT NULL,
    state component_state NOT NULL DEFAULT 'HEALTHY',
    failure failure_type NOT NULL DEFAULT 'NONE',
    capacity INTEGER NOT NULL DEFAULT 100,
    active_requests INTEGER NOT NULL DEFAULT 0,
    latency_ms NUMERIC(12, 3) NOT NULL DEFAULT 0,
    priority INTEGER NOT NULL DEFAULT 100,
    last_health_check TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_capacity
        CHECK (capacity > 0),

    CONSTRAINT valid_active_requests
        CHECK (active_requests >= 0 AND active_requests <= capacity),

    CONSTRAINT valid_latency
        CHECK (latency_ms >= 0),

    CONSTRAINT valid_priority
        CHECK (priority >= 0),

    CONSTRAINT unique_component_name
        UNIQUE (service_id, component_name)
);

CREATE INDEX idx_components_service_state
    ON components(service_id, state);

CREATE INDEX idx_components_selection
    ON components(service_id, priority, component_id)
    WHERE state IN ('HEALTHY', 'DEGRADED');

CREATE TABLE component_health_history (
    health_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    component_id BIGINT NOT NULL
        REFERENCES components(component_id) ON DELETE CASCADE,
    previous_state component_state,
    current_state component_state NOT NULL,
    observed_failure failure_type NOT NULL,
    response_time_ms NUMERIC(12, 3),
    observation_time TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (
        response_time_ms IS NULL OR response_time_ms >= 0
    )
);

CREATE INDEX idx_health_component_time
    ON component_health_history(component_id, observation_time DESC);

CREATE TABLE failure_events (
    failure_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    component_id BIGINT NOT NULL
        REFERENCES components(component_id),
    failure failure_type NOT NULL,
    severity SMALLINT NOT NULL,
    description TEXT NOT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    recovered_at TIMESTAMPTZ,

    CHECK (severity BETWEEN 1 AND 5),
    CHECK (failure <> 'NONE'),
    CHECK (recovered_at IS NULL OR recovered_at >= detected_at)
);

CREATE INDEX idx_active_failures
    ON failure_events(component_id, detected_at DESC)
    WHERE recovered_at IS NULL;

CREATE TABLE recovery_events (
    recovery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    component_id BIGINT NOT NULL
        REFERENCES components(component_id),
    recovery_method VARCHAR(50) NOT NULL,
    recovery_success BOOLEAN NOT NULL,
    details TEXT NOT NULL DEFAULT '',
    recovered_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE circuit_breakers (
    breaker_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    component_id BIGINT NOT NULL UNIQUE
        REFERENCES components(component_id),
    state circuit_state NOT NULL DEFAULT 'CLOSED',
    failure_threshold INTEGER NOT NULL DEFAULT 3,
    failure_count INTEGER NOT NULL DEFAULT 0,
    recovery_timeout_seconds INTEGER NOT NULL DEFAULT 30,
    opened_at TIMESTAMPTZ,
    last_transition TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (failure_threshold > 0),
    CHECK (failure_count >= 0),
    CHECK (recovery_timeout_seconds >= 0)
);

CREATE TABLE fallback_responses (
    fallback_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL
        REFERENCES services(service_id) ON DELETE CASCADE,
    resource_key VARCHAR(150) NOT NULL,
    response_data JSONB NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    expires_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(service_id, resource_key),
    CHECK (version > 0)
);

CREATE TABLE service_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    external_request_id UUID NOT NULL UNIQUE,
    service_id BIGINT NOT NULL REFERENCES services(service_id),
    resource_key VARCHAR(150) NOT NULL,
    request_status request_state NOT NULL DEFAULT 'PENDING',
    execution_mode request_mode,
    selected_component_id BIGINT REFERENCES components(component_id),
    attempts INTEGER NOT NULL DEFAULT 0,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_message TEXT,

    CHECK (attempts >= 0),
    CHECK (
        completed_at IS NULL OR
        started_at IS NULL OR
        completed_at >= started_at
    )
);

CREATE INDEX idx_requests_service_time
    ON service_requests(service_id, started_at DESC);

CREATE INDEX idx_requests_failed
    ON service_requests(request_status, started_at DESC)
    WHERE request_status IN ('FAILED', 'DEGRADED');

CREATE TABLE request_attempts (
    attempt_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id BIGINT NOT NULL
        REFERENCES service_requests(request_id) ON DELETE CASCADE,
    component_id BIGINT REFERENCES components(component_id),
    attempt_number INTEGER NOT NULL,
    succeeded BOOLEAN NOT NULL,
    error_message TEXT,
    duration_ms NUMERIC(12, 3),
    attempted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(request_id, attempt_number),
    CHECK (attempt_number > 0),
    CHECK (duration_ms IS NULL OR duration_ms >= 0)
);

CREATE TABLE operational_metrics (
    metric_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL
        REFERENCES services(service_id) ON DELETE CASCADE,
    total_requests BIGINT NOT NULL DEFAULT 0,
    successful_requests BIGINT NOT NULL DEFAULT 0,
    failed_requests BIGINT NOT NULL DEFAULT 0,
    failovers BIGINT NOT NULL DEFAULT 0,
    fallback_responses BIGINT NOT NULL DEFAULT 0,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (total_requests >= 0),
    CHECK (successful_requests >= 0),
    CHECK (failed_requests >= 0),
    CHECK (failovers >= 0),
    CHECK (fallback_responses >= 0)
);

-- Automatically record component state transitions.
CREATE OR REPLACE FUNCTION record_component_state_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.state IS DISTINCT FROM OLD.state
       OR NEW.failure IS DISTINCT FROM OLD.failure THEN

        INSERT INTO component_health_history (
            component_id,
            previous_state,
            current_state,
            observed_failure,
            observation_time
        )
        VALUES (
            NEW.component_id,
            OLD.state,
            NEW.state,
            NEW.failure,
            NOW()
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_component_state_history
AFTER UPDATE OF state, failure ON components
FOR EACH ROW
EXECUTE FUNCTION record_component_state_change();

-- Evaluate component availability and redundancy.
CREATE OR REPLACE FUNCTION evaluate_service_health(
    p_service_id BIGINT
)
RETURNS TABLE (
    service_name VARCHAR,
    total_components BIGINT,
    healthy_components BIGINT,
    degraded_components BIGINT,
    failed_components BIGINT,
    service_operational BOOLEAN,
    redundancy_satisfied BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        s.service_name,
        COUNT(c.component_id),
        COUNT(c.component_id)
            FILTER (WHERE c.state = 'HEALTHY'),
        COUNT(c.component_id)
            FILTER (WHERE c.state = 'DEGRADED'),
        COUNT(c.component_id)
            FILTER (WHERE c.state = 'FAILED'),

        COUNT(c.component_id)
            FILTER (WHERE c.state IN ('HEALTHY', 'DEGRADED')) > 0,

        COUNT(c.component_id)
            FILTER (WHERE c.state = 'HEALTHY')
            >= s.minimum_healthy_components

    FROM services s
    LEFT JOIN components c
        ON c.service_id = s.service_id

    WHERE s.service_id = p_service_id

    GROUP BY
        s.service_id,
        s.service_name,
        s.minimum_healthy_components;
$$;

-- Select the highest-priority available replica.
-- FOR UPDATE SKIP LOCKED prevents concurrent workers from
-- selecting the same locked component row.
CREATE OR REPLACE FUNCTION select_available_component(
    p_service_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    selected_id BIGINT;
BEGIN
    SELECT component_id
    INTO selected_id
    FROM components
    WHERE service_id = p_service_id
      AND state IN ('HEALTHY', 'DEGRADED')
      AND active_requests < capacity
    ORDER BY priority, component_id
    FOR UPDATE SKIP LOCKED
    LIMIT 1;

    RETURN selected_id;
END;
$$;

-- Evaluate a component's circuit breaker.
CREATE OR REPLACE FUNCTION evaluate_circuit_breaker(
    p_component_id BIGINT
)
RETURNS circuit_state
LANGUAGE plpgsql
AS $$
DECLARE
    breaker_record circuit_breakers%ROWTYPE;
BEGIN
    SELECT *
    INTO breaker_record
    FROM circuit_breakers
    WHERE component_id = p_component_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Circuit breaker not configured for component %',
            p_component_id;
    END IF;

    IF breaker_record.state = 'OPEN'
       AND breaker_record.opened_at IS NOT NULL
       AND NOW() >= breaker_record.opened_at
           + make_interval(
               secs => breaker_record.recovery_timeout_seconds
           ) THEN

        UPDATE circuit_breakers
        SET state = 'HALF_OPEN',
            last_transition = NOW()
        WHERE breaker_id = breaker_record.breaker_id;

        RETURN 'HALF_OPEN';
    END IF;

    RETURN breaker_record.state;
END;
$$;

-- Record a successful dependency call and close the circuit.
CREATE OR REPLACE PROCEDURE record_circuit_success(
    p_component_id BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE circuit_breakers
    SET state = 'CLOSED',
        failure_count = 0,
        opened_at = NULL,
        last_transition = NOW()
    WHERE component_id = p_component_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Circuit breaker not found for component %',
            p_component_id;
    END IF;
END;
$$;

-- Record a failed dependency call and open the circuit
-- when the configured failure threshold is reached.
CREATE OR REPLACE PROCEDURE record_circuit_failure(
    p_component_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    breaker_record circuit_breakers%ROWTYPE;
BEGIN
    SELECT *
    INTO breaker_record
    FROM circuit_breakers
    WHERE component_id = p_component_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Circuit breaker not found for component %',
            p_component_id;
    END IF;

    UPDATE circuit_breakers
    SET failure_count = failure_count + 1,
        state = CASE
            WHEN state = 'HALF_OPEN'
              OR failure_count + 1 >= failure_threshold
            THEN 'OPEN'::circuit_state
            ELSE state
        END,
        opened_at = CASE
            WHEN state = 'HALF_OPEN'
              OR failure_count + 1 >= failure_threshold
            THEN NOW()
            ELSE opened_at
        END,
        last_transition = CASE
            WHEN state = 'HALF_OPEN'
              OR failure_count + 1 >= failure_threshold
            THEN NOW()
            ELSE last_transition
        END
    WHERE component_id = p_component_id;
END;
$$;

-- Process a request with replica selection and graceful degradation.
-- The caller must use a transaction when invoking this procedure.
CREATE OR REPLACE PROCEDURE process_service_request(
    p_external_request_id UUID,
    p_service_id BIGINT,
    p_resource_key VARCHAR(150)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_component_id BIGINT;
    v_request_id BIGINT;
    v_fallback JSONB;
    v_mode request_mode;
    v_healthy_count BIGINT;
    v_minimum INTEGER;
    v_degradation_allowed BOOLEAN;
BEGIN
    IF p_external_request_id IS NULL
       OR p_resource_key IS NULL
       OR LENGTH(TRIM(p_resource_key)) = 0 THEN
        RAISE EXCEPTION 'Invalid request parameters';
    END IF;

    SELECT
        minimum_healthy_components,
        degradation_allowed
    INTO
        v_minimum,
        v_degradation_allowed
    FROM services
    WHERE service_id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service % does not exist', p_service_id;
    END IF;

    INSERT INTO service_requests (
        external_request_id,
        service_id,
        resource_key,
        request_status,
        started_at
    )
    VALUES (
        p_external_request_id,
        p_service_id,
        p_resource_key,
        'PROCESSING',
        NOW()
    )
    ON CONFLICT (external_request_id) DO NOTHING
    RETURNING request_id INTO v_request_id;

    IF v_request_id IS NULL THEN
        RAISE EXCEPTION
            'Duplicate external request ID: %',
            p_external_request_id;
    END IF;

    SELECT COUNT(*)
    INTO v_healthy_count
    FROM components
    WHERE service_id = p_service_id
      AND state = 'HEALTHY';

    IF v_healthy_count < v_minimum THEN
        IF NOT v_degradation_allowed THEN
            v_mode := 'UNAVAILABLE';
        ELSE
            v_mode := 'FALLBACK';
        END IF;

    ELSE
        v_component_id :=
            select_available_component(p_service_id);

        IF v_component_id IS NOT NULL THEN
            UPDATE components
            SET active_requests = active_requests + 1
            WHERE component_id = v_component_id;

            INSERT INTO request_attempts (
                request_id,
                component_id,
                attempt_number,
                succeeded,
                duration_ms
            )
            VALUES (
                v_request_id,
                v_component_id,
                1,
                TRUE,
                10
            );

            UPDATE components
            SET active_requests = active_requests - 1
            WHERE component_id = v_component_id;

            v_mode := 'NORMAL';

        ELSE
            v_mode := 'FALLBACK';
        END IF;
    END IF;

    IF v_mode IN ('FALLBACK', 'UNAVAILABLE') THEN
        SELECT response_data
        INTO v_fallback
        FROM fallback_responses
        WHERE service_id = p_service_id
          AND resource_key = p_resource_key
          AND enabled = TRUE
          AND (expires_at IS NULL OR expires_at > NOW());

        IF v_fallback IS NULL THEN
            v_mode := 'UNAVAILABLE';
        END IF;
    END IF;

    UPDATE service_requests
    SET request_status = CASE
            WHEN v_mode = 'NORMAL' THEN 'SUCCEEDED'
            WHEN v_mode IN ('DEGRADED', 'FALLBACK') THEN 'DEGRADED'
            ELSE 'FAILED'
        END,
        execution_mode = v_mode,
        selected_component_id = v_component_id,
        attempts = CASE
            WHEN v_component_id IS NULL THEN 0
            ELSE 1
        END,
        completed_at = NOW(),
        error_message = CASE
            WHEN v_mode = 'UNAVAILABLE'
            THEN 'No available component or valid fallback'
            ELSE NULL
        END
    WHERE request_id = v_request_id;

    INSERT INTO operational_metrics (
        service_id,
        total_requests,
        successful_requests,
        failed_requests,
        failovers,
        fallback_responses
    )
    VALUES (
        p_service_id,
        1,
        CASE WHEN v_mode <> 'UNAVAILABLE' THEN 1 ELSE 0 END,
        CASE WHEN v_mode = 'UNAVAILABLE' THEN 1 ELSE 0 END,
        CASE WHEN v_mode = 'FALLBACK' THEN 1 ELSE 0 END,
        CASE WHEN v_mode = 'FALLBACK' THEN 1 ELSE 0 END
    );
END;
$$;

-- Operational reporting view.
CREATE OR REPLACE VIEW service_resilience_report AS
SELECT
    s.service_id,
    s.service_name,

    COUNT(c.component_id) AS total_components,

    COUNT(c.component_id)
        FILTER (WHERE c.state = 'HEALTHY')
        AS healthy_components,

    COUNT(c.component_id)
        FILTER (WHERE c.state = 'DEGRADED')
        AS degraded_components,

    COUNT(c.component_id)
        FILTER (WHERE c.state = 'FAILED')
        AS failed_components,

    COUNT(DISTINCT f.failure_id) AS active_failures,

    COUNT(DISTINCT r.request_id) AS total_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.request_status = 'SUCCEEDED')
        AS successful_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.request_status = 'DEGRADED')
        AS degraded_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.request_status = 'FAILED')
        AS failed_requests

FROM services s

LEFT JOIN components c
    ON c.service_id = s.service_id

LEFT JOIN failure_events f
    ON f.component_id = c.component_id
    AND f.recovered_at IS NULL

LEFT JOIN service_requests r
    ON r.service_id = s.service_id

GROUP BY s.service_id, s.service_name;

-- Sample service configuration.
INSERT INTO services (
    service_name,
    description,
    minimum_healthy_components,
    redundancy_required,
    degradation_allowed
)
VALUES (
    'inventory-api',
    'Inventory processing with redundant service replicas',
    1,
    TRUE,
    TRUE
);

INSERT INTO components (
    service_id,
    component_name,
    component_role,
    state,
    capacity,
    latency_ms,
    priority
)
SELECT
    service_id,
    component_name,
    component_role,
    state,
    capacity,
    latency_ms,
    priority
FROM services
CROSS JOIN (
    VALUES
        ('primary-api', 'PRIMARY', 'HEALTHY'::component_state, 100, 20, 1),
        ('replica-east', 'REPLICA', 'HEALTHY'::component_state, 100, 30, 2),
        ('replica-west', 'REPLICA', 'HEALTHY'::component_state, 100, 35, 3),
        ('reporting-cache', 'CACHE', 'DEGRADED'::component_state, 50, 15, 4)
) AS sample(
    component_name,
    component_role,
    state,
    capacity,
    latency_ms,
    priority
)
WHERE service_name = 'inventory-api';

INSERT INTO circuit_breakers (
    component_id,
    failure_threshold,
    recovery_timeout_seconds
)
SELECT
    component_id,
    3,
    30
FROM components;

INSERT INTO fallback_responses (
    service_id,
    resource_key,
    response_data,
    expires_at
)
SELECT
    service_id,
    'inventory',
    '{"source":"cache","available":true,"version":1}'::jsonb,
    NOW() + INTERVAL '1 day'
FROM services
WHERE service_name = 'inventory-api';

-- Record an operational failure.
UPDATE components
SET state = 'FAILED',
    failure = 'NETWORK',
    last_health_check = NOW()
WHERE component_name = 'primary-api';

INSERT INTO failure_events (
    component_id,
    failure,
    severity,
    description
)
SELECT
    component_id,
    'NETWORK',
    4,
    'Primary API network connectivity failure'
FROM components
WHERE component_name = 'primary-api';

-- Record a recovery operation.
UPDATE components
SET state = 'HEALTHY',
    failure = 'NONE',
    last_health_check = NOW()
WHERE component_name = 'primary-api';

UPDATE failure_events
SET recovered_at = NOW()
WHERE component_id = (
    SELECT component_id
    FROM components
    WHERE component_name = 'primary-api'
)
AND recovered_at IS NULL;

INSERT INTO recovery_events (
    component_id,
    recovery_method,
    recovery_success,
    details
)
SELECT
    component_id,
    'AUTOMATIC_RESTART',
    TRUE,
    'Component restarted and passed health verification'
FROM components
WHERE component_name = 'primary-api';

-- Configure a half-open circuit for demonstration.
UPDATE circuit_breakers
SET state = 'HALF_OPEN',
    failure_count = 3,
    opened_at = NOW() - INTERVAL '1 minute'
WHERE component_id = (
    SELECT component_id
    FROM components
    WHERE component_name = 'replica-east'
);

-- Record successful recovery of the replica dependency.
CALL record_circuit_success(
    (
        SELECT component_id
        FROM components
        WHERE component_name = 'replica-east'
    )
);

-- Process a normal request.
CALL process_service_request(
    '11111111-1111-4111-8111-111111111111',
    (
        SELECT service_id
        FROM services
        WHERE service_name = 'inventory-api'
    ),
    'inventory'
);

-- Demonstrate transaction handling.
-- If request processing fails, the transaction can be rolled back.
SAVEPOINT before_degraded_request;

UPDATE components
SET state = 'FAILED',
    failure = 'OVERLOAD'
WHERE component_name IN ('primary-api', 'replica-east', 'replica-west');

CALL process_service_request(
    '22222222-2222-4222-8222-222222222222',
    (
        SELECT service_id
        FROM services
        WHERE service_name = 'inventory-api'
    ),
    'inventory'
);

-- Restore the primary service after the failure simulation.
UPDATE components
SET state = 'HEALTHY',
    failure = 'NONE'
WHERE component_name IN ('primary-api', 'replica-east', 'replica-west');

-- ============================================================
-- RETRIEVAL
-- ============================================================

SELECT *
FROM services
ORDER BY service_name;

SELECT
    component_name,
    component_role,
    state,
    failure,
    capacity,
    active_requests,
    latency_ms
FROM components
ORDER BY priority;

-- ============================================================
-- HEALTH AND REDUNDANCY EVALUATION
-- ============================================================

SELECT *
FROM evaluate_service_health(
    (
        SELECT service_id
        FROM services
        WHERE service_name = 'inventory-api'
    )
);

SELECT
    service_name,
    total_components,
    healthy_components,
    degraded_components,
    failed_components,
    service_operational,
    redundancy_satisfied
FROM evaluate_service_health(
    (
        SELECT service_id
        FROM services
        WHERE service_name = 'inventory-api'
    )
);

-- ============================================================
-- FAILURE AND RECOVERY HISTORY
-- ============================================================

SELECT
    c.component_name,
    h.previous_state,
    h.current_state,
    h.observed_failure,
    h.observation_time
FROM component_health_history h
JOIN components c
    ON c.component_id = h.component_id
ORDER BY h.observation_time DESC;

SELECT
    c.component_name,
    f.failure,
    f.severity,
    f.description,
    f.detected_at,
    f.recovered_at
FROM failure_events f
JOIN components c
    ON c.component_id = f.component_id
ORDER BY f.detected_at DESC;

-- ============================================================
-- CIRCUIT BREAKER EVALUATION
-- ============================================================

SELECT
    c.component_name,
    cb.state,
    cb.failure_count,
    cb.failure_threshold,
    cb.opened_at
FROM circuit_breakers cb
JOIN components c
    ON c.component_id = cb.component_id
ORDER BY c.component_name;

-- ============================================================
-- REQUEST PROCESSING AND ATTEMPT HISTORY
-- ============================================================

SELECT
    external_request_id,
    resource_key,
    request_status,
    execution_mode,
    attempts,
    error_message,
    completed_at
FROM service_requests
ORDER BY request_id DESC;

SELECT
    r.external_request_id,
    a.attempt_number,
    c.component_name,
    a.succeeded,
    a.error_message,
    a.duration_ms
FROM request_attempts a
JOIN service_requests r
    ON r.request_id = a.request_id
LEFT JOIN components c
    ON c.component_id = a.component_id
ORDER BY r.request_id, a.attempt_number;

-- ============================================================
-- AGGREGATION AND REPORTING
-- ============================================================

SELECT *
FROM service_resilience_report;

SELECT
    service_id,
    SUM(total_requests) AS total_requests,
    SUM(successful_requests) AS successful_requests,
    SUM(failed_requests) AS failed_requests,
    SUM(failovers) AS failovers,
    SUM(fallback_responses) AS fallback_responses,

    ROUND(
        100.0 * SUM(successful_requests)
        / NULLIF(SUM(total_requests), 0),
        2
    ) AS success_percentage

FROM operational_metrics
GROUP BY service_id;

-- ============================================================
-- VALIDATION QUERIES
-- ============================================================

-- Components with invalid operational combinations.
SELECT *
FROM components
WHERE active_requests > capacity
   OR (state = 'FAILED' AND failure = 'NONE');

-- Services with insufficient healthy replicas.
SELECT
    s.service_name,
    COUNT(c.component_id)
        FILTER (WHERE c.state = 'HEALTHY') AS healthy_count,
    s.minimum_healthy_components
FROM services s
LEFT JOIN components c
    ON c.service_id = s.service_id
GROUP BY
    s.service_id,
    s.service_name,
    s.minimum_healthy_components
HAVING COUNT(c.component_id)
    FILTER (WHERE c.state = 'HEALTHY')
    < s.minimum_healthy_components;

-- Expired or disabled fallback records.
SELECT *
FROM fallback_responses
WHERE enabled = FALSE
   OR (expires_at IS NOT NULL AND expires_at <= NOW());

-- Components requiring investigation.
SELECT
    c.component_name,
    c.state,
    c.failure,
    COUNT(f.failure_id) AS unresolved_failures
FROM components c
LEFT JOIN failure_events f
    ON f.component_id = c.component_id
    AND f.recovered_at IS NULL
GROUP BY c.component_id
HAVING COUNT(f.failure_id) > 0;

-- End of demonstration script.
COMMIT;
