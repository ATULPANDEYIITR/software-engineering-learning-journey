/*
 * API GATEWAY DATABASE
 *
 * PostgreSQL 15+
 *
 * Domain:
 *   API routing
 *   Client authentication
 *   Role-based authorization
 *   Rate limiting
 *   Upstream services
 *   Request auditing
 *   Operational metrics
 *
 * The database maintains gateway configuration and
 * persistent request accounting.
 *
 * Production deployments should keep API secrets outside
 * the database in a dedicated secret-management system.
 */

BEGIN;

DROP SCHEMA IF EXISTS api_gateway CASCADE;

CREATE SCHEMA api_gateway;

SET search_path TO api_gateway, public;

-- =========================================================
-- 1. DOMAIN TYPES
-- =========================================================

CREATE TYPE client_status AS ENUM (
    'ACTIVE',
    'DISABLED',
    'REVOKED'
);

CREATE TYPE upstream_status AS ENUM (
    'HEALTHY',
    'DEGRADED',
    'UNAVAILABLE'
);

CREATE TYPE request_status AS ENUM (
    'SUCCESS',
    'UNAUTHENTICATED',
    'FORBIDDEN',
    'RATE_LIMITED',
    'NOT_FOUND',
    'METHOD_NOT_ALLOWED',
    'UPSTREAM_ERROR',
    'BAD_REQUEST'
);

CREATE TYPE rate_limit_algorithm AS ENUM (
    'FIXED_WINDOW',
    'SLIDING_WINDOW',
    'TOKEN_BUCKET'
);

-- =========================================================
-- 2. API CLIENTS
-- =========================================================

CREATE TABLE api_clients (
    client_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    client_code VARCHAR(128) NOT NULL UNIQUE,

    client_name VARCHAR(200) NOT NULL,

    api_key_digest VARCHAR(64) NOT NULL UNIQUE,

    status client_status NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ,

    CHECK (LENGTH(client_name) BETWEEN 2 AND 200),

    CHECK (
        api_key_digest ~ '^[a-fA-F0-9]{64}$'
    ),

    CHECK (
        expires_at IS NULL OR expires_at > created_at
    )
);

CREATE INDEX idx_clients_status
ON api_clients(status);

-- =========================================================
-- 3. ROLES AND CLIENT AUTHORIZATION
-- =========================================================

CREATE TABLE gateway_roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    role_name VARCHAR(100) NOT NULL UNIQUE,

    description TEXT
);

CREATE TABLE client_roles (
    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id)
        ON DELETE CASCADE,

    role_id BIGINT NOT NULL
        REFERENCES gateway_roles(role_id)
        ON DELETE CASCADE,

    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (client_id, role_id)
);

CREATE INDEX idx_client_roles_role
ON client_roles(role_id, client_id);

-- =========================================================
-- 4. UPSTREAM SERVICES
-- =========================================================

CREATE TABLE upstream_services (
    upstream_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    service_name VARCHAR(128) NOT NULL UNIQUE,

    base_url TEXT NOT NULL,

    status upstream_status NOT NULL DEFAULT 'HEALTHY',

    connect_timeout_ms INTEGER NOT NULL DEFAULT 1000,

    request_timeout_ms INTEGER NOT NULL DEFAULT 5000,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (
        connect_timeout_ms BETWEEN 100 AND 30000
    ),

    CHECK (
        request_timeout_ms BETWEEN 100 AND 120000
    ),

    CHECK (
        base_url ~ '^https?://'
    )
);

CREATE INDEX idx_upstream_status
ON upstream_services(status);

-- =========================================================
-- 5. ROUTE DEFINITIONS
-- =========================================================

CREATE TABLE gateway_routes (
    route_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    route_name VARCHAR(128) NOT NULL UNIQUE,

    path_pattern VARCHAR(500) NOT NULL,

    http_method VARCHAR(10) NOT NULL,

    upstream_id BIGINT NOT NULL
        REFERENCES upstream_services(upstream_id),

    authentication_required BOOLEAN NOT NULL DEFAULT TRUE,

    required_role_id BIGINT
        REFERENCES gateway_roles(role_id),

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    priority INTEGER NOT NULL DEFAULT 100,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (
        http_method IN (
            'GET', 'POST', 'PUT',
            'PATCH', 'DELETE', 'HEAD', 'OPTIONS'
        )
    ),

    CHECK (
        path_pattern LIKE '/%'
        AND path_pattern NOT LIKE '%..%'
    ),

    UNIQUE (path_pattern, http_method),

    CHECK (
        authentication_required OR required_role_id IS NULL
    )
);

CREATE INDEX idx_routes_enabled_priority
ON gateway_routes(enabled, priority);

CREATE INDEX idx_routes_upstream
ON gateway_routes(upstream_id);

-- =========================================================
-- 6. RATE LIMIT POLICIES
-- =========================================================

CREATE TABLE rate_limit_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    policy_name VARCHAR(128) NOT NULL UNIQUE,

    algorithm rate_limit_algorithm NOT NULL,

    request_limit INTEGER NOT NULL,

    window_seconds INTEGER NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (request_limit > 0),

    CHECK (
        window_seconds BETWEEN 1 AND 86400
    )
);

CREATE TABLE client_rate_policies (
    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id)
        ON DELETE CASCADE,

    policy_id BIGINT NOT NULL
        REFERENCES rate_limit_policies(policy_id),

    PRIMARY KEY (client_id, policy_id)
);

-- =========================================================
-- 7. PERSISTENT RATE LIMIT COUNTERS
-- =========================================================

CREATE TABLE rate_limit_counters (
    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id)
        ON DELETE CASCADE,

    policy_id BIGINT NOT NULL
        REFERENCES rate_limit_policies(policy_id),

    window_start TIMESTAMPTZ NOT NULL,

    request_count BIGINT NOT NULL DEFAULT 0,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (
        client_id,
        policy_id,
        window_start
    ),

    CHECK (request_count >= 0)
);

CREATE INDEX idx_rate_counters_updated
ON rate_limit_counters(updated_at);

-- =========================================================
-- 8. GATEWAY REQUEST AUDIT
-- =========================================================

CREATE TABLE gateway_request_logs (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    trace_id UUID NOT NULL UNIQUE,

    client_id BIGINT
        REFERENCES api_clients(client_id)
        ON DELETE SET NULL,

    route_id BIGINT
        REFERENCES gateway_routes(route_id)
        ON DELETE SET NULL,

    http_method VARCHAR(10) NOT NULL,

    request_path TEXT NOT NULL,

    response_status INTEGER NOT NULL,

    request_state request_status NOT NULL,

    latency_ms INTEGER NOT NULL DEFAULT 0,

    error_code VARCHAR(100),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (response_status BETWEEN 100 AND 599),

    CHECK (latency_ms >= 0),

    CHECK (
        http_method IN (
            'GET', 'POST', 'PUT',
            'PATCH', 'DELETE', 'HEAD', 'OPTIONS'
        )
    )
);

CREATE INDEX idx_request_logs_created
ON gateway_request_logs(created_at DESC);

CREATE INDEX idx_request_logs_client_created
ON gateway_request_logs(client_id, created_at DESC);

CREATE INDEX idx_request_logs_status
ON gateway_request_logs(response_status, created_at DESC);

CREATE INDEX idx_request_logs_route
ON gateway_request_logs(route_id, created_at DESC);

-- =========================================================
-- 9. SEED DATA
-- =========================================================

INSERT INTO gateway_roles(role_name, description)
VALUES
    ('user', 'Standard API access'),
    ('admin', 'Administrative API access'),
    ('service', 'Internal service-to-service access');

INSERT INTO api_clients(
    client_code,
    client_name,
    api_key_digest,
    status
)
VALUES
(
    'CLIENT-001',
    'Customer Application',
    encode(
        sha256(convert_to('user-secret-key-2026', 'UTF8')),
        'hex'
    ),
    'ACTIVE'
),
(
    'CLIENT-002',
    'Administrative Application',
    encode(
        sha256(convert_to('admin-secret-key-2026', 'UTF8')),
        'hex'
    ),
    'ACTIVE'
),
(
    'CLIENT-003',
    'Disabled Application',
    encode(
        sha256(convert_to('disabled-secret-key-2026', 'UTF8')),
        'hex'
    ),
    'DISABLED'
);

INSERT INTO client_roles(client_id, role_id)
SELECT c.client_id, r.role_id
FROM api_clients c
JOIN gateway_roles r
    ON r.role_name = 'user'
WHERE c.client_code IN ('CLIENT-001', 'CLIENT-002');

INSERT INTO client_roles(client_id, role_id)
SELECT c.client_id, r.role_id
FROM api_clients c
JOIN gateway_roles r
    ON r.role_name = 'admin'
WHERE c.client_code = 'CLIENT-002';

INSERT INTO upstream_services(
    service_name,
    base_url,
    status,
    connect_timeout_ms,
    request_timeout_ms
)
VALUES
(
    'user-service',
    'https://users.internal.example',
    'HEALTHY',
    1000,
    3000
),
(
    'admin-service',
    'https://admin.internal.example',
    'HEALTHY',
    1000,
    5000
),
(
    'payment-service',
    'https://payments.internal.example',
    'DEGRADED',
    2000,
    10000
);

INSERT INTO gateway_routes(
    route_name,
    path_pattern,
    http_method,
    upstream_id,
    authentication_required,
    required_role_id
)
VALUES
(
    'get-user',
    '/api/v1/users/{userId}',
    'GET',
    (SELECT upstream_id FROM upstream_services
     WHERE service_name = 'user-service'),
    TRUE,
    (SELECT role_id FROM gateway_roles
     WHERE role_name = 'user')
),
(
    'admin-dashboard',
    '/api/v1/admin',
    'GET',
    (SELECT upstream_id FROM upstream_services
     WHERE service_name = 'admin-service'),
    TRUE,
    (SELECT role_id FROM gateway_roles
     WHERE role_name = 'admin')
),
(
    'payment-create',
    '/api/v1/payments',
    'POST',
    (SELECT upstream_id FROM upstream_services
     WHERE service_name = 'payment-service'),
    TRUE,
    (SELECT role_id FROM gateway_roles
     WHERE role_name = 'user')
);

INSERT INTO rate_limit_policies(
    policy_name,
    algorithm,
    request_limit,
    window_seconds
)
VALUES
    ('standard-api', 'FIXED_WINDOW', 100, 60),
    ('administrative-api', 'FIXED_WINDOW', 30, 60),
    ('payment-api', 'TOKEN_BUCKET', 10, 60);

INSERT INTO client_rate_policies(client_id, policy_id)
SELECT c.client_id, p.policy_id
FROM api_clients c
JOIN rate_limit_policies p
    ON p.policy_name = 'standard-api'
WHERE c.client_code = 'CLIENT-001';

INSERT INTO client_rate_policies(client_id, policy_id)
SELECT c.client_id, p.policy_id
FROM api_clients c
JOIN rate_limit_policies p
    ON p.policy_name = 'administrative-api'
WHERE c.client_code = 'CLIENT-002';

-- =========================================================
-- 10. AUTHENTICATION FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION authenticate_client(
    p_client_code VARCHAR,
    p_api_key TEXT
)
RETURNS TABLE (
    authenticated_client_id BIGINT,
    authenticated BOOLEAN
)
LANGUAGE SQL
STABLE
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
    SELECT
        c.client_id,
        (
            c.status = 'ACTIVE'
            AND (
                c.expires_at IS NULL
                OR c.expires_at > NOW()
            )
            AND c.api_key_digest =
                encode(
                    sha256(
                        convert_to(p_api_key, 'UTF8')
                    ),
                    'hex'
                )
        ) AS authenticated
    FROM api_clients c
    WHERE c.client_code = p_client_code;
$$;

-- =========================================================
-- 11. AUTHORIZATION FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION client_has_role(
    p_client_id BIGINT,
    p_role_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM client_roles cr
        JOIN api_clients c
            ON c.client_id = cr.client_id
        WHERE cr.client_id = p_client_id
          AND cr.role_id = p_role_id
          AND c.status = 'ACTIVE'
    );
$$;

-- =========================================================
-- 12. ROUTE RESOLUTION FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION resolve_route(
    p_path VARCHAR,
    p_method VARCHAR
)
RETURNS TABLE (
    resolved_route_id BIGINT,
    resolved_upstream_id BIGINT,
    resolved_authentication_required BOOLEAN,
    resolved_role_id BIGINT
)
LANGUAGE SQL
STABLE
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
    SELECT
        r.route_id,
        r.upstream_id,
        r.authentication_required,
        r.required_role_id
    FROM gateway_routes r
    WHERE r.enabled = TRUE
      AND r.path_pattern = p_path
      AND r.http_method = upper(p_method)
    ORDER BY r.priority
    LIMIT 1;
$$;

-- =========================================================
-- 13. ATOMIC FIXED-WINDOW RATE LIMITING
-- =========================================================

CREATE OR REPLACE FUNCTION consume_rate_limit(
    p_client_id BIGINT,
    p_policy_id BIGINT,
    p_now TIMESTAMPTZ DEFAULT NOW()
)
RETURNS TABLE (
    allowed BOOLEAN,
    remaining BIGINT,
    retry_after_seconds BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
DECLARE
    v_limit INTEGER;
    v_window INTEGER;
    v_window_start TIMESTAMPTZ;
    v_count BIGINT;
    v_elapsed NUMERIC;
BEGIN
    SELECT
        request_limit,
        window_seconds
    INTO
        v_limit,
        v_window
    FROM rate_limit_policies
    WHERE policy_id = p_policy_id
      AND enabled = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Rate policy unavailable';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM client_rate_policies
        WHERE client_id = p_client_id
          AND policy_id = p_policy_id
    ) THEN
        RAISE EXCEPTION 'Client rate policy not assigned';
    END IF;

    v_window_start :=
        to_timestamp(
            floor(extract(epoch FROM p_now) / v_window)
            * v_window
        );

    /*
     * ON CONFLICT serializes concurrent updates to the same
     * client, policy and time window.
     *
     * The counter increment is atomic within PostgreSQL.
     */

    INSERT INTO rate_limit_counters(
        client_id,
        policy_id,
        window_start,
        request_count,
        updated_at
    )
    VALUES (
        p_client_id,
        p_policy_id,
        v_window_start,
        1,
        p_now
    )
    ON CONFLICT (
        client_id,
        policy_id,
        window_start
    )
    DO UPDATE SET
        request_count =
            rate_limit_counters.request_count + 1,
        updated_at = EXCLUDED.updated_at
    RETURNING request_count
    INTO v_count;

    v_elapsed :=
        extract(epoch FROM p_now - v_window_start);

    IF v_count > v_limit THEN
        RETURN QUERY
        SELECT
            FALSE,
            0::BIGINT,
            GREATEST(
                1,
                CEIL(v_window - v_elapsed)::BIGINT
            );

        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        TRUE,
        (v_limit - v_count)::BIGINT,
        0::BIGINT;
END;
$$;

-- =========================================================
-- 14. GATEWAY REQUEST PROCESSING
-- =========================================================

CREATE OR REPLACE FUNCTION process_gateway_request(
    p_trace_id UUID,
    p_client_code VARCHAR,
    p_api_key TEXT,
    p_method VARCHAR,
    p_path TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
DECLARE
    v_client_id BIGINT;
    v_authenticated BOOLEAN;
    v_route_id BIGINT;
    v_upstream_id BIGINT;
    v_auth_required BOOLEAN;
    v_required_role BIGINT;
    v_policy_id BIGINT;
    v_allowed BOOLEAN;
    v_remaining BIGINT;
    v_retry BIGINT;
    v_status INTEGER;
    v_state request_status;
    v_started TIMESTAMPTZ := clock_timestamp();
    v_latency INTEGER;
    v_result JSONB;
BEGIN

    -- Validate HTTP request metadata.

    IF (
        p_trace_id IS NULL
        OR p_method NOT IN (
            'GET', 'POST', 'PUT',
            'PATCH', 'DELETE', 'HEAD', 'OPTIONS'
        )
        OR p_path IS NULL
        OR p_path NOT LIKE '/%'
        OR LENGTH(p_path) > 2048
    ) THEN
        v_status := 400;
        v_state := 'BAD_REQUEST';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'invalid_request'
        );

        INSERT INTO gateway_request_logs(
            trace_id,
            http_method,
            request_path,
            response_status,
            request_state,
            latency_ms
        )
        VALUES (
            p_trace_id,
            COALESCE(p_method, 'GET'),
            COALESCE(p_path, '/'),
            v_status,
            v_state,
            0
        );

        RETURN v_result;
    END IF;

    -- Authenticate the requesting application.

    SELECT
        client_id,
        authenticated
    INTO
        v_client_id,
        v_authenticated
    FROM authenticate_client(
        p_client_code,
        p_api_key
    );

    IF NOT FOUND OR NOT v_authenticated THEN
        v_status := 401;
        v_state := 'UNAUTHENTICATED';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'authentication_failed'
        );

        INSERT INTO gateway_request_logs(
            trace_id,
            http_method,
            request_path,
            response_status,
            request_state
        )
        VALUES (
            p_trace_id,
            p_method,
            p_path,
            v_status,
            v_state
        );

        RETURN v_result;
    END IF;

    -- Resolve the configured route.

    SELECT
        resolved_route_id,
        resolved_upstream_id,
        resolved_authentication_required,
        resolved_role_id
    INTO
        v_route_id,
        v_upstream_id,
        v_auth_required,
        v_required_role
    FROM resolve_route(
        p_path,
        p_method
    );

    IF NOT FOUND THEN
        v_status := 404;
        v_state := 'NOT_FOUND';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'route_not_found'
        );

        INSERT INTO gateway_request_logs(
            trace_id,
            client_id,
            http_method,
            request_path,
            response_status,
            request_state
        )
        VALUES (
            p_trace_id,
            v_client_id,
            p_method,
            p_path,
            v_status,
            v_state
        );

        RETURN v_result;
    END IF;

    -- Enforce the role attached to the route.

    IF v_required_role IS NOT NULL THEN
        IF NOT client_has_role(
            v_client_id,
            v_required_role
        ) THEN

            v_status := 403;
            v_state := 'FORBIDDEN';

            v_result := jsonb_build_object(
                'status', v_status,
                'error', 'authorization_failed'
            );

            INSERT INTO gateway_request_logs(
                trace_id,
                client_id,
                route_id,
                http_method,
                request_path,
                response_status,
                request_state
            )
            VALUES (
                p_trace_id,
                v_client_id,
                v_route_id,
                p_method,
                p_path,
                v_status,
                v_state
            );

            RETURN v_result;
        END IF;
    END IF;

    -- Select the client's active rate policy.

    SELECT crp.policy_id
    INTO v_policy_id
    FROM client_rate_policies crp
    JOIN rate_limit_policies p
        ON p.policy_id = crp.policy_id
    WHERE crp.client_id = v_client_id
      AND p.enabled = TRUE
    ORDER BY p.request_limit
    LIMIT 1;

    IF NOT FOUND THEN
        v_status := 403;
        v_state := 'FORBIDDEN';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'rate_policy_missing'
        );

        INSERT INTO gateway_request_logs(
            trace_id,
            client_id,
            route_id,
            http_method,
            request_path,
            response_status,
            request_state
        )
        VALUES (
            p_trace_id,
            v_client_id,
            v_route_id,
            p_method,
            p_path,
            v_status,
            v_state
        );

        RETURN v_result;
    END IF;

    -- Atomically consume the request quota.

    SELECT
        c.allowed,
        c.remaining,
        c.retry_after_seconds
    INTO
        v_allowed,
        v_remaining,
        v_retry
    FROM consume_rate_limit(
        v_client_id,
        v_policy_id
    ) c;

    IF NOT v_allowed THEN
        v_status := 429;
        v_state := 'RATE_LIMITED';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'rate_limit_exceeded',
            'retry_after_seconds', v_retry
        );

        INSERT INTO gateway_request_logs(
            trace_id,
            client_id,
            route_id,
            http_method,
            request_path,
            response_status,
            request_state
        )
        VALUES (
            p_trace_id,
            v_client_id,
            v_route_id,
            p_method,
            p_path,
            v_status,
            v_state
        );

        RETURN v_result;
    END IF;

    -- Verify upstream availability.

    IF NOT EXISTS (
        SELECT 1
        FROM upstream_services
        WHERE upstream_id = v_upstream_id
          AND status = 'HEALTHY'
    ) THEN

        v_status := 502;
        v_state := 'UPSTREAM_ERROR';

        v_result := jsonb_build_object(
            'status', v_status,
            'error', 'upstream_unavailable'
        );

    ELSE

        v_status := 200;
        v_state := 'SUCCESS';

        v_result := jsonb_build_object(
            'status', v_status,
            'route_id', v_route_id,
            'upstream_id', v_upstream_id,
            'remaining_quota', v_remaining
        );

    END IF;

    v_latency := GREATEST(
        0,
        (
            extract(
                epoch FROM clock_timestamp() - v_started
            ) * 1000
        )::INTEGER
    );

    INSERT INTO gateway_request_logs(
        trace_id,
        client_id,
        route_id,
        http_method,
        request_path,
        response_status,
        request_state,
        latency_ms
    )
    VALUES (
        p_trace_id,
        v_client_id,
        v_route_id,
        p_method,
        p_path,
        v_status,
        v_state,
        v_latency
    );

    RETURN v_result;
END;
$$;

-- =========================================================
-- 15. REPORTING VIEW
-- =========================================================

CREATE OR REPLACE VIEW gateway_daily_metrics AS
SELECT
    DATE_TRUNC(
        'day',
        created_at
    ) AS request_date,

    COUNT(*) AS total_requests,

    COUNT(*) FILTER (
        WHERE request_state = 'SUCCESS'
    ) AS successful_requests,

    COUNT(*) FILTER (
        WHERE request_state = 'UNAUTHENTICATED'
    ) AS authentication_failures,

    COUNT(*) FILTER (
        WHERE request_state = 'FORBIDDEN'
    ) AS authorization_failures,

    COUNT(*) FILTER (
        WHERE request_state = 'RATE_LIMITED'
    ) AS rate_limit_rejections,

    COUNT(*) FILTER (
        WHERE request_state = 'UPSTREAM_ERROR'
    ) AS upstream_failures,

    ROUND(
        AVG(latency_ms),
        2
    ) AS average_latency_ms

FROM gateway_request_logs
GROUP BY DATE_TRUNC('day', created_at);

-- =========================================================
-- 16. OPERATIONAL PROCEDURE
-- =========================================================

CREATE OR REPLACE PROCEDURE disable_upstream(
    p_service_name VARCHAR
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = api_gateway, pg_temp
AS $$
BEGIN
    UPDATE upstream_services
    SET
        status = 'UNAVAILABLE',
        updated_at = NOW()
    WHERE service_name = p_service_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Unknown upstream service: %',
            p_service_name;
    END IF;
END;
$$;

-- =========================================================
-- 17. REQUEST AUDIT TRIGGER
-- =========================================================

CREATE OR REPLACE FUNCTION validate_request_log()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = api_gateway, pg_temp
AS $$
BEGIN
    IF NEW.response_status >= 400
       AND NEW.request_state = 'SUCCESS' THEN
        RAISE EXCEPTION
            'Successful state cannot have an error status';
    END IF;

    IF NEW.response_status < 400
       AND NEW.request_state <> 'SUCCESS' THEN
        RAISE EXCEPTION
            'Non-success state cannot have a success status';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_request_log
BEFORE INSERT OR UPDATE
ON gateway_request_logs
FOR EACH ROW
EXECUTE FUNCTION validate_request_log();

-- =========================================================
-- 18. SAMPLE WORKFLOW EXECUTION
-- =========================================================

-- Successful request.
SELECT process_gateway_request(
    '10000000-0000-4000-8000-000000000001',
    'CLIENT-001',
    'user-secret-key-2026',
    'GET',
    '/api/v1/users/{userId}'
);

-- Role-based authorization failure.
SELECT process_gateway_request(
    '10000000-0000-4000-8000-000000000002',
    'CLIENT-001',
    'user-secret-key-2026',
    'GET',
    '/api/v1/admin'
);

-- Authentication failure.
SELECT process_gateway_request(
    '10000000-0000-4000-8000-000000000003',
    'CLIENT-001',
    'incorrect-api-key',
    'GET',
    '/api/v1/users/{userId}'
);

-- Disabled client.
SELECT process_gateway_request(
    '10000000-0000-4000-8000-000000000004',
    'CLIENT-003',
    'disabled-secret-key-2026',
    'GET',
    '/api/v1/users/{userId}'
);

-- Upstream unavailable.
SELECT process_gateway_request(
    '10000000-0000-4000-8000-000000000005',
    'CLIENT-002',
    'admin-secret-key-2026',
    'POST',
    '/api/v1/payments'
);

-- =========================================================
-- 19. RETRIEVAL QUERIES
-- =========================================================

-- Active API clients.
SELECT
    client_code,
    client_name,
    status,
    created_at
FROM api_clients
WHERE status = 'ACTIVE'
ORDER BY client_name;

-- Route and upstream mapping.
SELECT
    r.route_name,
    r.path_pattern,
    r.http_method,
    u.service_name,
    u.status AS upstream_status
FROM gateway_routes r
JOIN upstream_services u
    ON u.upstream_id = r.upstream_id
ORDER BY r.priority;

-- Client roles.
SELECT
    c.client_code,
    r.role_name
FROM client_roles cr
JOIN api_clients c
    ON c.client_id = cr.client_id
JOIN gateway_roles r
    ON r.role_id = cr.role_id
ORDER BY c.client_code, r.role_name;

-- =========================================================
-- 20. VALIDATION QUERIES
-- =========================================================

-- Clients without roles.
SELECT
    c.client_code
FROM api_clients c
LEFT JOIN client_roles cr
    ON cr.client_id = c.client_id
WHERE cr.client_id IS NULL;

-- Routes pointing to unavailable services.
SELECT
    r.route_name,
    u.service_name,
    u.status
FROM gateway_routes r
JOIN upstream_services u
    ON u.upstream_id = r.upstream_id
WHERE r.enabled = TRUE
  AND u.status <> 'HEALTHY';

-- Authentication validation.
SELECT *
FROM authenticate_client(
    'CLIENT-001',
    'user-secret-key-2026'
);

-- Authorization validation.
SELECT client_has_role(
    (
        SELECT client_id
        FROM api_clients
        WHERE client_code = 'CLIENT-002'
    ),
    (
        SELECT role_id
        FROM gateway_roles
        WHERE role_name = 'admin'
    )
);

-- =========================================================
-- 21. AGGREGATION AND REPORTING
-- =========================================================

SELECT *
FROM gateway_daily_metrics
ORDER BY request_date DESC;

-- Status distribution.
SELECT
    request_state,
    COUNT(*) AS request_count
FROM gateway_request_logs
GROUP BY request_state
ORDER BY request_count DESC;

-- Client request distribution.
SELECT
    c.client_code,
    COUNT(l.request_id) AS total_requests,
    AVG(l.latency_ms)::NUMERIC(12,2) AS average_latency_ms
FROM api_clients c
LEFT JOIN gateway_request_logs l
    ON l.client_id = c.client_id
GROUP BY c.client_code
ORDER BY total_requests DESC;

-- HTTP error rate.
SELECT
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (
        WHERE response_status >= 400
    ) AS error_requests,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE response_status >= 400
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS error_percentage
FROM gateway_request_logs;

-- =========================================================
-- 22. CTE-BASED OPERATIONAL ANALYSIS
-- =========================================================

WITH client_activity AS (
    SELECT
        client_id,
        COUNT(*) AS request_count,
        COUNT(*) FILTER (
            WHERE response_status = 429
        ) AS limited_requests
    FROM gateway_request_logs
    WHERE created_at >= NOW() - INTERVAL '24 hours'
    GROUP BY client_id
),
ranked_clients AS (
    SELECT
        client_id,
        request_count,
        limited_requests,
        DENSE_RANK() OVER (
            ORDER BY request_count DESC
        ) AS activity_rank
    FROM client_activity
)
SELECT
    c.client_code,
    rc.request_count,
    rc.limited_requests,
    rc.activity_rank
FROM ranked_clients rc
JOIN api_clients c
    ON c.client_id = rc.client_id
ORDER BY rc.activity_rank;

-- =========================================================
-- 23. MERGE-ELIGIBILITY-STYLE ROUTE VALIDATION
-- =========================================================

SELECT
    r.route_name,
    CASE
        WHEN r.enabled = FALSE
            THEN 'DISABLED'
        WHEN u.status = 'UNAVAILABLE'
            THEN 'UPSTREAM_UNAVAILABLE'
        WHEN r.authentication_required = TRUE
             AND r.required_role_id IS NULL
            THEN 'AUTHENTICATION_ONLY'
        WHEN r.required_role_id IS NOT NULL
            THEN 'ROLE_PROTECTED'
        ELSE 'PUBLIC_ROUTE'
    END AS route_security_state
FROM gateway_routes r
JOIN upstream_services u
    ON u.upstream_id = r.upstream_id
ORDER BY r.route_name;

-- =========================================================
-- 24. EXPLICIT TRANSACTION EXAMPLE
-- =========================================================

SAVEPOINT before_operational_change;

UPDATE upstream_services
SET
    status = 'HEALTHY',
    updated_at = NOW()
WHERE service_name = 'payment-service';

-- Validate the updated service.
SELECT
    service_name,
    status
FROM upstream_services
WHERE service_name = 'payment-service';

-- Preserve the successful change.
RELEASE SAVEPOINT before_operational_change;

-- =========================================================
-- 25. RATE LIMIT CLEANUP
-- =========================================================

-- Remove counters for expired windows.
DELETE FROM rate_limit_counters counter
USING rate_limit_policies policy
WHERE counter.policy_id = policy.policy_id
  AND counter.window_start <
      NOW() - make_interval(secs => policy.window_seconds * 2);

COMMIT;

-- =========================================================
-- 26. SECURITY AND PERFORMANCE NOTES
-- =========================================================

/*
1. API keys are stored as SHA-256 digests in this educational
   implementation. Production credentials should be randomly
   generated, high entropy, rotated, and protected against
   unauthorized database access.

2. The request-processing function receives the API key as
   an argument. Application logs and database statement
   logging must not expose credential values.

3. The rate-limit counter uses an atomic UPSERT. Concurrent
   requests for the same client and window are serialized
   through the conflicting row.

4. The fixed-window algorithm permits boundary bursts.
   Sliding-window or token-bucket enforcement may be more
   appropriate for production traffic.

5. The SQL implementation models route matching through
   exact path-pattern lookup. Parameterized path matching
   should be implemented by the application gateway or
   an explicitly tested database routing function.

6. Upstream health checks and actual HTTP forwarding are
   application responsibilities. PostgreSQL records service
   configuration and eligibility.

7. Request logs should use partitioning and retention
   policies at high traffic volumes.

8. The SQL role used by gateway applications should receive
   only the minimum required table and function permissions.

9. SECURITY INVOKER preserves the caller's database
   privileges. A production deployment should explicitly
   grant execution permissions and restrict direct table
   modifications.

10. Token-bucket and sliding-window counters need their
    own atomic implementations rather than being interpreted
    as fixed-window counters.
*/
