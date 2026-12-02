-- ============================================================
-- DYNAMIC SERVICE DISCOVERY AND REGISTRY MANAGEMENT
-- PostgreSQL 14+
--
-- Includes:
-- 1. Service definitions and versions
-- 2. Dynamic instance registration
-- 3. Instance heartbeat leases
-- 4. Health state management
-- 5. Metadata-based discovery
-- 6. Weighted and round-robin selection
-- 7. Graceful draining
-- 8. Automatic expiration
-- 9. Audit events
-- 10. Eligibility evaluation and reporting
-- ============================================================

BEGIN;

DROP SCHEMA IF EXISTS service_discovery CASCADE;

CREATE SCHEMA service_discovery;

SET search_path TO service_discovery, public;

-- ============================================================
-- 1. ENUM TYPES
-- ============================================================

CREATE TYPE instance_status AS ENUM (
    'STARTING',
    'HEALTHY',
    'UNHEALTHY',
    'DRAINING',
    'EXPIRED'
);

CREATE TYPE discovery_strategy AS ENUM (
    'ROUND_ROBIN',
    'WEIGHTED_RANDOM'
);

CREATE TYPE registry_event_type AS ENUM (
    'REGISTERED',
    'HEARTBEAT',
    'HEALTH_CHANGED',
    'DRAINING',
    'DEREGISTERED',
    'EXPIRED'
);

-- ============================================================
-- 2. SERVICES
-- ============================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    service_name VARCHAR(150) NOT NULL UNIQUE,

    description TEXT,

    owner_team VARCHAR(100) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_name
        CHECK (LENGTH(TRIM(service_name)) > 0),

    CONSTRAINT valid_owner_team
        CHECK (LENGTH(TRIM(owner_team)) > 0)
);

-- ============================================================
-- 3. SERVICE VERSIONS
-- ============================================================

CREATE TABLE service_versions (
    version_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    version_number VARCHAR(50) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(service_id, version_number)
);

-- ============================================================
-- 4. SERVICE INSTANCES
-- ============================================================

CREATE TABLE service_instances (
    instance_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    version_id BIGINT NOT NULL
        REFERENCES service_versions(version_id),

    host VARCHAR(255) NOT NULL,

    port INTEGER NOT NULL,

    status instance_status NOT NULL DEFAULT 'STARTING',

    weight INTEGER NOT NULL DEFAULT 1,

    ttl_seconds INTEGER NOT NULL DEFAULT 30,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    last_heartbeat TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_port
        CHECK (port BETWEEN 1 AND 65535),

    CONSTRAINT valid_weight
        CHECK (weight BETWEEN 1 AND 1000),

    CONSTRAINT valid_ttl
        CHECK (ttl_seconds BETWEEN 1 AND 86400),

    CONSTRAINT valid_host
        CHECK (LENGTH(TRIM(host)) > 0),

    UNIQUE(service_id, host, port)
);

CREATE INDEX idx_instances_service_status
    ON service_instances(service_id, status);

CREATE INDEX idx_instances_version_status
    ON service_instances(version_id, status);

CREATE INDEX idx_instances_heartbeat
    ON service_instances(last_heartbeat);

-- ============================================================
-- 5. INSTANCE METADATA
-- ============================================================

CREATE TABLE instance_metadata (
    instance_id UUID NOT NULL
        REFERENCES service_instances(instance_id)
        ON DELETE CASCADE,

    metadata_key VARCHAR(100) NOT NULL,

    metadata_value VARCHAR(500) NOT NULL,

    PRIMARY KEY(instance_id, metadata_key)
);

CREATE INDEX idx_metadata_lookup
    ON instance_metadata(metadata_key, metadata_value);

-- ============================================================
-- 6. REGISTRY AUDIT EVENTS
-- ============================================================

CREATE TABLE registry_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    instance_id UUID,

    service_id BIGINT,

    event_type registry_event_type NOT NULL,

    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_events_service_time
    ON registry_events(service_id, created_at DESC);

CREATE INDEX idx_events_instance_time
    ON registry_events(instance_id, created_at DESC);

-- ============================================================
-- 7. DISCOVERY SELECTION COUNTERS
-- ============================================================

CREATE TABLE discovery_counters (
    service_id BIGINT PRIMARY KEY
        REFERENCES services(service_id),

    counter BIGINT NOT NULL DEFAULT 0,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (counter >= 0)
);

-- ============================================================
-- 8. AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION log_instance_event()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_event registry_event_type;
    v_instance UUID;
    v_service BIGINT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_event := 'REGISTERED';
        v_instance := NEW.instance_id;
        v_service := NEW.service_id;

    ELSIF TG_OP = 'DELETE' THEN
        v_event := 'DEREGISTERED';
        v_instance := OLD.instance_id;
        v_service := OLD.service_id;

    ELSE
        v_instance := NEW.instance_id;
        v_service := NEW.service_id;

        IF OLD.status IS DISTINCT FROM NEW.status THEN
            IF NEW.status = 'DRAINING' THEN
                v_event := 'DRAINING';

            ELSIF NEW.status = 'EXPIRED' THEN
                v_event := 'EXPIRED';

            ELSE
                v_event := 'HEALTH_CHANGED';
            END IF;

        ELSIF OLD.last_heartbeat IS DISTINCT FROM NEW.last_heartbeat THEN
            v_event := 'HEARTBEAT';

        ELSE
            RETURN NEW;
        END IF;
    END IF;

    INSERT INTO registry_events (
        instance_id,
        service_id,
        event_type
    )
    VALUES (
        v_instance,
        v_service,
        v_event
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER instance_audit_trigger
AFTER INSERT OR UPDATE OR DELETE
ON service_instances
FOR EACH ROW
EXECUTE FUNCTION log_instance_event();

-- ============================================================
-- 9. INSTANCE REGISTRATION
-- ============================================================

CREATE OR REPLACE FUNCTION register_instance(
    p_service_name VARCHAR,
    p_version VARCHAR,
    p_host VARCHAR,
    p_port INTEGER,
    p_ttl INTEGER DEFAULT 30,
    p_weight INTEGER DEFAULT 1,
    p_metadata JSONB DEFAULT '{}'::JSONB
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_service_id BIGINT;
    v_version_id BIGINT;
    v_instance_id UUID;
    v_metadata RECORD;
BEGIN
    IF p_host IS NULL OR LENGTH(TRIM(p_host)) = 0 THEN
        RAISE EXCEPTION 'Host is required';
    END IF;

    IF p_port NOT BETWEEN 1 AND 65535 THEN
        RAISE EXCEPTION 'Invalid port';
    END IF;

    IF p_ttl NOT BETWEEN 1 AND 86400 THEN
        RAISE EXCEPTION 'Invalid TTL';
    END IF;

    IF p_weight NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Invalid weight';
    END IF;

    IF p_metadata IS NULL
       OR jsonb_typeof(p_metadata) <> 'object' THEN
        RAISE EXCEPTION 'Metadata must be a JSON object';
    END IF;

    IF jsonb_object_length(p_metadata) > 50 THEN
        RAISE EXCEPTION 'Metadata limit exceeded';
    END IF;

    SELECT service_id
    INTO v_service_id
    FROM services
    WHERE service_name = p_service_name
      AND active = TRUE
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active service not found: %',
            p_service_name;
    END IF;

    SELECT version_id
    INTO v_version_id
    FROM service_versions
    WHERE service_id = v_service_id
      AND version_number = p_version
      AND active = TRUE
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active service version not found: %',
            p_version;
    END IF;

    INSERT INTO service_instances (
        service_id,
        version_id,
        host,
        port,
        status,
        weight,
        ttl_seconds
    )
    VALUES (
        v_service_id,
        v_version_id,
        p_host,
        p_port,
        'HEALTHY',
        p_weight,
        p_ttl
    )
    RETURNING instance_id INTO v_instance_id;

    FOR v_metadata IN
        SELECT key, value
        FROM jsonb_each_text(p_metadata)
    LOOP
        INSERT INTO instance_metadata (
            instance_id,
            metadata_key,
            metadata_value
        )
        VALUES (
            v_instance_id,
            v_metadata.key,
            v_metadata.value
        );
    END LOOP;

    INSERT INTO discovery_counters(service_id)
    VALUES(v_service_id)
    ON CONFLICT(service_id) DO NOTHING;

    RETURN v_instance_id;

EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION
            'Instance endpoint is already registered';
END;
$$;

-- ============================================================
-- 10. HEARTBEAT PROCESSING
-- ============================================================

CREATE OR REPLACE FUNCTION heartbeat_instance(
    p_instance_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated INTEGER;
BEGIN
    UPDATE service_instances
    SET
        last_heartbeat = NOW(),
        updated_at = NOW(),
        status = 'HEALTHY'
    WHERE instance_id = p_instance_id
      AND status IN ('HEALTHY', 'UNHEALTHY');

    GET DIAGNOSTICS v_updated = ROW_COUNT;

    RETURN v_updated = 1;
END;
$$;

-- ============================================================
-- 11. HEALTH STATE MANAGEMENT
-- ============================================================

CREATE OR REPLACE FUNCTION update_instance_health(
    p_instance_id UUID,
    p_healthy BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated INTEGER;
BEGIN
    UPDATE service_instances
    SET
        status = CASE
            WHEN p_healthy THEN 'HEALTHY'::instance_status
            ELSE 'UNHEALTHY'::instance_status
        END,
        updated_at = NOW()
    WHERE instance_id = p_instance_id
      AND status IN ('HEALTHY', 'UNHEALTHY');

    GET DIAGNOSTICS v_updated = ROW_COUNT;

    RETURN v_updated = 1;
END;
$$;

-- ============================================================
-- 12. GRACEFUL DRAINING
-- ============================================================

CREATE OR REPLACE FUNCTION drain_instance(
    p_instance_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated INTEGER;
BEGIN
    UPDATE service_instances
    SET
        status = 'DRAINING',
        updated_at = NOW()
    WHERE instance_id = p_instance_id
      AND status IN ('HEALTHY', 'UNHEALTHY');

    GET DIAGNOSTICS v_updated = ROW_COUNT;

    RETURN v_updated = 1;
END;
$$;

-- ============================================================
-- 13. DEREGISTRATION
-- ============================================================

CREATE OR REPLACE FUNCTION deregister_instance(
    p_instance_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER;
BEGIN
    DELETE FROM service_instances
    WHERE instance_id = p_instance_id;

    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    RETURN v_deleted = 1;
END;
$$;

-- ============================================================
-- 14. EXPIRED INSTANCE CLEANUP
-- ============================================================

CREATE OR REPLACE FUNCTION cleanup_expired_instances()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    -- FOR UPDATE SKIP LOCKED allows multiple cleanup workers.
    WITH expired AS (
        SELECT instance_id
        FROM service_instances
        WHERE last_heartbeat
            < NOW() - make_interval(secs => ttl_seconds)
        ORDER BY last_heartbeat
        FOR UPDATE SKIP LOCKED
    ),
    deleted AS (
        DELETE FROM service_instances s
        USING expired e
        WHERE s.instance_id = e.instance_id
        RETURNING s.instance_id
    )
    SELECT COUNT(*)::INTEGER
    INTO v_count
    FROM deleted;

    RETURN v_count;
END;
$$;

-- ============================================================
-- 15. SERVICE DISCOVERY
-- ============================================================

CREATE OR REPLACE FUNCTION discover_instances(
    p_service_name VARCHAR,
    p_version VARCHAR DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::JSONB
)
RETURNS TABLE (
    instance_id UUID,
    service_name VARCHAR,
    version_number VARCHAR,
    host VARCHAR,
    port INTEGER,
    weight INTEGER,
    metadata JSONB
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_metadata IS NULL
       OR jsonb_typeof(p_metadata) <> 'object' THEN
        RAISE EXCEPTION 'Metadata filter must be an object';
    END IF;

    RETURN QUERY
    SELECT
        i.instance_id,
        s.service_name,
        v.version_number,
        i.host,
        i.port,
        i.weight,
        COALESCE(
            (
                SELECT jsonb_object_agg(
                    m.metadata_key,
                    m.metadata_value
                )
                FROM instance_metadata m
                WHERE m.instance_id = i.instance_id
            ),
            '{}'::JSONB
        )
    FROM service_instances i
    JOIN services s
        ON s.service_id = i.service_id
    JOIN service_versions v
        ON v.version_id = i.version_id
    WHERE s.service_name = p_service_name
      AND s.active = TRUE
      AND v.active = TRUE
      AND i.status = 'HEALTHY'
      AND (
          p_version IS NULL
          OR v.version_number = p_version
      )
      AND NOT EXISTS (
          SELECT 1
          FROM jsonb_each_text(p_metadata) filter_entry
          WHERE NOT EXISTS (
              SELECT 1
              FROM instance_metadata m
              WHERE m.instance_id = i.instance_id
                AND m.metadata_key = filter_entry.key
                AND m.metadata_value = filter_entry.value
          )
      )
    ORDER BY i.instance_id;
END;
$$;

-- ============================================================
-- 16. ROUND-ROBIN RESOLUTION
-- ============================================================

CREATE OR REPLACE FUNCTION resolve_round_robin(
    p_service_name VARCHAR,
    p_version VARCHAR DEFAULT NULL
)
RETURNS TABLE (
    instance_id UUID,
    host VARCHAR,
    port INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_service_id BIGINT;
    v_counter BIGINT;
    v_count BIGINT;
    v_offset BIGINT;
BEGIN
    SELECT service_id
    INTO v_service_id
    FROM services
    WHERE service_name = p_service_name
      AND active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found';
    END IF;

    INSERT INTO discovery_counters (
        service_id,
        counter
    )
    VALUES (
        v_service_id,
        0
    )
    ON CONFLICT(service_id) DO NOTHING;

    -- Serialize counter updates for this service.
    UPDATE discovery_counters
    SET
        counter = counter + 1,
        updated_at = NOW()
    WHERE service_id = v_service_id
    RETURNING counter INTO v_counter;

    SELECT COUNT(*)
    INTO v_count
    FROM service_instances i
    JOIN service_versions v
        ON v.version_id = i.version_id
    WHERE i.service_id = v_service_id
      AND i.status = 'HEALTHY'
      AND v.active = TRUE
      AND (
          p_version IS NULL
          OR v.version_number = p_version
      );

    IF v_count = 0 THEN
        RAISE EXCEPTION 'No healthy instance available';
    END IF;

    v_offset := (v_counter - 1) % v_count;

    RETURN QUERY
    SELECT
        selected.instance_id,
        selected.host,
        selected.port
    FROM (
        SELECT
            i.instance_id,
            i.host,
            i.port,
            ROW_NUMBER() OVER (
                ORDER BY i.instance_id
            ) - 1 AS position
        FROM service_instances i
        JOIN service_versions v
            ON v.version_id = i.version_id
        WHERE i.service_id = v_service_id
          AND i.status = 'HEALTHY'
          AND v.active = TRUE
          AND (
              p_version IS NULL
              OR v.version_number = p_version
          )
    ) selected
    WHERE selected.position = v_offset;
END;
$$;

-- ============================================================
-- 17. WEIGHTED RESOLUTION
-- ============================================================

CREATE OR REPLACE FUNCTION resolve_weighted(
    p_service_name VARCHAR
)
RETURNS TABLE (
    instance_id UUID,
    host VARCHAR,
    port INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_total_weight BIGINT;
    v_selected BIGINT;
BEGIN
    SELECT SUM(i.weight)
    INTO v_total_weight
    FROM service_instances i
    JOIN services s
        ON s.service_id = i.service_id
    WHERE s.service_name = p_service_name
      AND s.active = TRUE
      AND i.status = 'HEALTHY';

    IF COALESCE(v_total_weight, 0) = 0 THEN
        RAISE EXCEPTION 'No healthy weighted instance';
    END IF;

    v_selected := FLOOR(
        RANDOM() * v_total_weight
    )::BIGINT;

    RETURN QUERY
    WITH candidates AS (
        SELECT
            i.instance_id,
            i.host,
            i.port,
            SUM(i.weight) OVER (
                ORDER BY i.instance_id
            ) AS cumulative_weight
        FROM service_instances i
        JOIN services s
            ON s.service_id = i.service_id
        WHERE s.service_name = p_service_name
          AND s.active = TRUE
          AND i.status = 'HEALTHY'
    )
    SELECT
        c.instance_id,
        c.host,
        c.port
    FROM candidates c
    WHERE c.cumulative_weight > v_selected
    ORDER BY c.cumulative_weight
    LIMIT 1;
END;
$$;

-- ============================================================
-- 18. REGISTRY VIEWS
-- ============================================================

CREATE OR REPLACE VIEW service_registry_view AS
SELECT
    s.service_name,
    s.owner_team,
    v.version_number,
    i.instance_id,
    i.host,
    i.port,
    i.status,
    i.weight,
    i.ttl_seconds,
    i.last_heartbeat,
    i.registered_at,
    EXTRACT(
        EPOCH FROM (
            NOW() - i.last_heartbeat
        )
    ) AS heartbeat_age_seconds,
    (
        i.status = 'HEALTHY'
        AND i.last_heartbeat >
            NOW() - make_interval(secs => i.ttl_seconds)
    ) AS currently_eligible
FROM service_instances i
JOIN services s
    ON s.service_id = i.service_id
JOIN service_versions v
    ON v.version_id = i.version_id;

CREATE OR REPLACE VIEW service_health_report AS
SELECT
    s.service_name,
    COUNT(i.instance_id) AS total_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'HEALTHY'
          AND i.last_heartbeat >
              NOW() - make_interval(secs => i.ttl_seconds)
    ) AS healthy_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'UNHEALTHY'
    ) AS unhealthy_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'DRAINING'
    ) AS draining_instances
FROM services s
LEFT JOIN service_instances i
    ON i.service_id = s.service_id
GROUP BY s.service_id, s.service_name;

-- ============================================================
-- 19. SAMPLE SERVICES
-- ============================================================

INSERT INTO services (
    service_name,
    description,
    owner_team
)
VALUES
(
    'payment-service',
    'Processes customer payment requests',
    'Payments Team'
),
(
    'inventory-service',
    'Manages inventory operations',
    'Supply Chain Team'
),
(
    'notification-service',
    'Sends transactional notifications',
    'Platform Team'
);

INSERT INTO service_versions (
    service_id,
    version_number
)
SELECT service_id, version_number
FROM services
CROSS JOIN (
    VALUES ('v1'), ('v2')
) AS versions(version_number);

-- ============================================================
-- 20. REGISTER SAMPLE INSTANCES
-- ============================================================

SELECT register_instance(
    'payment-service',
    'v1',
    '10.0.0.10',
    8080,
    60,
    3,
    '{"region":"asia","environment":"production"}'
) AS payment_instance_1
\gset

SELECT register_instance(
    'payment-service',
    'v1',
    '10.0.0.11',
    8080,
    60,
    1,
    '{"region":"asia","environment":"production"}'
) AS payment_instance_2
\gset

SELECT register_instance(
    'payment-service',
    'v2',
    '10.0.0.12',
    8080,
    60,
    2,
    '{"region":"europe","environment":"production"}'
);

SELECT register_instance(
    'inventory-service',
    'v1',
    '10.0.1.20',
    9090,
    60,
    2,
    '{"region":"europe","environment":"production"}'
);

SELECT register_instance(
    'notification-service',
    'v1',
    '10.0.2.30',
    7070,
    60,
    1,
    '{"region":"asia","environment":"staging"}'
);

-- ============================================================
-- 21. VALID HEALTH TRANSITIONS
-- ============================================================

SELECT update_instance_health(
    :'payment_instance_2',
    FALSE
);

SELECT update_instance_health(
    :'payment_instance_2',
    TRUE
);

SELECT heartbeat_instance(
    :'payment_instance_1'
);

-- ============================================================
-- 22. DISCOVERY QUERIES
-- ============================================================

-- All healthy payment instances.
SELECT *
FROM discover_instances('payment-service');

-- Only version v1.
SELECT *
FROM discover_instances(
    'payment-service',
    'v1'
);

-- Filter by region and environment.
SELECT *
FROM discover_instances(
    'payment-service',
    NULL,
    '{"region":"asia","environment":"production"}'
);

-- Round-robin selection.
SELECT *
FROM resolve_round_robin(
    'payment-service',
    'v1'
);

-- Weighted selection.
SELECT *
FROM resolve_weighted('payment-service');

-- ============================================================
-- 23. INSTANCE DRAINING
-- ============================================================

SELECT drain_instance(
    :'payment_instance_2'
);

-- Draining instances are excluded from discovery.
SELECT *
FROM discover_instances('payment-service');

-- Deregister a drained instance.
SELECT deregister_instance(
    :'payment_instance_2'
);

-- ============================================================
-- 24. FAILURE AND VALIDATION CASES
-- ============================================================

-- This query returns no instances because the version
-- does not exist.
SELECT *
FROM discover_instances(
    'payment-service',
    'v99'
);

-- A missing heartbeat target returns FALSE.
SELECT heartbeat_instance(
    '00000000-0000-0000-0000-000000000001'::UUID
);

-- An invalid port is rejected by registration validation.
-- The exception is caught so the demonstration continues.
DO $$
BEGIN
    BEGIN
        PERFORM register_instance(
            'payment-service',
            'v1',
            '10.0.0.99',
            70000,
            60,
            1,
            '{}'::JSONB
        );
    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Invalid registration rejected: %',
                SQLERRM;
    END;
END;
$$;

-- ============================================================
-- 25. AGGREGATION AND REPORTING
-- ============================================================

SELECT *
FROM service_health_report
ORDER BY service_name;

SELECT
    service_name,
    version_number,
    COUNT(*) AS registered_instances,
    SUM(weight) AS total_capacity_weight,
    AVG(heartbeat_age_seconds) AS average_heartbeat_age
FROM service_registry_view
GROUP BY service_name, version_number
ORDER BY service_name, version_number;

-- Registry event history.
SELECT
    e.event_id,
    s.service_name,
    e.instance_id,
    e.event_type,
    e.created_at
FROM registry_events e
LEFT JOIN services s
    ON s.service_id = e.service_id
ORDER BY e.created_at DESC;

-- ============================================================
-- 26. EXPIRATION WORKFLOW
-- ============================================================

-- Simulate a missed heartbeat for one instance.
UPDATE service_instances
SET last_heartbeat = NOW() - INTERVAL '2 minutes',
    ttl_seconds = 10
WHERE instance_id = :'payment_instance_1';

-- Remove expired instances.
SELECT cleanup_expired_instances();

-- Verify current registry state.
SELECT *
FROM service_registry_view;

-- ============================================================
-- 27. TRANSACTIONAL WORKFLOW
-- ============================================================

-- Demonstrates atomic health and registry changes.
BEGIN;

UPDATE service_instances
SET
    status = 'HEALTHY',
    last_heartbeat = NOW(),
    updated_at = NOW()
WHERE status = 'UNHEALTHY'
  AND instance_id IN (
      SELECT instance_id
      FROM service_instances
      WHERE status = 'UNHEALTHY'
      FOR UPDATE
  );

COMMIT;

-- ============================================================
-- 28. FINAL REGISTRY REPORT
-- ============================================================

SELECT
    service_name,
    total_instances,
    healthy_instances,
    unhealthy_instances,
    draining_instances
FROM service_health_report
ORDER BY service_name;

COMMIT;
