/*
    HIGH AVAILABILITY MANAGEMENT SYSTEM

    Features:
    1. Multi-zone redundancy.
    2. Automatic failover.
    3. Priority-based active zone selection.
    4. Health monitoring.
    5. Failover event logging.
    6. Service availability tracking.

    Compatible with PostgreSQL 14+.
*/

CREATE SCHEMA IF NOT EXISTS high_availability;

SET search_path TO high_availability, public;


-- ==========================================
-- 1. ZONE REGISTRY
-- ==========================================

CREATE TABLE IF NOT EXISTS zones (
    zone_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    zone_name VARCHAR(100) NOT NULL UNIQUE,

    priority INTEGER NOT NULL UNIQUE,

    is_healthy BOOLEAN NOT NULL DEFAULT TRUE,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_zone_name
        CHECK (zone_name ~ '^[a-z0-9-]+$'),

    CONSTRAINT valid_priority
        CHECK (priority > 0)
);


-- ==========================================
-- 2. ACTIVE SERVICE CONFIGURATION
-- ==========================================

CREATE TABLE IF NOT EXISTS service_state (
    service_id INTEGER PRIMARY KEY DEFAULT 1,

    active_zone_id BIGINT REFERENCES zones(zone_id),

    is_available BOOLEAN NOT NULL DEFAULT FALSE,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT single_service
        CHECK (service_id = 1),

    CONSTRAINT availability_consistency
        CHECK (
            (is_available AND active_zone_id IS NOT NULL)
            OR
            (NOT is_available AND active_zone_id IS NULL)
        )
);


-- ==========================================
-- 3. FAILOVER EVENT LOG
-- ==========================================

CREATE TABLE IF NOT EXISTS failover_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    previous_zone_id BIGINT REFERENCES zones(zone_id),

    new_zone_id BIGINT REFERENCES zones(zone_id),

    event_type VARCHAR(30) NOT NULL,

    event_message TEXT NOT NULL,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_event_type
        CHECK (
            event_type IN (
                'FAILOVER',
                'RECOVERY',
                'UNAVAILABLE'
            )
        )
);


-- ==========================================
-- 4. INITIALIZE ZONES
-- ==========================================

INSERT INTO zones (zone_name, priority, is_healthy)
VALUES
    ('zone-a', 1, TRUE),
    ('zone-b', 2, TRUE),
    ('zone-c', 3, TRUE)
ON CONFLICT (zone_name)
DO NOTHING;


-- ==========================================
-- 5. INITIALIZE SERVICE
-- ==========================================

INSERT INTO service_state (
    service_id,
    active_zone_id,
    is_available
)
SELECT
    1,
    zone_id,
    TRUE
FROM zones
WHERE zone_name = 'zone-a'
ON CONFLICT (service_id)
DO NOTHING;


-- ==========================================
-- 6. HEALTH UPDATE AND FAILOVER FUNCTION
-- ==========================================

CREATE OR REPLACE FUNCTION update_zone_health(
    p_zone_name VARCHAR(100),
    p_status VARCHAR(10)
)
RETURNS TABLE (
    active_zone VARCHAR(100),
    service_available BOOLEAN,
    result_message TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_zone_id BIGINT;
    v_old_zone_id BIGINT;
    v_new_zone_id BIGINT;
    v_new_zone_name VARCHAR(100);
    v_status VARCHAR(10);
    v_old_available BOOLEAN;
    v_message TEXT;
    v_event_type VARCHAR(30);
BEGIN

    -- Validate input.
    IF p_zone_name IS NULL OR
       p_zone_name !~ '^[a-z0-9-]+$' THEN
        RAISE EXCEPTION 'Invalid zone name';
    END IF;

    IF p_status IS NULL THEN
        RAISE EXCEPTION 'Status cannot be NULL';
    END IF;

    v_status := UPPER(TRIM(p_status));

    IF v_status NOT IN ('UP', 'DOWN') THEN
        RAISE EXCEPTION 'Status must be UP or DOWN';
    END IF;

    -- Serialize controller operations.
    PERFORM pg_advisory_xact_lock(784512);

    -- Lock service state.
    SELECT
        active_zone_id,
        is_available
    INTO
        v_old_zone_id,
        v_old_available
    FROM service_state
    WHERE service_id = 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service state is not initialized';
    END IF;

    -- Locate and lock the requested zone.
    SELECT zone_id
    INTO v_zone_id
    FROM zones
    WHERE zone_name = p_zone_name
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown zone: %', p_zone_name;
    END IF;

    -- Update health status.
    UPDATE zones
    SET
        is_healthy = (v_status = 'UP'),
        updated_at = NOW()
    WHERE zone_id = v_zone_id;

    -- Keep the current active zone if it remains healthy.
    IF v_old_zone_id IS NOT NULL
       AND EXISTS (
           SELECT 1
           FROM zones
           WHERE zone_id = v_old_zone_id
             AND is_healthy = TRUE
       )
    THEN
        v_new_zone_id := v_old_zone_id;

    ELSE
        -- Select the highest-priority healthy zone.
        SELECT zone_id
        INTO v_new_zone_id
        FROM zones
        WHERE is_healthy = TRUE
        ORDER BY priority ASC
        LIMIT 1;
    END IF;

    -- Update service state.
    UPDATE service_state
    SET
        active_zone_id = v_new_zone_id,
        is_available = (v_new_zone_id IS NOT NULL),
        updated_at = NOW()
    WHERE service_id = 1;

    -- Record state transitions.
    IF v_old_zone_id IS DISTINCT FROM v_new_zone_id THEN

        IF v_new_zone_id IS NULL THEN
            v_event_type := 'UNAVAILABLE';
            v_message := 'No healthy zones available';

        ELSIF v_old_zone_id IS NULL THEN
            v_event_type := 'RECOVERY';
            v_message := 'Service restored to a healthy zone';

        ELSE
            v_event_type := 'FAILOVER';
            v_message := 'Active service switched to standby zone';
        END IF;

        INSERT INTO failover_events (
            previous_zone_id,
            new_zone_id,
            event_type,
            event_message
        )
        VALUES (
            v_old_zone_id,
            v_new_zone_id,
            v_event_type,
            v_message
        );

    END IF;

    -- Return current service state.
    SELECT zone_name
    INTO v_new_zone_name
    FROM zones
    WHERE zone_id = v_new_zone_id;

    RETURN QUERY
    SELECT
        v_new_zone_name,
        (v_new_zone_id IS NOT NULL),
        COALESCE(v_message, 'Health status updated; active zone unchanged');

END;
$$;


-- ==========================================
-- 7. SERVICE STATUS VIEW
-- ==========================================

CREATE OR REPLACE VIEW service_availability AS
SELECT
    s.service_id,
    z.zone_name AS active_zone,
    s.is_available,
    s.updated_at AS last_updated
FROM service_state s
LEFT JOIN zones z
    ON z.zone_id = s.active_zone_id;


-- ==========================================
-- 8. ZONE HEALTH VIEW
-- ==========================================

CREATE OR REPLACE VIEW zone_health_status AS
SELECT
    z.zone_name,
    z.priority,
    CASE
        WHEN z.is_healthy THEN 'HEALTHY'
        ELSE 'DOWN'
    END AS health_status,
    CASE
        WHEN z.zone_id = s.active_zone_id THEN 'ACTIVE'
        ELSE 'STANDBY'
    END AS service_role,
    z.updated_at
FROM zones z
CROSS JOIN service_state s
ORDER BY z.priority;


-- ==========================================
-- 9. FAILOVER HISTORY VIEW
-- ==========================================

CREATE OR REPLACE VIEW failover_history AS
SELECT
    e.event_id,
    old_zone.zone_name AS previous_zone,
    new_zone.zone_name AS new_zone,
    e.event_type,
    e.event_message,
    e.occurred_at
FROM failover_events e
LEFT JOIN zones old_zone
    ON old_zone.zone_id = e.previous_zone_id
LEFT JOIN zones new_zone
    ON new_zone.zone_id = e.new_zone_id;


-- ==========================================
-- 10. EXECUTION EXAMPLES
-- ==========================================

-- Initial status.
SELECT * FROM service_availability;

-- Simulate primary zone failure.
SELECT * FROM update_zone_health('zone-a', 'DOWN');

-- Expected active zone: zone-b.

-- Simulate secondary zone failure.
SELECT * FROM update_zone_health('zone-b', 'DOWN');

-- Expected active zone: zone-c.

-- Simulate all zones failing.
SELECT * FROM update_zone_health('zone-c', 'DOWN');

-- Expected service state: UNAVAILABLE.

-- Restore the primary zone.
SELECT * FROM update_zone_health('zone-a', 'UP');

-- Expected active zone: zone-a.

-- Inspect all zones.
SELECT * FROM zone_health_status;

-- Inspect failover history.
SELECT * FROM failover_history;
