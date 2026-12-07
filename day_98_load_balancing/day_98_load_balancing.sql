/*
 * LOAD BALANCING MANAGEMENT DATABASE
 *
 * PostgreSQL 15+
 *
 * Models:
 *   Load balancing pools
 *   Backend servers
 *   Balancing algorithms
 *   Active health checks
 *   Health-state transitions
 *   Request assignments
 *   Connection accounting
 *   Failover events
 *   Operational metrics
 *
 * The database functions provide transactional backend selection
 * and connection accounting. Actual HTTP forwarding and network
 * probing remain responsibilities of the load-balancer service.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS load_balancing;

SET search_path TO load_balancing, public;

-- ============================================================
-- 1. DOMAIN TYPES
-- ============================================================

CREATE TYPE backend_status AS ENUM (
    'healthy',
    'unhealthy',
    'recovering',
    'disabled'
);

CREATE TYPE balancing_algorithm AS ENUM (
    'round_robin',
    'weighted_round_robin',
    'least_connections'
);

CREATE TYPE request_status AS ENUM (
    'pending',
    'assigned',
    'completed',
    'failed'
);

CREATE TYPE health_result AS ENUM (
    'success',
    'failure',
    'timeout'
);

CREATE TYPE http_method AS ENUM (
    'GET',
    'HEAD',
    'OPTIONS',
    'POST',
    'PUT',
    'DELETE'
);

-- ============================================================
-- 2. POOLS
-- ============================================================

CREATE TABLE pools (
    pool_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    pool_name VARCHAR(100) NOT NULL UNIQUE,

    algorithm balancing_algorithm NOT NULL
        DEFAULT 'round_robin',

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    failure_threshold INTEGER NOT NULL DEFAULT 2
        CHECK (failure_threshold > 0),

    recovery_threshold INTEGER NOT NULL DEFAULT 2
        CHECK (recovery_threshold > 0),

    max_failover_attempts INTEGER NOT NULL DEFAULT 2
        CHECK (max_failover_attempts >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (LENGTH(TRIM(pool_name)) > 0)
);

-- ============================================================
-- 3. BACKEND SERVERS
-- ============================================================

CREATE TABLE backends (
    backend_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    pool_id BIGINT NOT NULL
        REFERENCES pools(pool_id)
        ON DELETE CASCADE,

    backend_name VARCHAR(100) NOT NULL,

    host INET NOT NULL,

    port INTEGER NOT NULL
        CHECK (port BETWEEN 1 AND 65535),

    weight INTEGER NOT NULL DEFAULT 1
        CHECK (weight > 0),

    max_connections INTEGER NOT NULL DEFAULT 100
        CHECK (max_connections > 0),

    active_connections INTEGER NOT NULL DEFAULT 0
        CHECK (active_connections >= 0),

    status backend_status NOT NULL DEFAULT 'healthy',

    consecutive_failures INTEGER NOT NULL DEFAULT 0
        CHECK (consecutive_failures >= 0),

    consecutive_successes INTEGER NOT NULL DEFAULT 0
        CHECK (consecutive_successes >= 0),

    total_requests BIGINT NOT NULL DEFAULT 0
        CHECK (total_requests >= 0),

    total_failures BIGINT NOT NULL DEFAULT 0
        CHECK (total_failures >= 0),

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    last_health_check TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(pool_id, backend_name),
    UNIQUE(pool_id, host, port)
);

CREATE INDEX idx_backends_pool_status
    ON backends(pool_id, status, enabled);

CREATE INDEX idx_backends_pool_connections
    ON backends(pool_id, active_connections)
    WHERE status = 'healthy' AND enabled = TRUE;

-- ============================================================
-- 4. HEALTH CHECK HISTORY
-- ============================================================

CREATE TABLE health_checks (
    health_check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    backend_id BIGINT NOT NULL
        REFERENCES backends(backend_id)
        ON DELETE CASCADE,

    result health_result NOT NULL,

    response_time_ms NUMERIC(12,3)
        CHECK (
            response_time_ms IS NULL OR
            response_time_ms >= 0
        ),

    http_status_code INTEGER
        CHECK (
            http_status_code IS NULL OR
            http_status_code BETWEEN 100 AND 599
        ),

    error_message TEXT,

    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_health_checks_backend_time
    ON health_checks(backend_id, checked_at DESC);

-- ============================================================
-- 5. HEALTH-STATE TRANSITIONS
-- ============================================================

CREATE TABLE backend_state_history (
    transition_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    backend_id BIGINT NOT NULL
        REFERENCES backends(backend_id)
        ON DELETE CASCADE,

    previous_status backend_status NOT NULL,

    new_status backend_status NOT NULL,

    reason TEXT NOT NULL,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_backend_state_history
    ON backend_state_history(backend_id, changed_at DESC);

-- ============================================================
-- 6. REQUESTS
-- ============================================================

CREATE TABLE requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    external_request_id VARCHAR(120) NOT NULL UNIQUE,

    pool_id BIGINT NOT NULL
        REFERENCES pools(pool_id),

    method http_method NOT NULL DEFAULT 'GET',

    request_path TEXT NOT NULL,

    client_key VARCHAR(200),

    retry_safe BOOLEAN GENERATED ALWAYS AS (
        method IN ('GET', 'HEAD', 'OPTIONS')
    ) STORED,

    status request_status NOT NULL DEFAULT 'pending',

    selected_backend_id BIGINT
        REFERENCES backends(backend_id)
        ON DELETE SET NULL,

    attempt_count INTEGER NOT NULL DEFAULT 0
        CHECK (attempt_count >= 0),

    response_time_ms NUMERIC(12,3)
        CHECK (
            response_time_ms IS NULL OR
            response_time_ms >= 0
        ),

    error_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CHECK (LENGTH(TRIM(external_request_id)) > 0),
    CHECK (request_path LIKE '/%')
);

CREATE INDEX idx_requests_pool_created
    ON requests(pool_id, created_at DESC);

CREATE INDEX idx_requests_status
    ON requests(status, created_at DESC);

CREATE INDEX idx_requests_backend
    ON requests(selected_backend_id, created_at DESC);

-- ============================================================
-- 7. FAILOVER EVENTS
-- ============================================================

CREATE TABLE failover_events (
    failover_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id BIGINT NOT NULL
        REFERENCES requests(request_id)
        ON DELETE CASCADE,

    failed_backend_id BIGINT
        REFERENCES backends(backend_id)
        ON DELETE SET NULL,

    replacement_backend_id BIGINT
        REFERENCES backends(backend_id)
        ON DELETE SET NULL,

    reason TEXT NOT NULL,

    successful BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_failover_request
    ON failover_events(request_id, created_at);

-- ============================================================
-- 8. ROUND-ROBIN CURSOR
-- ============================================================

CREATE TABLE pool_cursors (
    pool_id BIGINT PRIMARY KEY
        REFERENCES pools(pool_id)
        ON DELETE CASCADE,

    last_backend_id BIGINT,

    last_updated TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 9. REQUEST CONNECTION ACCOUNTING
-- ============================================================

CREATE TABLE connection_leases (
    lease_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id BIGINT NOT NULL UNIQUE
        REFERENCES requests(request_id)
        ON DELETE CASCADE,

    backend_id BIGINT NOT NULL
        REFERENCES backends(backend_id),

    acquired_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    released_at TIMESTAMPTZ
);

CREATE INDEX idx_connection_leases_backend
    ON connection_leases(backend_id)
    WHERE released_at IS NULL;

-- ============================================================
-- 10. AUDIT TRIGGER FOR HEALTH TRANSITIONS
-- ============================================================

CREATE OR REPLACE FUNCTION audit_backend_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status THEN
        INSERT INTO backend_state_history (
            backend_id,
            previous_status,
            new_status,
            reason
        )
        VALUES (
            NEW.backend_id,
            OLD.status,
            NEW.status,
            'Backend health or administrative state changed'
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_backend_status_audit
AFTER UPDATE OF status ON backends
FOR EACH ROW
EXECUTE FUNCTION audit_backend_status();

-- ============================================================
-- 11. HEALTH CHECK PROCESSING
-- ============================================================

CREATE OR REPLACE FUNCTION record_health_check(
    p_backend_id BIGINT,
    p_result health_result,
    p_response_time_ms NUMERIC DEFAULT NULL,
    p_http_status_code INTEGER DEFAULT NULL,
    p_error_message TEXT DEFAULT NULL
)
RETURNS backend_status
LANGUAGE plpgsql
AS $$
DECLARE
    v_backend backends%ROWTYPE;
    v_pool pools%ROWTYPE;
    v_new_status backend_status;
    v_failure_count INTEGER;
    v_success_count INTEGER;
BEGIN
    SELECT *
    INTO v_backend
    FROM backends
    WHERE backend_id = p_backend_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Backend % does not exist', p_backend_id;
    END IF;

    SELECT *
    INTO v_pool
    FROM pools
    WHERE pool_id = v_backend.pool_id;

    INSERT INTO health_checks (
        backend_id,
        result,
        response_time_ms,
        http_status_code,
        error_message
    )
    VALUES (
        p_backend_id,
        p_result,
        p_response_time_ms,
        p_http_status_code,
        p_error_message
    );

    v_new_status := v_backend.status;
    v_failure_count := v_backend.consecutive_failures;
    v_success_count := v_backend.consecutive_successes;

    IF v_backend.status <> 'disabled' THEN

        IF p_result = 'success' THEN
            v_failure_count := 0;
            v_success_count := v_success_count + 1;

            IF v_backend.status <> 'healthy' THEN
                IF v_success_count >= v_pool.recovery_threshold THEN
                    v_new_status := 'healthy';
                    v_success_count := 0;
                ELSE
                    v_new_status := 'recovering';
                END IF;
            END IF;

        ELSE
            v_success_count := 0;
            v_failure_count := v_failure_count + 1;

            IF v_failure_count >= v_pool.failure_threshold THEN
                v_new_status := 'unhealthy';
            END IF;
        END IF;

        UPDATE backends
        SET
            status = v_new_status,
            consecutive_failures = v_failure_count,
            consecutive_successes = v_success_count,
            last_health_check = NOW()
        WHERE backend_id = p_backend_id;
    END IF;

    RETURN v_new_status;
END;
$$;

-- ============================================================
-- 12. BACKEND SELECTION
-- ============================================================

CREATE OR REPLACE FUNCTION acquire_backend(
    p_pool_id BIGINT,
    p_request_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_pool pools%ROWTYPE;
    v_backend_id BIGINT;
    v_existing_backend_id BIGINT;
BEGIN
    SELECT *
    INTO v_pool
    FROM pools
    WHERE pool_id = p_pool_id
      AND enabled = TRUE
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pool is missing or disabled';
    END IF;

    -- Prevent assigning a second backend to the same request.
    PERFORM 1
    FROM requests
    WHERE request_id = p_request_id
      AND pool_id = p_pool_id
      AND status = 'pending'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request is missing or not pending';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM connection_leases
        WHERE request_id = p_request_id
    ) THEN
        RAISE EXCEPTION 'Request already has a connection lease';
    END IF;

    IF v_pool.algorithm = 'round_robin' THEN

        -- FOR UPDATE SKIP LOCKED avoids selecting a row
        -- already being acquired by another transaction.
        SELECT b.backend_id
        INTO v_backend_id
        FROM backends b
        LEFT JOIN pool_cursors c
            ON c.pool_id = b.pool_id
        WHERE b.pool_id = p_pool_id
          AND b.status = 'healthy'
          AND b.enabled = TRUE
          AND b.active_connections < b.max_connections
        ORDER BY
            CASE
                WHEN c.last_backend_id IS NULL THEN 0
                WHEN b.backend_id > c.last_backend_id THEN 0
                ELSE 1
            END,
            b.backend_id
        LIMIT 1
        FOR UPDATE OF b SKIP LOCKED;

    ELSIF v_pool.algorithm = 'weighted_round_robin' THEN

        -- Weighted assignment uses the ratio of weight to
        -- the number of active connections.
        SELECT b.backend_id
        INTO v_backend_id
        FROM backends b
        WHERE b.pool_id = p_pool_id
          AND b.status = 'healthy'
          AND b.enabled = TRUE
          AND b.active_connections < b.max_connections
        ORDER BY
            (b.active_connections::NUMERIC + 1)
                / b.weight ASC,
            b.backend_id
        LIMIT 1
        FOR UPDATE OF b SKIP LOCKED;

    ELSE

        SELECT b.backend_id
        INTO v_backend_id
        FROM backends b
        WHERE b.pool_id = p_pool_id
          AND b.status = 'healthy'
          AND b.enabled = TRUE
          AND b.active_connections < b.max_connections
        ORDER BY
            b.active_connections ASC,
            b.backend_id
        LIMIT 1
        FOR UPDATE OF b SKIP LOCKED;

    END IF;

    IF v_backend_id IS NULL THEN
        RAISE EXCEPTION 'No eligible backend available';
    END IF;

    UPDATE backends
    SET
        active_connections = active_connections + 1,
        total_requests = total_requests + 1
    WHERE backend_id = v_backend_id;

    INSERT INTO connection_leases (
        request_id,
        backend_id
    )
    VALUES (
        p_request_id,
        v_backend_id
    );

    UPDATE requests
    SET
        selected_backend_id = v_backend_id,
        status = 'assigned',
        attempt_count = attempt_count + 1
    WHERE request_id = p_request_id;

    INSERT INTO pool_cursors (
        pool_id,
        last_backend_id,
        last_updated
    )
    VALUES (
        p_pool_id,
        v_backend_id,
        NOW()
    )
    ON CONFLICT (pool_id)
    DO UPDATE SET
        last_backend_id = EXCLUDED.last_backend_id,
        last_updated = NOW();

    RETURN v_backend_id;
END;
$$;

-- ============================================================
-- 13. REQUEST COMPLETION AND CONNECTION RELEASE
-- ============================================================

CREATE OR REPLACE FUNCTION complete_request(
    p_request_id BIGINT,
    p_success BOOLEAN,
    p_response_time_ms NUMERIC DEFAULT NULL,
    p_error_message TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_lease connection_leases%ROWTYPE;
    v_new_status request_status;
BEGIN
    SELECT *
    INTO v_lease
    FROM connection_leases
    WHERE request_id = p_request_id
      AND released_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active lease for request %', p_request_id;
    END IF;

    IF p_success THEN
        v_new_status := 'completed';
    ELSE
        v_new_status := 'failed';
    END IF;

    UPDATE backends
    SET
        active_connections = active_connections - 1,
        total_failures = total_failures +
            CASE WHEN p_success THEN 0 ELSE 1 END
    WHERE backend_id = v_lease.backend_id
      AND active_connections > 0;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Backend connection accounting is inconsistent';
    END IF;

    UPDATE connection_leases
    SET released_at = NOW()
    WHERE lease_id = v_lease.lease_id;

    UPDATE requests
    SET
        status = v_new_status,
        response_time_ms = p_response_time_ms,
        error_message = p_error_message,
        completed_at = NOW()
    WHERE request_id = p_request_id
      AND status = 'assigned';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request is not in assigned state';
    END IF;
END;
$$;

-- ============================================================
-- 14. FAILOVER RECORDING
-- ============================================================

CREATE OR REPLACE FUNCTION record_failover(
    p_request_id BIGINT,
    p_failed_backend_id BIGINT,
    p_replacement_backend_id BIGINT,
    p_reason TEXT,
    p_successful BOOLEAN
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_failover_id BIGINT;
    v_request requests%ROWTYPE;
BEGIN
    SELECT *
    INTO v_request
    FROM requests
    WHERE request_id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request does not exist';
    END IF;

    IF NOT v_request.retry_safe THEN
        RAISE EXCEPTION
            'Automatic retry is prohibited for this HTTP method';
    END IF;

    IF p_reason IS NULL OR LENGTH(TRIM(p_reason)) = 0 THEN
        RAISE EXCEPTION 'Failover reason is required';
    END IF;

    INSERT INTO failover_events (
        request_id,
        failed_backend_id,
        replacement_backend_id,
        reason,
        successful
    )
    VALUES (
        p_request_id,
        p_failed_backend_id,
        p_replacement_backend_id,
        p_reason,
        p_successful
    )
    RETURNING failover_id INTO v_failover_id;

    RETURN v_failover_id;
END;
$$;

-- ============================================================
-- 15. OPERATIONAL VIEWS
-- ============================================================

CREATE OR REPLACE VIEW backend_operational_status AS
SELECT
    p.pool_name,
    p.algorithm,
    b.backend_id,
    b.backend_name,
    b.host,
    b.port,
    b.status,
    b.weight,
    b.active_connections,
    b.max_connections,
    b.total_requests,
    b.total_failures,
    b.last_health_check,
    ROUND(
        100.0 * b.active_connections /
        NULLIF(b.max_connections, 0),
        2
    ) AS connection_utilization_percent
FROM pools p
JOIN backends b
    ON b.pool_id = p.pool_id;

CREATE OR REPLACE VIEW pool_request_metrics AS
SELECT
    p.pool_id,
    p.pool_name,
    COUNT(r.request_id) AS total_requests,
    COUNT(*) FILTER (
        WHERE r.status = 'completed'
    ) AS successful_requests,
    COUNT(*) FILTER (
        WHERE r.status = 'failed'
    ) AS failed_requests,
    COUNT(*) FILTER (
        WHERE r.status = 'pending'
    ) AS pending_requests,
    ROUND(
        AVG(r.response_time_ms),
        3
    ) AS average_response_time_ms
FROM pools p
LEFT JOIN requests r
    ON r.pool_id = p.pool_id
GROUP BY p.pool_id, p.pool_name;

CREATE OR REPLACE VIEW backend_failure_summary AS
SELECT
    b.backend_id,
    b.backend_name,
    COUNT(h.health_check_id) AS total_health_checks,
    COUNT(*) FILTER (
        WHERE h.result IN ('failure', 'timeout')
    ) AS unsuccessful_checks,
    ROUND(
        AVG(h.response_time_ms),
        3
    ) AS average_probe_time_ms
FROM backends b
LEFT JOIN health_checks h
    ON h.backend_id = b.backend_id
GROUP BY b.backend_id, b.backend_name;

-- ============================================================
-- 16. SAMPLE DATA
-- ============================================================

INSERT INTO pools (
    pool_name,
    algorithm,
    failure_threshold,
    recovery_threshold,
    max_failover_attempts
)
VALUES
    ('orders-pool', 'weighted_round_robin', 2, 2, 2),
    ('products-pool', 'least_connections', 2, 2, 2),
    ('reporting-pool', 'round_robin', 3, 2, 1);

INSERT INTO backends (
    pool_id,
    backend_name,
    host,
    port,
    weight,
    max_connections
)
SELECT
    p.pool_id,
    data.backend_name,
    data.host::INET,
    data.port,
    data.weight,
    data.max_connections
FROM pools p
JOIN (
    VALUES
        ('orders-pool', 'orders-1', '10.0.0.11', 8080, 5, 100),
        ('orders-pool', 'orders-2', '10.0.0.12', 8080, 3, 100),
        ('orders-pool', 'orders-3', '10.0.0.13', 8080, 2, 100),
        ('products-pool', 'products-1', '10.0.1.11', 8080, 2, 80),
        ('products-pool', 'products-2', '10.0.1.12', 8080, 1, 80),
        ('reporting-pool', 'reporting-1', '10.0.2.11', 8080, 1, 50),
        ('reporting-pool', 'reporting-2', '10.0.2.12', 8080, 1, 50)
) AS data(
    pool_name,
    backend_name,
    host,
    port,
    weight,
    max_connections
)
ON p.pool_name = data.pool_name;

-- One backend starts unhealthy to represent a failure case.
UPDATE backends
SET
    status = 'unhealthy',
    consecutive_failures = 2
WHERE backend_name = 'orders-3';

INSERT INTO health_checks (
    backend_id,
    result,
    response_time_ms,
    error_message
)
SELECT
    backend_id,
    'failure',
    NULL,
    'Connection timeout'
FROM backends
WHERE backend_name = 'orders-3';

-- ============================================================
-- 17. SAMPLE REQUESTS
-- ============================================================

INSERT INTO requests (
    external_request_id,
    pool_id,
    method,
    request_path,
    client_key
)
SELECT
    data.external_id,
    p.pool_id,
    data.method::http_method,
    data.request_path,
    data.client_key
FROM pools p
JOIN (
    VALUES
        ('REQ-001', 'orders-pool', 'GET', '/api/orders', 'client-A'),
        ('REQ-002', 'orders-pool', 'GET', '/api/orders', 'client-B'),
        ('REQ-003', 'orders-pool', 'POST', '/api/orders', 'client-C'),
        ('REQ-004', 'products-pool', 'GET', '/api/products', 'client-D'),
        ('REQ-005', 'reporting-pool', 'HEAD', '/api/reports', 'client-E')
) AS data(
    external_id,
    pool_name,
    method,
    request_path,
    client_key
)
ON p.pool_name = data.pool_name;

-- ============================================================
-- 18. TRANSACTIONAL REQUEST PROCESSING EXAMPLE
-- ============================================================

DO $$
DECLARE
    v_request_id BIGINT;
    v_backend_id BIGINT;
BEGIN
    SELECT request_id
    INTO v_request_id
    FROM requests
    WHERE external_request_id = 'REQ-001';

    BEGIN
        v_backend_id := acquire_backend(
            (
                SELECT pool_id
                FROM requests
                WHERE request_id = v_request_id
            ),
            v_request_id
        );

        RAISE NOTICE
            'Request assigned to backend %',
            v_backend_id;

        PERFORM complete_request(
            v_request_id,
            TRUE,
            12.500,
            NULL
        );

    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Request processing failed: %', SQLERRM;
    END;
END;
$$;

-- ============================================================
-- 19. HEALTH CHECK AND RECOVERY EXAMPLES
-- ============================================================

DO $$
DECLARE
    v_backend_id BIGINT;
BEGIN
    SELECT backend_id
    INTO v_backend_id
    FROM backends
    WHERE backend_name = 'orders-3';

    -- First success moves unhealthy backend into recovery.
    PERFORM record_health_check(
        v_backend_id,
        'success',
        18.500,
        200,
        NULL
    );

    -- Second consecutive success restores eligibility.
    PERFORM record_health_check(
        v_backend_id,
        'success',
        17.200,
        200,
        NULL
    );
END;
$$;

-- ============================================================
-- 20. FAILOVER EXAMPLE
-- ============================================================

DO $$
DECLARE
    v_request_id BIGINT;
    v_failed_backend BIGINT;
    v_replacement_backend BIGINT;
BEGIN
    SELECT request_id
    INTO v_request_id
    FROM requests
    WHERE external_request_id = 'REQ-002';

    SELECT backend_id
    INTO v_failed_backend
    FROM backends
    WHERE backend_name = 'orders-1';

    SELECT backend_id
    INTO v_replacement_backend
    FROM backends
    WHERE backend_name = 'orders-2';

    PERFORM record_failover(
        v_request_id,
        v_failed_backend,
        v_replacement_backend,
        'Primary backend connection timeout',
        TRUE
    );
END;
$$;

-- ============================================================
-- 21. RETRIEVAL AND REPORTING
-- ============================================================

-- Backend health and connection utilization.
SELECT *
FROM backend_operational_status
ORDER BY pool_name, backend_name;

-- Request distribution and response metrics.
SELECT *
FROM pool_request_metrics
ORDER BY pool_id;

-- Health-check failure summary.
SELECT *
FROM backend_failure_summary
ORDER BY unsuccessful_checks DESC;

-- Detailed health history.
SELECT
    b.backend_name,
    h.result,
    h.response_time_ms,
    h.error_message,
    h.checked_at
FROM health_checks h
JOIN backends b
    ON b.backend_id = h.backend_id
ORDER BY h.checked_at DESC;

-- Failover history.
SELECT
    f.failover_id,
    r.external_request_id,
    failed.backend_name AS failed_backend,
    replacement.backend_name AS replacement_backend,
    f.reason,
    f.successful,
    f.created_at
FROM failover_events f
JOIN requests r
    ON r.request_id = f.request_id
LEFT JOIN backends failed
    ON failed.backend_id = f.failed_backend_id
LEFT JOIN backends replacement
    ON replacement.backend_id = f.replacement_backend_id
ORDER BY f.created_at DESC;

-- ============================================================
-- 22. CTE-BASED BACKEND CAPACITY EVALUATION
-- ============================================================

WITH capacity AS (
    SELECT
        pool_id,
        backend_id,
        backend_name,
        status,
        active_connections,
        max_connections,
        weight,
        max_connections - active_connections
            AS remaining_connections
    FROM backends
    WHERE enabled = TRUE
),
pool_summary AS (
    SELECT
        pool_id,
        COUNT(*) FILTER (
            WHERE status = 'healthy'
        ) AS healthy_backends,
        SUM(remaining_connections) FILTER (
            WHERE status = 'healthy'
        ) AS available_connection_capacity,
        SUM(weight) FILTER (
            WHERE status = 'healthy'
        ) AS healthy_weight
    FROM capacity
    GROUP BY pool_id
)
SELECT
    p.pool_name,
    COALESCE(s.healthy_backends, 0) AS healthy_backends,
    COALESCE(s.available_connection_capacity, 0)
        AS available_capacity,
    COALESCE(s.healthy_weight, 0) AS healthy_weight,
    CASE
        WHEN COALESCE(s.healthy_backends, 0) = 0
            THEN 'UNAVAILABLE'
        WHEN s.healthy_backends = 1
            THEN 'DEGRADED'
        ELSE 'AVAILABLE'
    END AS pool_health
FROM pools p
LEFT JOIN pool_summary s
    ON s.pool_id = p.pool_id
ORDER BY p.pool_name;

-- ============================================================
-- 23. VALIDATION: NON-IDEMPOTENT RETRY RESTRICTION
-- ============================================================

SELECT
    external_request_id,
    method,
    retry_safe,
    CASE
        WHEN retry_safe THEN 'AUTOMATIC RETRY PERMITTED'
        ELSE 'AUTOMATIC RETRY RESTRICTED'
    END AS retry_policy
FROM requests
ORDER BY request_id;

COMMIT;

-- ============================================================
-- 24. OPERATIONAL EXAMPLES
-- ============================================================

-- Insert a new backend:
--
-- INSERT INTO load_balancing.backends
--     (pool_id, backend_name, host, port, weight)
-- VALUES
--     (1, 'orders-4', '10.0.0.14', 8080, 2);
--
-- Record a failed health probe:
--
-- SELECT load_balancing.record_health_check(
--     1, 'timeout', NULL, NULL, 'Probe timeout'
-- );
--
-- Acquire a backend inside a transaction:
--
-- BEGIN;
-- SELECT load_balancing.acquire_backend(1, 2);
-- COMMIT;
--
-- Release its lease after processing:
--
-- BEGIN;
-- SELECT load_balancing.complete_request(
--     2, TRUE, 14.25, NULL
-- );
-- COMMIT;
--
-- Inspect active leases:
--
-- SELECT *
-- FROM load_balancing.connection_leases
-- WHERE released_at IS NULL;
