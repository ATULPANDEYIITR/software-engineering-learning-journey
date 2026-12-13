/*
===============================================================================
DATABASE SCALING IMPLEMENTATION
PostgreSQL 14+

Features:
1. Monthly range partitioning.
2. Tenant-based hash sharding.
3. Primary database write routing.
4. Read replica registration.
5. Replica health and replication lag monitoring.
6. Read routing with primary fallback.
7. Indexing and operational statistics.

IMPORTANT:
This script implements partitioning, shard routing and a replica-routing
control plane. It does not create physical PostgreSQL replicas.

Physical read replicas require separately provisioned PostgreSQL instances,
streaming replication, networking, authentication and monitoring.

Execute using:
psql -v ON_ERROR_STOP=1 -d your_database -f database_scaling.sql
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS scaling;

-- ---------------------------------------------------------------------------
-- 1. CONFIGURATION
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scaling.database_config (
    config_id SMALLINT PRIMARY KEY DEFAULT 1,
    shard_count INTEGER NOT NULL DEFAULT 4,
    maximum_replica_lag_ms INTEGER NOT NULL DEFAULT 100,

    CONSTRAINT valid_config_id CHECK (config_id = 1),
    CONSTRAINT valid_shard_count CHECK (
        shard_count BETWEEN 1 AND 1024
    ),
    CONSTRAINT valid_replica_lag CHECK (
        maximum_replica_lag_ms >= 0
    )
);

INSERT INTO scaling.database_config (
    config_id,
    shard_count,
    maximum_replica_lag_ms
)
VALUES (1, 4, 100)
ON CONFLICT (config_id) DO NOTHING;


-- ---------------------------------------------------------------------------
-- 2. DETERMINISTIC TENANT HASHING
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION scaling.get_shard(
    p_tenant_id TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
STABLE
STRICT
AS $$
DECLARE
    v_hash TEXT;
    v_hash_value BIGINT;
    v_shard_count INTEGER;
BEGIN
    IF length(p_tenant_id) NOT BETWEEN 1 AND 128 THEN
        RAISE EXCEPTION 'Invalid tenant ID length';
    END IF;

    IF p_tenant_id !~ '^[A-Za-z0-9_-]+$' THEN
        RAISE EXCEPTION 'Invalid tenant ID characters';
    END IF;

    SELECT shard_count
    INTO STRICT v_shard_count
    FROM scaling.database_config
    WHERE config_id = 1;

    -- MD5 provides a deterministic routing key in this SQL implementation.
    -- This is not intended for cryptographic security.
    v_hash := substr(md5(p_tenant_id), 1, 15);

    v_hash_value := ('x' || v_hash)::BIT(60)::BIGINT;

    RETURN (v_hash_value % v_shard_count)::INTEGER;
END;
$$;


-- ---------------------------------------------------------------------------
-- 3. SHARD REGISTRY
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scaling.shards (
    shard_id INTEGER PRIMARY KEY,
    primary_name TEXT NOT NULL UNIQUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_shard_id CHECK (shard_id >= 0)
);

-- Initialize the configured shards.
INSERT INTO scaling.shards (
    shard_id,
    primary_name
)
SELECT
    generate_series(0, (
        SELECT shard_count - 1
        FROM scaling.database_config
        WHERE config_id = 1
    )),
    'primary_' || generate_series(0, (
        SELECT shard_count - 1
        FROM scaling.database_config
        WHERE config_id = 1
    ))
ON CONFLICT (shard_id) DO NOTHING;


-- ---------------------------------------------------------------------------
-- 4. READ REPLICA REGISTRY
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scaling.read_replicas (
    replica_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    replica_name TEXT NOT NULL UNIQUE,
    shard_id INTEGER NOT NULL REFERENCES scaling.shards(shard_id),
    is_healthy BOOLEAN NOT NULL DEFAULT TRUE,
    replication_lag_ms INTEGER NOT NULL DEFAULT 0,
    maximum_lag_ms INTEGER NOT NULL DEFAULT 100,
    reads_served BIGINT NOT NULL DEFAULT 0,
    last_health_check TIMESTAMPTZ,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_replica_lag CHECK (
        replication_lag_ms >= 0 AND maximum_lag_ms >= 0
    ),
    CONSTRAINT valid_replica_reads CHECK (
        reads_served >= 0
    )
);

CREATE INDEX IF NOT EXISTS idx_replicas_shard_health
ON scaling.read_replicas (
    shard_id,
    is_healthy,
    replication_lag_ms
);


-- ---------------------------------------------------------------------------
-- 5. MONTHLY PARTITIONED EVENT TABLE
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scaling.events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY,
    record_id TEXT NOT NULL,
    tenant_id TEXT NOT NULL,
    shard_id INTEGER NOT NULL REFERENCES scaling.shards(shard_id),
    event_time TIMESTAMPTZ NOT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    partition_month DATE GENERATED ALWAYS AS (
        date_trunc('month', event_time AT TIME ZONE 'UTC')::DATE
    ) STORED,

    PRIMARY KEY (event_id, partition_month),

    UNIQUE (record_id, partition_month),

    CONSTRAINT valid_event_record CHECK (
        length(record_id) BETWEEN 1 AND 128
        AND record_id ~ '^[A-Za-z0-9_-]+$'
    ),

    CONSTRAINT valid_event_tenant CHECK (
        length(tenant_id) BETWEEN 1 AND 128
        AND tenant_id ~ '^[A-Za-z0-9_-]+$'
    )
) PARTITION BY RANGE (partition_month);


-- ---------------------------------------------------------------------------
-- 6. PARTITION MANAGEMENT
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION scaling.create_month_partition(
    p_month DATE
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_start DATE;
    v_end DATE;
    v_partition_name TEXT;
    v_existing BOOLEAN;
BEGIN
    IF p_month IS NULL THEN
        RAISE EXCEPTION 'Partition month cannot be NULL';
    END IF;

    v_start := date_trunc('month', p_month)::DATE;
    v_end := (v_start + INTERVAL '1 month')::DATE;

    v_partition_name := format(
        'events_%s',
        to_char(v_start, 'YYYY_MM')
    );

    SELECT EXISTS (
        SELECT 1
        FROM pg_inherits i
        JOIN pg_class child ON child.oid = i.inhrelid
        JOIN pg_namespace ns ON ns.oid = child.relnamespace
        WHERE ns.nspname = 'scaling'
          AND child.relname = v_partition_name
    )
    INTO v_existing;

    IF NOT v_existing THEN
        EXECUTE format(
            'CREATE TABLE scaling.%I PARTITION OF scaling.events
             FOR VALUES FROM (%L) TO (%L)',
            v_partition_name,
            v_start,
            v_end
        );
    END IF;

    RETURN v_partition_name;
END;
$$;


-- ---------------------------------------------------------------------------
-- 7. PARTITION INDEXES
-- ---------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_events_tenant_time
ON scaling.events (tenant_id, event_time DESC);

CREATE INDEX IF NOT EXISTS idx_events_shard_time
ON scaling.events (shard_id, event_time DESC);

CREATE INDEX IF NOT EXISTS idx_events_payload
ON scaling.events USING GIN (payload);


-- ---------------------------------------------------------------------------
-- 8. WRITE ROUTING
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION scaling.write_event(
    p_record_id TEXT,
    p_tenant_id TEXT,
    p_event_time TIMESTAMPTZ,
    p_payload JSONB
)
RETURNS TABLE (
    inserted_event_id BIGINT,
    assigned_shard INTEGER,
    assigned_partition TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_shard_id INTEGER;
    v_partition TEXT;
    v_event_id BIGINT;
BEGIN
    IF p_record_id IS NULL
       OR p_record_id !~ '^[A-Za-z0-9_-]{1,128}$' THEN
        RAISE EXCEPTION 'Invalid record ID';
    END IF;

    IF p_tenant_id IS NULL
       OR p_tenant_id !~ '^[A-Za-z0-9_-]{1,128}$' THEN
        RAISE EXCEPTION 'Invalid tenant ID';
    END IF;

    IF p_event_time IS NULL THEN
        RAISE EXCEPTION 'Event timestamp is required';
    END IF;

    IF p_payload IS NULL THEN
        RAISE EXCEPTION 'Payload cannot be NULL';
    END IF;

    v_shard_id := scaling.get_shard(p_tenant_id);

    IF NOT EXISTS (
        SELECT 1
        FROM scaling.shards
        WHERE shard_id = v_shard_id
          AND is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Assigned shard is inactive: %', v_shard_id;
    END IF;

    v_partition := scaling.create_month_partition(
        date_trunc(
            'month',
            p_event_time AT TIME ZONE 'UTC'
        )::DATE
    );

    INSERT INTO scaling.events (
        record_id,
        tenant_id,
        shard_id,
        event_time,
        payload
    )
    VALUES (
        p_record_id,
        p_tenant_id,
        v_shard_id,
        p_event_time,
        p_payload
    )
    RETURNING event_id INTO v_event_id;

    RETURN QUERY
    SELECT
        v_event_id,
        v_shard_id,
        v_partition;
END;
$$;


-- ---------------------------------------------------------------------------
-- 9. REPLICA REGISTRATION
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION scaling.register_replica(
    p_replica_name TEXT,
    p_shard_id INTEGER,
    p_lag_ms INTEGER DEFAULT 0,
    p_maximum_lag_ms INTEGER DEFAULT 100
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_replica_id BIGINT;
BEGIN
    IF p_replica_name IS NULL
       OR p_replica_name !~ '^[A-Za-z0-9_-]{1,128}$' THEN
        RAISE EXCEPTION 'Invalid replica name';
    END IF;

    IF p_lag_ms < 0 OR p_maximum_lag_ms < 0 THEN
        RAISE EXCEPTION 'Replication lag cannot be negative';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM scaling.shards
        WHERE shard_id = p_shard_id
          AND is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Invalid or inactive shard';
    END IF;

    INSERT INTO scaling.read_replicas (
        replica_name,
        shard_id,
        replication_lag_ms,
        maximum_lag_ms,
        last_health_check
    )
    VALUES (
        p_replica_name,
        p_shard_id,
        p_lag_ms,
        p_maximum_lag_ms,
        CURRENT_TIMESTAMP
    )
    RETURNING replica_id INTO v_replica_id;

    RETURN v_replica_id;
END;
$$;


-- ---------------------------------------------------------------------------
-- 10. REPLICA HEALTH AND LAG UPDATES
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION scaling.update_replica_health(
    p_replica_id BIGINT,
    p_healthy BOOLEAN,
    p_lag_ms INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_replica_id IS NULL OR p_lag_ms < 0 THEN
        RAISE EXCEPTION 'Invalid replica ID or lag';
    END IF;

    UPDATE scaling.read_replicas
    SET
        is_healthy = p_healthy,
        replication_lag_ms = p_lag_ms,
        last_health_check = CURRENT_TIMESTAMP
    WHERE replica_id = p_replica_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Replica not found: %', p_replica_id;
    END IF;

    RETURN TRUE;
END;
$$;


-- ---------------------------------------------------------------------------
-- 11. READ ROUTING
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scaling.routing_counters (
    shard_id INTEGER PRIMARY KEY REFERENCES scaling.shards(shard_id),
    next_replica_id BIGINT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO scaling.routing_counters (shard_id)
SELECT shard_id
FROM scaling.shards
ON CONFLICT (shard_id) DO NOTHING;


CREATE OR REPLACE FUNCTION scaling.route_read(
    p_tenant_id TEXT
)
RETURNS TABLE (
    read_source TEXT,
    selected_replica_id BIGINT,
    selected_replica_name TEXT,
    selected_shard_id INTEGER,
    routing_reason TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_shard_id INTEGER;
    v_replica RECORD;
    v_next_id BIGINT;
    v_max_lag INTEGER;
BEGIN
    v_shard_id := scaling.get_shard(p_tenant_id);

    SELECT maximum_replica_lag_ms
    INTO STRICT v_max_lag
    FROM scaling.database_config
    WHERE config_id = 1;

    IF NOT EXISTS (
        SELECT 1
        FROM scaling.shards
        WHERE shard_id = v_shard_id
          AND is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Assigned shard is inactive';
    END IF;

    -- Serialize route selection for this shard.
    -- This provides deterministic round-robin selection within
    -- this PostgreSQL control database.
    INSERT INTO scaling.routing_counters (shard_id)
    VALUES (v_shard_id)
    ON CONFLICT (shard_id) DO NOTHING;

    PERFORM 1
    FROM scaling.routing_counters
    WHERE shard_id = v_shard_id
    FOR UPDATE;

    SELECT
        replica_id,
        replica_name
    INTO v_replica
    FROM scaling.read_replicas
    WHERE shard_id = v_shard_id
      AND is_healthy = TRUE
      AND replication_lag_ms <= LEAST(maximum_lag_ms, v_max_lag)
    ORDER BY
        CASE
            WHEN replica_id > COALESCE(
                (
                    SELECT next_replica_id
                    FROM scaling.routing_counters
                    WHERE shard_id = v_shard_id
                ),
                0
            ) THEN 0
            ELSE 1
        END,
        replica_id
    LIMIT 1
    FOR UPDATE;

    IF FOUND THEN
        UPDATE scaling.read_replicas
        SET reads_served = reads_served + 1
        WHERE replica_id = v_replica.replica_id;

        UPDATE scaling.routing_counters
        SET
            next_replica_id = v_replica.replica_id,
            updated_at = CURRENT_TIMESTAMP
        WHERE shard_id = v_shard_id;

        RETURN QUERY
        SELECT
            'replica'::TEXT,
            v_replica.replica_id,
            v_replica.replica_name,
            v_shard_id,
            'Healthy replica within lag threshold'::TEXT;

        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        'primary'::TEXT,
        NULL::BIGINT,
        NULL::TEXT,
        v_shard_id,
        'No eligible replica; use shard primary'::TEXT;
END;
$$;


-- ---------------------------------------------------------------------------
-- 12. OPERATIONAL STATISTICS
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW scaling.shard_statistics AS
SELECT
    s.shard_id,
    s.primary_name,
    s.is_active,
    COUNT(e.event_id) AS total_events,
    COUNT(DISTINCT e.tenant_id) AS total_tenants
FROM scaling.shards s
LEFT JOIN scaling.events e
    ON e.shard_id = s.shard_id
GROUP BY
    s.shard_id,
    s.primary_name,
    s.is_active;


CREATE OR REPLACE VIEW scaling.replica_statistics AS
SELECT
    replica_id,
    replica_name,
    shard_id,
    is_healthy,
    replication_lag_ms,
    maximum_lag_ms,
    reads_served,
    last_health_check,
    CASE
        WHEN NOT is_healthy THEN 'UNHEALTHY'
        WHEN replication_lag_ms > maximum_lag_ms THEN 'HIGH_LAG'
        ELSE 'ELIGIBLE'
    END AS replica_status
FROM scaling.read_replicas;


-- ---------------------------------------------------------------------------
-- 13. INITIAL MONTHLY PARTITIONS
-- ---------------------------------------------------------------------------

SELECT scaling.create_month_partition(
    date_trunc('month', CURRENT_DATE)::DATE
);

SELECT scaling.create_month_partition(
    (date_trunc('month', CURRENT_DATE) + INTERVAL '1 month')::DATE
);


COMMIT;


-- ===========================================================================
-- 14. DEMONSTRATION
-- ===========================================================================

-- Register replicas for the configured shards.

SELECT scaling.register_replica('replica_0_a', 0, 15, 100);
SELECT scaling.register_replica('replica_0_b', 0, 35, 100);
SELECT scaling.register_replica('replica_1_a', 1, 20, 100);
SELECT scaling.register_replica('replica_2_a', 2, 250, 100);
SELECT scaling.register_replica('replica_3_a', 3, 10, 100);

-- Register an unhealthy replica.

SELECT scaling.register_replica('replica_1_b', 1, 500, 100);

SELECT scaling.update_replica_health(
    (
        SELECT replica_id
        FROM scaling.read_replicas
        WHERE replica_name = 'replica_1_b'
    ),
    FALSE,
    500
);

-- Write events to the primary shard and monthly partition.

SELECT *
FROM scaling.write_event(
    'order_001',
    'tenant_001',
    CURRENT_TIMESTAMP,
    '{"amount":1500}'::JSONB
);

SELECT *
FROM scaling.write_event(
    'order_002',
    'tenant_002',
    CURRENT_TIMESTAMP,
    '{"amount":2500}'::JSONB
);

SELECT *
FROM scaling.write_event(
    'order_003',
    'tenant_003',
    CURRENT_TIMESTAMP,
    '{"amount":3500}'::JSONB
);

SELECT *
FROM scaling.write_event(
    'order_004',
    'tenant_004',
    CURRENT_TIMESTAMP,
    '{"amount":4500}'::JSONB
);

SELECT *
FROM scaling.write_event(
    'order_005',
    'tenant_001',
    CURRENT_TIMESTAMP,
    '{"amount":1800}'::JSONB
);

-- Inspect tenant-to-shard mapping.

SELECT
    tenant_id,
    scaling.get_shard(tenant_id) AS assigned_shard
FROM (
    VALUES
        ('tenant_001'),
        ('tenant_002'),
        ('tenant_003'),
        ('tenant_004')
) AS tenants(tenant_id);

-- Inspect read routing.

SELECT * FROM scaling.route_read('tenant_001');
SELECT * FROM scaling.route_read('tenant_002');
SELECT * FROM scaling.route_read('tenant_003');
SELECT * FROM scaling.route_read('tenant_004');

-- Query partitioned data.

SELECT
    record_id,
    tenant_id,
    shard_id,
    event_time,
    payload
FROM scaling.events
WHERE event_time >= date_trunc('month', CURRENT_TIMESTAMP)
  AND event_time < date_trunc('month', CURRENT_TIMESTAMP)
      + INTERVAL '1 month'
ORDER BY event_time;

-- Inspect shard distribution.

SELECT *
FROM scaling.shard_statistics
ORDER BY shard_id;

-- Inspect replica health.

SELECT *
FROM scaling.replica_statistics
ORDER BY shard_id, replica_id;

-- Inspect partition sizes.

SELECT
    parent.relname AS parent_table,
    child.relname AS partition_name,
    pg_size_pretty(pg_total_relation_size(child.oid)) AS partition_size
FROM pg_inherits inheritance
JOIN pg_class parent
    ON parent.oid = inheritance.inhparent
JOIN pg_class child
    ON child.oid = inheritance.inhrelid
JOIN pg_namespace namespace
    ON namespace.oid = parent.relnamespace
WHERE namespace.nspname = 'scaling'
  AND parent.relname = 'events'
ORDER BY child.relname;

-- ===========================================================================
-- END OF DATABASE SCALING IMPLEMENTATION
-- ===========================================================================
