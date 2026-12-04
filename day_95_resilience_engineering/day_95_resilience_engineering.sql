/*
===============================================================================
RESILIENCE ENGINEERING DATABASE
PostgreSQL 15+

Domain:
    Service reliability management
    Timeouts
    Retry policies
    Circuit breakers
    Request execution
    Attempt tracking
    Idempotency
    Reliability reporting

The script is self-contained and creates a dedicated schema.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS resilience;

SET search_path TO resilience, public;

-- ============================================================================
-- ENUM TYPES
-- ============================================================================

CREATE TYPE circuit_state AS ENUM (
    'CLOSED',
    'OPEN',
    'HALF_OPEN'
);

CREATE TYPE failure_category AS ENUM (
    'TIMEOUT',
    'TRANSIENT',
    'PERMANENT'
);

CREATE TYPE request_status AS ENUM (
    'PENDING',
    'RUNNING',
    'SUCCEEDED',
    'FAILED',
    'REJECTED',
    'TIMED_OUT'
);

CREATE TYPE attempt_status AS ENUM (
    'RUNNING',
    'SUCCEEDED',
    'FAILED',
    'TIMED_OUT',
    'CANCELLED'
);

-- ============================================================================
-- SERVICES
-- ============================================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_name VARCHAR(120) NOT NULL UNIQUE,
    endpoint TEXT NOT NULL,
    owner_team VARCHAR(100) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_endpoint
        CHECK (endpoint ~ '^https?://'),

    CONSTRAINT valid_service_name
        CHECK (length(trim(service_name)) > 0)
);

-- ============================================================================
-- RESILIENCE POLICIES
-- ============================================================================

CREATE TABLE resilience_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL REFERENCES services(service_id)
        ON DELETE CASCADE,

    policy_name VARCHAR(120) NOT NULL,

    timeout_ms INTEGER NOT NULL,
    max_attempts INTEGER NOT NULL DEFAULT 3,
    initial_delay_ms INTEGER NOT NULL DEFAULT 100,
    max_delay_ms INTEGER NOT NULL DEFAULT 2000,
    backoff_multiplier NUMERIC(5,2) NOT NULL DEFAULT 2.0,
    jitter_ratio NUMERIC(4,3) NOT NULL DEFAULT 0.2,

    failure_threshold INTEGER NOT NULL DEFAULT 5,
    recovery_timeout_ms INTEGER NOT NULL DEFAULT 30000,
    half_open_max_calls INTEGER NOT NULL DEFAULT 1,

    retry_timeouts BOOLEAN NOT NULL DEFAULT TRUE,
    retry_transient_errors BOOLEAN NOT NULL DEFAULT TRUE,
    retry_permanent_errors BOOLEAN NOT NULL DEFAULT FALSE,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_service_policy
        UNIQUE (service_id, policy_name),

    CONSTRAINT positive_timeout
        CHECK (timeout_ms > 0),

    CONSTRAINT valid_attempts
        CHECK (max_attempts BETWEEN 1 AND 20),

    CONSTRAINT valid_delays
        CHECK (
            initial_delay_ms >= 0
            AND max_delay_ms >= initial_delay_ms
        ),

    CONSTRAINT valid_multiplier
        CHECK (backoff_multiplier >= 1),

    CONSTRAINT valid_jitter
        CHECK (jitter_ratio BETWEEN 0 AND 1),

    CONSTRAINT valid_failure_threshold
        CHECK (failure_threshold >= 1),

    CONSTRAINT valid_recovery_timeout
        CHECK (recovery_timeout_ms >= 0),

    CONSTRAINT valid_half_open_calls
        CHECK (half_open_max_calls >= 1)
);

CREATE INDEX idx_policy_service_enabled
    ON resilience_policies(service_id, enabled);

-- ============================================================================
-- CIRCUIT BREAKER INSTANCES
-- ============================================================================

CREATE TABLE circuit_breakers (
    breaker_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL REFERENCES services(service_id)
        ON DELETE CASCADE,

    policy_id BIGINT NOT NULL REFERENCES resilience_policies(policy_id)
        ON DELETE CASCADE,

    state circuit_state NOT NULL DEFAULT 'CLOSED',

    consecutive_failures INTEGER NOT NULL DEFAULT 0,
    active_probes INTEGER NOT NULL DEFAULT 0,

    opened_at TIMESTAMPTZ,
    last_state_change TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT one_breaker_per_service_policy
        UNIQUE (service_id, policy_id),

    CONSTRAINT nonnegative_failures
        CHECK (consecutive_failures >= 0),

    CONSTRAINT nonnegative_probes
        CHECK (active_probes >= 0),

    CONSTRAINT valid_open_timestamp
        CHECK (
            state <> 'OPEN'
            OR opened_at IS NOT NULL
        )
);

CREATE INDEX idx_breaker_state
    ON circuit_breakers(state, updated_at);

-- ============================================================================
-- IDEMPOTENCY RECORDS
-- ============================================================================

CREATE TABLE idempotency_records (
    idempotency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL REFERENCES services(service_id),

    idempotency_key VARCHAR(255) NOT NULL,

    request_hash CHAR(64) NOT NULL,

    response_payload JSONB,

    completed BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    completed_at TIMESTAMPTZ,

    CONSTRAINT unique_idempotency_key
        UNIQUE(service_id, idempotency_key),

    CONSTRAINT valid_hash
        CHECK (request_hash ~ '^[0-9a-f]{64}$')
);

CREATE INDEX idx_idempotency_created
    ON idempotency_records(created_at);

-- ============================================================================
-- REQUESTS
-- ============================================================================

CREATE TABLE service_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL REFERENCES services(service_id),

    policy_id BIGINT NOT NULL REFERENCES resilience_policies(policy_id),

    idempotency_id BIGINT REFERENCES idempotency_records(idempotency_id),

    correlation_id UUID NOT NULL DEFAULT gen_random_uuid(),

    request_payload JSONB NOT NULL DEFAULT '{}'::jsonb,

    response_payload JSONB,

    status request_status NOT NULL DEFAULT 'PENDING',

    total_attempts INTEGER NOT NULL DEFAULT 0,

    total_duration_ms BIGINT,

    last_error TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    completed_at TIMESTAMPTZ,

    CONSTRAINT unique_correlation_id
        UNIQUE(correlation_id),

    CONSTRAINT valid_attempt_count
        CHECK (total_attempts >= 0),

    CONSTRAINT valid_duration
        CHECK (
            total_duration_ms IS NULL
            OR total_duration_ms >= 0
        )
);

CREATE INDEX idx_requests_service_status
    ON service_requests(service_id, status, created_at DESC);

CREATE INDEX idx_requests_created
    ON service_requests(created_at DESC);

CREATE INDEX idx_requests_correlation
    ON service_requests(correlation_id);

CREATE INDEX idx_requests_payload
    ON service_requests USING GIN(request_payload);

-- ============================================================================
-- REQUEST ATTEMPTS
-- ============================================================================

CREATE TABLE request_attempts (
    attempt_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id BIGINT NOT NULL REFERENCES service_requests(request_id)
        ON DELETE CASCADE,

    attempt_number INTEGER NOT NULL,

    status attempt_status NOT NULL DEFAULT 'RUNNING',

    failure_type failure_category,

    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    completed_at TIMESTAMPTZ,

    duration_ms BIGINT,

    error_message TEXT,

    http_status INTEGER,

    CONSTRAINT unique_request_attempt
        UNIQUE(request_id, attempt_number),

    CONSTRAINT valid_attempt_number
        CHECK (attempt_number >= 1),

    CONSTRAINT valid_http_status
        CHECK (
            http_status IS NULL
            OR http_status BETWEEN 100 AND 599
        ),

    CONSTRAINT valid_attempt_duration
        CHECK (duration_ms IS NULL OR duration_ms >= 0)
);

CREATE INDEX idx_attempts_request
    ON request_attempts(request_id, attempt_number);

CREATE INDEX idx_attempts_failure
    ON request_attempts(failure_type, started_at DESC);

-- ============================================================================
-- CIRCUIT BREAKER EVENT HISTORY
-- ============================================================================

CREATE TABLE circuit_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    breaker_id BIGINT NOT NULL REFERENCES circuit_breakers(breaker_id)
        ON DELETE CASCADE,

    previous_state circuit_state NOT NULL,

    new_state circuit_state NOT NULL,

    reason TEXT NOT NULL,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_circuit_events_history
    ON circuit_events(breaker_id, occurred_at DESC);

-- ============================================================================
-- CIRCUIT STATE EVENT TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION record_circuit_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.state IS DISTINCT FROM NEW.state THEN

        NEW.last_state_change := CURRENT_TIMESTAMP;

        INSERT INTO circuit_events (
            breaker_id,
            previous_state,
            new_state,
            reason
        )
        VALUES (
            NEW.breaker_id,
            OLD.state,
            NEW.state,
            'Circuit breaker state transition'
        );

    END IF;

    NEW.updated_at := CURRENT_TIMESTAMP;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_circuit_transition
BEFORE UPDATE ON circuit_breakers
FOR EACH ROW
EXECUTE FUNCTION record_circuit_transition();

-- ============================================================================
-- ATTEMPT COMPLETION VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION validate_attempt_completion()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'RUNNING' THEN
        IF NEW.completed_at IS NOT NULL THEN
            RAISE EXCEPTION
                'Running attempt cannot have completion timestamp';
        END IF;

        RETURN NEW;
    END IF;

    IF NEW.completed_at IS NULL THEN
        NEW.completed_at := CURRENT_TIMESTAMP;
    END IF;

    IF NEW.completed_at < NEW.started_at THEN
        RAISE EXCEPTION
            'Completion timestamp cannot precede start timestamp';
    END IF;

    IF NEW.duration_ms IS NULL THEN
        NEW.duration_ms :=
            GREATEST(
                0,
                (EXTRACT(EPOCH FROM (
                    NEW.completed_at - NEW.started_at
                )) * 1000)::BIGINT
            );
    END IF;

    IF NEW.status = 'TIMED_OUT'
       AND NEW.failure_type IS DISTINCT FROM 'TIMEOUT' THEN
        RAISE EXCEPTION
            'Timed-out attempt must have TIMEOUT failure category';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_attempt
BEFORE INSERT OR UPDATE ON request_attempts
FOR EACH ROW
EXECUTE FUNCTION validate_attempt_completion();

-- ============================================================================
-- REQUEST ATTEMPT COUNT MAINTENANCE
-- ============================================================================

CREATE OR REPLACE FUNCTION update_request_attempt_count()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE service_requests
    SET total_attempts = (
        SELECT COUNT(*)
        FROM request_attempts
        WHERE request_id = NEW.request_id
    )
    WHERE request_id = NEW.request_id;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_attempt_count
AFTER INSERT ON request_attempts
FOR EACH ROW
EXECUTE FUNCTION update_request_attempt_count();

-- ============================================================================
-- CIRCUIT BREAKER FAILURE PROCESSING
-- ============================================================================

CREATE OR REPLACE FUNCTION record_breaker_failure(
    p_breaker_id BIGINT
)
RETURNS circuit_state
LANGUAGE plpgsql
AS $$
DECLARE
    v_breaker circuit_breakers%ROWTYPE;
    v_threshold INTEGER;
    v_new_state circuit_state;
BEGIN
    SELECT *
    INTO v_breaker
    FROM circuit_breakers
    WHERE breaker_id = p_breaker_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Circuit breaker % does not exist',
            p_breaker_id;
    END IF;

    SELECT failure_threshold
    INTO v_threshold
    FROM resilience_policies
    WHERE policy_id = v_breaker.policy_id
    FOR SHARE;

    IF v_breaker.state = 'HALF_OPEN' THEN

        UPDATE circuit_breakers
        SET state = 'OPEN',
            opened_at = CURRENT_TIMESTAMP,
            consecutive_failures = consecutive_failures + 1,
            active_probes = 0
        WHERE breaker_id = p_breaker_id
        RETURNING state INTO v_new_state;

    ELSE

        UPDATE circuit_breakers
        SET consecutive_failures = consecutive_failures + 1,
            state = CASE
                WHEN consecutive_failures + 1 >= v_threshold
                    THEN 'OPEN'::circuit_state
                ELSE state
            END,
            opened_at = CASE
                WHEN consecutive_failures + 1 >= v_threshold
                    THEN CURRENT_TIMESTAMP
                ELSE opened_at
            END
        WHERE breaker_id = p_breaker_id
        RETURNING state INTO v_new_state;

    END IF;

    RETURN v_new_state;
END;
$$;

-- ============================================================================
-- CIRCUIT BREAKER SUCCESS PROCESSING
-- ============================================================================

CREATE OR REPLACE FUNCTION record_breaker_success(
    p_breaker_id BIGINT
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE circuit_breakers
    SET state = 'CLOSED',
        consecutive_failures = 0,
        active_probes = 0,
        opened_at = NULL
    WHERE breaker_id = p_breaker_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Circuit breaker % does not exist',
            p_breaker_id;
    END IF;
END;
$$;

-- ============================================================================
-- REQUEST ELIGIBILITY EVALUATION
-- ============================================================================

CREATE OR REPLACE FUNCTION evaluate_request(
    p_request_id BIGINT
)
RETURNS TABLE (
    request_id BIGINT,
    service_name VARCHAR,
    circuit circuit_state,
    eligible BOOLEAN,
    reason TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_request service_requests%ROWTYPE;
    v_policy resilience_policies%ROWTYPE;
    v_breaker circuit_breakers%ROWTYPE;
BEGIN
    SELECT *
    INTO v_request
    FROM service_requests
    WHERE service_requests.request_id = p_request_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request % not found', p_request_id;
    END IF;

    SELECT *
    INTO v_policy
    FROM resilience_policies
    WHERE policy_id = v_request.policy_id;

    SELECT *
    INTO v_breaker
    FROM circuit_breakers
    WHERE service_id = v_request.service_id
      AND policy_id = v_request.policy_id;

    RETURN QUERY
    SELECT
        v_request.request_id,
        s.service_name,
        v_breaker.state,
        (
            s.enabled
            AND v_policy.enabled
            AND v_request.status = 'PENDING'
            AND v_breaker.state = 'CLOSED'
        ),
        CASE
            WHEN NOT s.enabled
                THEN 'Service disabled'
            WHEN NOT v_policy.enabled
                THEN 'Policy disabled'
            WHEN v_request.status <> 'PENDING'
                THEN 'Request is not pending'
            WHEN v_breaker.state <> 'CLOSED'
                THEN 'Circuit is not accepting ordinary requests'
            ELSE 'Request is eligible'
        END
    FROM services s
    WHERE s.service_id = v_request.service_id;
END;
$$;

-- ============================================================================
-- CIRCUIT RECOVERY EVALUATION
-- ============================================================================

CREATE OR REPLACE FUNCTION evaluate_circuit_recovery(
    p_breaker_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_breaker circuit_breakers%ROWTYPE;
    v_recovery_ms INTEGER;
BEGIN
    SELECT *
    INTO v_breaker
    FROM circuit_breakers
    WHERE breaker_id = p_breaker_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Circuit breaker not found';
    END IF;

    IF v_breaker.state <> 'OPEN' THEN
        RETURN FALSE;
    END IF;

    SELECT recovery_timeout_ms
    INTO v_recovery_ms
    FROM resilience_policies
    WHERE policy_id = v_breaker.policy_id;

    IF CURRENT_TIMESTAMP >=
        v_breaker.opened_at
        + make_interval(secs => v_recovery_ms / 1000.0) THEN

        UPDATE circuit_breakers
        SET state = 'HALF_OPEN',
            active_probes = 0
        WHERE breaker_id = p_breaker_id;

        RETURN TRUE;
    END IF;

    RETURN FALSE;
END;
$$;

-- ============================================================================
-- RELIABILITY REPORTING VIEW
-- ============================================================================

CREATE OR REPLACE VIEW service_reliability_report AS
SELECT
    s.service_id,
    s.service_name,

    COUNT(DISTINCT r.request_id) AS total_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.status = 'SUCCEEDED') AS successful_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.status = 'FAILED') AS failed_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (WHERE r.status = 'TIMED_OUT') AS timed_out_requests,

    COALESCE(
        ROUND(
            100.0 *
            COUNT(DISTINCT r.request_id)
                FILTER (WHERE r.status = 'SUCCEEDED')
            / NULLIF(COUNT(DISTINCT r.request_id), 0),
            2
        ),
        0
    ) AS success_rate_percent,

    COALESCE(AVG(r.total_duration_ms), 0)
        AS average_duration_ms

FROM services s
LEFT JOIN service_requests r
    ON r.service_id = s.service_id

GROUP BY s.service_id, s.service_name;

-- ============================================================================
-- SAMPLE SERVICES
-- ============================================================================

INSERT INTO services (
    service_name,
    endpoint,
    owner_team
)
VALUES
(
    'Payment Gateway',
    'https://payments.example.com/api',
    'Financial Systems'
),
(
    'Inventory Service',
    'https://inventory.example.com/api',
    'Supply Chain'
),
(
    'Notification Service',
    'https://notifications.example.com/api',
    'Platform Engineering'
);

-- ============================================================================
-- SAMPLE POLICIES
-- ============================================================================

INSERT INTO resilience_policies (
    service_id,
    policy_name,
    timeout_ms,
    max_attempts,
    initial_delay_ms,
    max_delay_ms,
    backoff_multiplier,
    jitter_ratio,
    failure_threshold,
    recovery_timeout_ms,
    half_open_max_calls
)
SELECT
    service_id,
    'Standard Reliability Policy',
    1500,
    3,
    100,
    2000,
    2.0,
    0.2,
    3,
    5000,
    1
FROM services;

-- ============================================================================
-- INITIAL CIRCUIT BREAKERS
-- ============================================================================

INSERT INTO circuit_breakers (
    service_id,
    policy_id,
    state
)
SELECT
    p.service_id,
    p.policy_id,
    'CLOSED'
FROM resilience_policies p;

-- ============================================================================
-- SAMPLE IDEMPOTENCY RECORDS
-- ============================================================================

INSERT INTO idempotency_records (
    service_id,
    idempotency_key,
    request_hash,
    response_payload,
    completed,
    completed_at
)
SELECT
    service_id,
    'PAYMENT-KEY-001',
    repeat('a', 64),
    '{"transaction_id":"TXN-001","status":"COMPLETED"}'::jsonb,
    TRUE,
    CURRENT_TIMESTAMP
FROM services
WHERE service_name = 'Payment Gateway';

-- ============================================================================
-- SAMPLE REQUESTS
-- ============================================================================

INSERT INTO service_requests (
    service_id,
    policy_id,
    request_payload,
    status,
    total_duration_ms,
    completed_at
)
SELECT
    s.service_id,
    p.policy_id,
    '{"amount":2500,"currency":"INR"}'::jsonb,
    'SUCCEEDED',
    350,
    CURRENT_TIMESTAMP
FROM services s
JOIN resilience_policies p
    ON p.service_id = s.service_id
WHERE s.service_name = 'Payment Gateway';

INSERT INTO service_requests (
    service_id,
    policy_id,
    request_payload,
    status,
    total_duration_ms,
    last_error,
    completed_at
)
SELECT
    s.service_id,
    p.policy_id,
    '{"amount":5000,"currency":"INR"}'::jsonb,
    'FAILED',
    2200,
    'Upstream service unavailable',
    CURRENT_TIMESTAMP
FROM services s
JOIN resilience_policies p
    ON p.service_id = s.service_id
WHERE s.service_name = 'Payment Gateway';

INSERT INTO service_requests (
    service_id,
    policy_id,
    request_payload,
    status
)
SELECT
    s.service_id,
    p.policy_id,
    '{"sku":"ITEM-101"}'::jsonb,
    'PENDING'
FROM services s
JOIN resilience_policies p
    ON p.service_id = s.service_id
WHERE s.service_name = 'Inventory Service';

INSERT INTO service_requests (
    service_id,
    policy_id,
    request_payload,
    status,
    total_duration_ms,
    last_error,
    completed_at
)
SELECT
    s.service_id,
    p.policy_id,
    '{"message":"Order confirmation"}'::jsonb,
    'TIMED_OUT',
    1500,
    'Request exceeded configured timeout',
    CURRENT_TIMESTAMP
FROM services s
JOIN resilience_policies p
    ON p.service_id = s.service_id
WHERE s.service_name = 'Notification Service';

-- ============================================================================
-- SAMPLE ATTEMPTS
-- ============================================================================

INSERT INTO request_attempts (
    request_id,
    attempt_number,
    status,
    failure_type,
    duration_ms,
    error_message,
    completed_at
)
SELECT
    request_id,
    1,
    'FAILED',
    'TRANSIENT',
    100,
    'Temporary upstream failure',
    CURRENT_TIMESTAMP
FROM service_requests
WHERE status = 'SUCCEEDED'
LIMIT 1;

INSERT INTO request_attempts (
    request_id,
    attempt_number,
    status,
    failure_type,
    duration_ms,
    error_message,
    completed_at
)
SELECT
    request_id,
    2,
    'SUCCEEDED',
    NULL,
    250,
    NULL,
    CURRENT_TIMESTAMP
FROM service_requests
WHERE status = 'SUCCEEDED'
LIMIT 1;

INSERT INTO request_attempts (
    request_id,
    attempt_number,
    status,
    failure_type,
    duration_ms,
    error_message,
    completed_at
)
SELECT
    request_id,
    1,
    'TIMED_OUT',
    'TIMEOUT',
    1500,
    'Upstream request exceeded timeout',
    CURRENT_TIMESTAMP
FROM service_requests
WHERE status = 'TIMED_OUT'
LIMIT 1;

-- ============================================================================
-- EXAMPLE FAILURE STATE
-- ============================================================================

UPDATE circuit_breakers
SET state = 'OPEN',
    consecutive_failures = 3,
    opened_at = CURRENT_TIMESTAMP - INTERVAL '10 seconds'
WHERE service_id = (
    SELECT service_id
    FROM services
    WHERE service_name = 'Notification Service'
);

COMMIT;

-- ============================================================================
-- RETRIEVAL QUERIES
-- ============================================================================

-- List services and their resilience configurations.
SELECT
    s.service_name,
    p.timeout_ms,
    p.max_attempts,
    p.initial_delay_ms,
    p.max_delay_ms,
    p.failure_threshold,
    p.recovery_timeout_ms
FROM services s
JOIN resilience_policies p
    ON p.service_id = s.service_id
ORDER BY s.service_name;

-- Retrieve request execution history.
SELECT
    r.request_id,
    s.service_name,
    r.status,
    r.total_attempts,
    r.total_duration_ms,
    r.last_error
FROM service_requests r
JOIN services s
    ON s.service_id = r.service_id
ORDER BY r.created_at DESC;

-- Retrieve individual attempts.
SELECT
    a.request_id,
    a.attempt_number,
    a.status,
    a.failure_type,
    a.duration_ms,
    a.error_message
FROM request_attempts a
ORDER BY a.request_id, a.attempt_number;

-- ============================================================================
-- VALIDATION QUERIES
-- ============================================================================

-- Identify services without enabled policies.
SELECT
    s.service_name
FROM services s
LEFT JOIN resilience_policies p
    ON p.service_id = s.service_id
    AND p.enabled = TRUE
WHERE p.policy_id IS NULL;

-- Identify attempts exceeding configured timeouts.
SELECT
    r.request_id,
    s.service_name,
    a.attempt_number,
    a.duration_ms,
    p.timeout_ms
FROM request_attempts a
JOIN service_requests r
    ON r.request_id = a.request_id
JOIN services s
    ON s.service_id = r.service_id
JOIN resilience_policies p
    ON p.policy_id = r.policy_id
WHERE a.duration_ms > p.timeout_ms;

-- Identify retry policy violations.
SELECT
    request_id,
    total_attempts,
    p.max_attempts
FROM service_requests r
JOIN resilience_policies p
    ON p.policy_id = r.policy_id
WHERE r.total_attempts > p.max_attempts;

-- ============================================================================
-- AGGREGATION AND REPORTING
-- ============================================================================

SELECT *
FROM service_reliability_report
ORDER BY success_rate_percent ASC;

-- Failure distribution by category.
SELECT
    failure_type,
    COUNT(*) AS failure_count,
    ROUND(AVG(duration_ms), 2) AS average_duration_ms
FROM request_attempts
WHERE failure_type IS NOT NULL
GROUP BY failure_type
ORDER BY failure_count DESC;

-- Retry frequency.
SELECT
    s.service_name,
    COUNT(*) AS requests,
    SUM(r.total_attempts) AS total_attempts,
    ROUND(
        AVG(r.total_attempts),
        2
    ) AS average_attempts
FROM service_requests r
JOIN services s
    ON s.service_id = r.service_id
GROUP BY s.service_name;

-- Circuit breaker state report.
SELECT
    s.service_name,
    b.state,
    b.consecutive_failures,
    b.active_probes,
    b.opened_at
FROM circuit_breakers b
JOIN services s
    ON s.service_id = b.service_id;

-- ============================================================================
-- CTE: REQUEST RELIABILITY CLASSIFICATION
-- ============================================================================

WITH request_statistics AS (
    SELECT
        r.request_id,
        s.service_name,
        r.status,
        r.total_attempts,
        r.total_duration_ms,
        p.timeout_ms,
        p.max_attempts
    FROM service_requests r
    JOIN services s
        ON s.service_id = r.service_id
    JOIN resilience_policies p
        ON p.policy_id = r.policy_id
)
SELECT
    request_id,
    service_name,
    status,
    CASE
        WHEN total_attempts > max_attempts
            THEN 'RETRY_LIMIT_VIOLATION'
        WHEN total_duration_ms > timeout_ms * max_attempts
            THEN 'HIGH_LATENCY'
        WHEN status = 'SUCCEEDED'
            THEN 'HEALTHY'
        WHEN status = 'TIMED_OUT'
            THEN 'TIMEOUT_FAILURE'
        ELSE 'REQUIRES_INVESTIGATION'
    END AS reliability_classification
FROM request_statistics
ORDER BY request_id;

-- ============================================================================
-- WORKFLOW PROCESSING
-- ============================================================================

-- Move one eligible pending request into RUNNING.
-- The transaction prevents concurrent workers from claiming
-- the same request through this processing path.

BEGIN;

WITH candidate AS (
    SELECT r.request_id
    FROM service_requests r
    JOIN services s
        ON s.service_id = r.service_id
    JOIN resilience_policies p
        ON p.policy_id = r.policy_id
    JOIN circuit_breakers b
        ON b.service_id = r.service_id
        AND b.policy_id = r.policy_id
    WHERE r.status = 'PENDING'
      AND s.enabled = TRUE
      AND p.enabled = TRUE
      AND b.state = 'CLOSED'
    ORDER BY r.created_at
    FOR UPDATE OF r SKIP LOCKED
    LIMIT 1
)
UPDATE service_requests r
SET status = 'RUNNING'
FROM candidate c
WHERE r.request_id = c.request_id
RETURNING r.request_id, r.status;

COMMIT;

-- ============================================================================
-- ELIGIBILITY DETERMINATION
-- ============================================================================

SELECT *
FROM evaluate_request(
    (
        SELECT request_id
        FROM service_requests
        WHERE status = 'PENDING'
        ORDER BY request_id
        LIMIT 1
    )
);

-- ============================================================================
-- CIRCUIT BREAKER PROCESSING EXAMPLE
-- ============================================================================

-- Record a failure for a selected breaker.
-- The function locks the breaker row and updates its state atomically.

SELECT record_breaker_failure(
    (
        SELECT breaker_id
        FROM circuit_breakers
        WHERE state = 'CLOSED'
        ORDER BY breaker_id
        LIMIT 1
    )
);

-- Check whether an OPEN circuit can enter HALF_OPEN.
SELECT evaluate_circuit_recovery(
    (
        SELECT breaker_id
        FROM circuit_breakers
        WHERE state = 'OPEN'
        ORDER BY breaker_id
        LIMIT 1
    )
);

-- ============================================================================
-- TRANSACTIONAL SUCCESS PROCESSING
-- ============================================================================

BEGIN;

-- A successful recovery probe closes the circuit.
UPDATE circuit_breakers
SET state = 'CLOSED',
    consecutive_failures = 0,
    active_probes = 0,
    opened_at = NULL
WHERE state = 'HALF_OPEN'
  AND breaker_id = (
      SELECT breaker_id
      FROM circuit_breakers
      WHERE state = 'HALF_OPEN'
      ORDER BY breaker_id
      LIMIT 1
      FOR UPDATE
  );

COMMIT;

-- ============================================================================
-- OPERATIONAL MONITORING
-- ============================================================================

-- Requests currently running.
SELECT
    r.request_id,
    s.service_name,
    r.created_at,
    r.total_attempts
FROM service_requests r
JOIN services s
    ON s.service_id = r.service_id
WHERE r.status = 'RUNNING';

-- OPEN circuits requiring operational attention.
SELECT
    s.service_name,
    b.breaker_id,
    b.opened_at,
    b.consecutive_failures,
    p.recovery_timeout_ms
FROM circuit_breakers b
JOIN services s
    ON s.service_id = b.service_id
JOIN resilience_policies p
    ON p.policy_id = b.policy_id
WHERE b.state = 'OPEN';

-- Recent circuit transitions.
SELECT
    s.service_name,
    e.previous_state,
    e.new_state,
    e.reason,
    e.occurred_at
FROM circuit_events e
JOIN circuit_breakers b
    ON b.breaker_id = e.breaker_id
JOIN services s
    ON s.service_id = b.service_id
ORDER BY e.occurred_at DESC;

-- ============================================================================
-- DATABASE DESIGN NOTES
-- ============================================================================
--
-- 1. Policies are configuration records, not execution attempts.
-- 2. Requests represent logical operations.
-- 3. Attempts represent individual transport executions.
-- 4. Idempotency records prevent duplicate business effects.
-- 5. Circuit breaker rows represent current state.
-- 6. Circuit events preserve transition history.
-- 7. Failure classification determines retry eligibility.
-- 8. Row-level locks serialize concurrent breaker updates.
-- 9. SKIP LOCKED supports multiple database-backed workers.
-- 10. Production deployments should use least-privilege database roles,
--     retention policies, encrypted sensitive payloads, and connection
--     pooling.
--
-- A database transaction alone cannot enforce a network timeout.
-- The application transport must enforce actual request deadlines.
--
-- PostgreSQL is the durable policy and reporting layer. Runtime circuit
-- state should normally remain in a low-latency application component
-- or a carefully coordinated distributed state store.
--
-- ============================================================================
