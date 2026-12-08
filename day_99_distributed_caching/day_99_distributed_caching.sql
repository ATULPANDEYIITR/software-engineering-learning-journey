
-- Distributed caching: PostgreSQL reference architecture.
-- PostgreSQL 15 or later.

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed_cache;

SET search_path TO distributed_cache, public;

CREATE TABLE IF NOT EXISTS cache_clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_name VARCHAR(120) NOT NULL UNIQUE,
    consistency_mode VARCHAR(20) NOT NULL
        CHECK (consistency_mode IN ('EVENTUAL', 'STRONG')),
    replication_factor INTEGER NOT NULL DEFAULT 3
        CHECK (replication_factor BETWEEN 1 AND 32),
    default_ttl_seconds INTEGER NOT NULL DEFAULT 60
        CHECK (default_ttl_seconds > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS cache_nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES cache_clusters(cluster_id)
        ON DELETE CASCADE,
    node_name VARCHAR(120) NOT NULL,
    endpoint TEXT NOT NULL,
    node_state VARCHAR(20) NOT NULL DEFAULT 'ACTIVE'
        CHECK (node_state IN ('ACTIVE', 'UNAVAILABLE', 'DRAINING')),
    capacity_entries INTEGER NOT NULL DEFAULT 10000
        CHECK (capacity_entries > 0),
    last_heartbeat TIMESTAMPTZ,
    UNIQUE (cluster_id, node_name)
);

CREATE INDEX IF NOT EXISTS idx_cache_nodes_health
ON cache_nodes(cluster_id, node_state, last_heartbeat);

CREATE TABLE IF NOT EXISTS cache_records (
    record_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES cache_clusters(cluster_id)
        ON DELETE CASCADE,
    cache_key VARCHAR(250) NOT NULL,
    cache_value JSONB NOT NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version > 0),
    ttl_seconds INTEGER NOT NULL DEFAULT 60 CHECK (ttl_seconds > 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMPTZ NOT NULL,
    UNIQUE (cluster_id, cache_key)
);

CREATE INDEX IF NOT EXISTS idx_cache_records_expiration
ON cache_records(expires_at);

CREATE INDEX IF NOT EXISTS idx_cache_records_cluster_version
ON cache_records(cluster_id, version);

CREATE INDEX IF NOT EXISTS idx_cache_records_value
ON cache_records USING GIN(cache_value);

CREATE TABLE IF NOT EXISTS cache_replicas (
    replica_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    record_id BIGINT NOT NULL REFERENCES cache_records(record_id)
        ON DELETE CASCADE,
    node_id BIGINT NOT NULL REFERENCES cache_nodes(node_id)
        ON DELETE CASCADE,
    cached_version BIGINT NOT NULL CHECK (cached_version > 0),
    replica_state VARCHAR(20) NOT NULL DEFAULT 'VALID'
        CHECK (replica_state IN ('VALID', 'STALE', 'INVALID', 'LOADING')),
    cached_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE(record_id, node_id)
);

CREATE INDEX IF NOT EXISTS idx_cache_replicas_state
ON cache_replicas(node_id, replica_state, record_id);

CREATE TABLE IF NOT EXISTS invalidation_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES cache_clusters(cluster_id),
    record_id BIGINT REFERENCES cache_records(record_id)
        ON DELETE SET NULL,
    cache_key VARCHAR(250) NOT NULL,
    target_version BIGINT NOT NULL CHECK (target_version > 0),
    event_type VARCHAR(20) NOT NULL
        CHECK (event_type IN ('UPDATE', 'DELETE', 'EXPIRE', 'REPAIR')),
    delivery_state VARCHAR(20) NOT NULL DEFAULT 'PENDING'
        CHECK (delivery_state IN ('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_invalidation_pending
ON invalidation_events(cluster_id, created_at, event_id)
WHERE delivery_state IN ('PENDING', 'FAILED');

CREATE TABLE IF NOT EXISTS cache_access_logs (
    access_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES cache_clusters(cluster_id),
    cache_key VARCHAR(250) NOT NULL,
    access_type VARCHAR(10) NOT NULL
        CHECK (access_type IN ('HIT', 'MISS', 'ERROR')),
    latency_ms NUMERIC(12, 3) NOT NULL CHECK (latency_ms >= 0),
    accessed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_cache_access_reporting
ON cache_access_logs(cluster_id, accessed_at, access_type);

-- Ensure expiry is derived from the record's configured TTL.

CREATE OR REPLACE FUNCTION set_cache_expiration()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        NEW.expires_at :=
            COALESCE(NEW.updated_at, CURRENT_TIMESTAMP)
            + make_interval(secs => NEW.ttl_seconds);
    ELSE
        NEW.updated_at := CURRENT_TIMESTAMP;
        NEW.expires_at :=
            NEW.updated_at + make_interval(secs => NEW.ttl_seconds);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cache_expiration ON cache_records;

CREATE TRIGGER trg_cache_expiration
BEFORE INSERT OR UPDATE OF cache_value, ttl_seconds
ON cache_records
FOR EACH ROW
EXECUTE FUNCTION set_cache_expiration();

-- Updating an authoritative value creates an invalidation event.
-- The event is durable; an external worker delivers it to cache nodes.

CREATE OR REPLACE FUNCTION enqueue_cache_invalidation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO invalidation_events (
        cluster_id,
        record_id,
        cache_key,
        target_version,
        event_type
    )
    VALUES (
        NEW.cluster_id,
        NEW.record_id,
        NEW.cache_key,
        NEW.version,
        'UPDATE'
    );

    UPDATE cache_replicas
    SET replica_state = 'STALE'
    WHERE record_id = NEW.record_id
      AND cached_version < NEW.version;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cache_invalidation ON cache_records;

CREATE TRIGGER trg_cache_invalidation
AFTER UPDATE OF cache_value, version
ON cache_records
FOR EACH ROW
WHEN (OLD.version < NEW.version)
EXECUTE FUNCTION enqueue_cache_invalidation();

-- Sample clusters.

INSERT INTO cache_clusters (
    cluster_name,
    consistency_mode,
    replication_factor,
    default_ttl_seconds
)
VALUES
    ('customer-cache', 'EVENTUAL', 3, 60),
    ('financial-cache', 'STRONG', 3, 30)
ON CONFLICT (cluster_name) DO NOTHING;

INSERT INTO cache_nodes (
    cluster_id, node_name, endpoint, node_state, capacity_entries
)
SELECT cluster_id, node_name, endpoint, 'ACTIVE', 10000
FROM cache_clusters
CROSS JOIN (
    VALUES
        ('cache-node-1', 'tcp://10.0.0.11:6379'),
        ('cache-node-2', 'tcp://10.0.0.12:6379'),
        ('cache-node-3', 'tcp://10.0.0.13:6379')
) AS nodes(node_name, endpoint)
ON CONFLICT (cluster_id, node_name) DO NOTHING;

INSERT INTO cache_records (
    cluster_id,
    cache_key,
    cache_value,
    version,
    ttl_seconds,
    updated_at,
    expires_at
)
SELECT
    cluster_id,
    sample.cache_key,
    sample.cache_value::JSONB,
    1,
    sample.ttl_seconds,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP + make_interval(secs => sample.ttl_seconds)
FROM cache_clusters
CROSS JOIN (
    VALUES
        ('customer:101', '{"name":"Aarav","tier":"gold"}', 60),
        ('customer:102', '{"name":"Meera","tier":"silver"}', 60),
        ('account:201', '{"balance":5000,"currency":"INR"}', 30)
) AS sample(cache_key, cache_value, ttl_seconds)
WHERE
    (cluster_name = 'customer-cache'
        AND sample.cache_key LIKE 'customer:%')
    OR
    (cluster_name = 'financial-cache'
        AND sample.cache_key LIKE 'account:%')
ON CONFLICT (cluster_id, cache_key) DO NOTHING;

-- Assign replicas to active nodes.

INSERT INTO cache_replicas (
    record_id,
    node_id,
    cached_version,
    replica_state
)
SELECT
    records.record_id,
    nodes.node_id,
    records.version,
    'VALID'
FROM cache_records records
JOIN cache_nodes nodes
    ON nodes.cluster_id = records.cluster_id
WHERE nodes.node_state = 'ACTIVE'
ON CONFLICT (record_id, node_id) DO NOTHING;

-- Transactional authoritative update.
-- The database commit and invalidation event are atomic.

CREATE OR REPLACE FUNCTION update_cached_record(
    p_cluster_id BIGINT,
    p_key VARCHAR(250),
    p_value JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    updated_version BIGINT;
BEGIN
    IF p_key IS NULL OR length(trim(p_key)) = 0 THEN
        RAISE EXCEPTION 'Cache key cannot be empty';
    END IF;

    UPDATE cache_records
    SET
        cache_value = p_value,
        version = version + 1
    WHERE cluster_id = p_cluster_id
      AND cache_key = p_key
    RETURNING version INTO updated_version;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cache record does not exist: %', p_key;
    END IF;

    RETURN updated_version;
END;
$$;

-- Durable deletion invalidation is recorded before deleting the record.
-- record_id becomes NULL through ON DELETE SET NULL.

CREATE OR REPLACE FUNCTION delete_cached_record(
    p_cluster_id BIGINT,
    p_key VARCHAR(250)
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    current_record BIGINT;
    current_version BIGINT;
BEGIN
    SELECT record_id, version
    INTO current_record, current_version
    FROM cache_records
    WHERE cluster_id = p_cluster_id
      AND cache_key = p_key
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    INSERT INTO invalidation_events (
        cluster_id,
        record_id,
        cache_key,
        target_version,
        event_type
    )
    VALUES (
        p_cluster_id,
        current_record,
        p_key,
        current_version + 1,
        'DELETE'
    );

    DELETE FROM cache_records
    WHERE record_id = current_record;

    RETURN TRUE;
END;
$$;

-- Claim pending invalidation work safely among concurrent workers.
-- SKIP LOCKED prevents two workers from claiming the same event.

CREATE OR REPLACE FUNCTION claim_invalidation_events(
    p_batch_size INTEGER DEFAULT 100
)
RETURNS SETOF invalidation_events
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_batch_size < 1 OR p_batch_size > 1000 THEN
        RAISE EXCEPTION 'Batch size must be between 1 and 1000';
    END IF;

    RETURN QUERY
    WITH selected AS (
        SELECT event_id
        FROM invalidation_events
        WHERE delivery_state IN ('PENDING', 'FAILED')
          AND attempts < 10
        ORDER BY created_at, event_id
        FOR UPDATE SKIP LOCKED
        LIMIT p_batch_size
    )
    UPDATE invalidation_events event
    SET
        delivery_state = 'PROCESSING',
        attempts = event.attempts + 1
    FROM selected
    WHERE event.event_id = selected.event_id
    RETURNING event.*;
END;
$$;

-- Record successful delivery of an invalidation event.

CREATE OR REPLACE FUNCTION complete_invalidation(
    p_event_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    target_event invalidation_events%ROWTYPE;
BEGIN
    UPDATE invalidation_events
    SET
        delivery_state = 'COMPLETED',
        processed_at = CURRENT_TIMESTAMP
    WHERE event_id = p_event_id
      AND delivery_state = 'PROCESSING'
    RETURNING * INTO target_event;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF target_event.record_id IS NOT NULL THEN
        UPDATE cache_replicas
        SET replica_state = 'INVALID'
        WHERE record_id = target_event.record_id
          AND cached_version <= target_event.target_version;
    ELSE
        UPDATE cache_replicas replicas
        SET replica_state = 'INVALID'
        FROM cache_records records
        WHERE records.record_id = replicas.record_id
          AND records.cluster_id = target_event.cluster_id
          AND records.cache_key = target_event.cache_key
          AND replicas.cached_version <= target_event.target_version;
    END IF;

    RETURN TRUE;
END;
$$;

-- Return records that are safe to read from a replica.
-- A replica is eligible only when its version is current.

CREATE OR REPLACE VIEW valid_cache_replicas AS
SELECT
    clusters.cluster_name,
    records.cache_key,
    records.cache_value,
    records.version AS authoritative_version,
    nodes.node_name,
    replicas.cached_version,
    records.expires_at
FROM cache_replicas replicas
JOIN cache_records records
    ON records.record_id = replicas.record_id
JOIN cache_nodes nodes
    ON nodes.node_id = replicas.node_id
JOIN cache_clusters clusters
    ON clusters.cluster_id = records.cluster_id
WHERE replicas.replica_state = 'VALID'
  AND nodes.node_state = 'ACTIVE'
  AND replicas.cached_version = records.version
  AND records.expires_at > CURRENT_TIMESTAMP;

-- Operational report: cache node health.

SELECT
    clusters.cluster_name,
    nodes.node_name,
    nodes.node_state,
    nodes.capacity_entries,
    nodes.last_heartbeat
FROM cache_nodes nodes
JOIN cache_clusters clusters
    ON clusters.cluster_id = nodes.cluster_id
ORDER BY clusters.cluster_name, nodes.node_name;

-- Operational report: invalidation queue.

SELECT
    clusters.cluster_name,
    events.delivery_state,
    COUNT(*) AS event_count,
    MAX(events.attempts) AS maximum_attempts
FROM invalidation_events events
JOIN cache_clusters clusters
    ON clusters.cluster_id = events.cluster_id
GROUP BY clusters.cluster_name, events.delivery_state
ORDER BY clusters.cluster_name, events.delivery_state;

-- Cache hit ratio report.

SELECT
    clusters.cluster_name,
    COUNT(*) FILTER (
        WHERE access_type = 'HIT'
    ) AS hits,
    COUNT(*) FILTER (
        WHERE access_type = 'MISS'
    ) AS misses,
    COUNT(*) FILTER (
        WHERE access_type = 'ERROR'
    ) AS errors,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE access_type = 'HIT'
        ) / NULLIF(
            COUNT(*) FILTER (
                WHERE access_type IN ('HIT', 'MISS')
            ), 0
        ),
        2
    ) AS hit_ratio_percentage,
    ROUND(AVG(latency_ms), 3) AS average_latency_ms
FROM cache_access_logs logs
JOIN cache_clusters clusters
    ON clusters.cluster_id = logs.cluster_id
WHERE logs.accessed_at >= CURRENT_TIMESTAMP - INTERVAL '24 hours'
GROUP BY clusters.cluster_name;

-- Identify expired authoritative records.

SELECT
    cluster_id,
    cache_key,
    version,
    expires_at
FROM cache_records
WHERE expires_at <= CURRENT_TIMESTAMP
ORDER BY expires_at;

-- Identify stale or invalid replicas.

SELECT
    records.cache_key,
    nodes.node_name,
    records.version AS authoritative_version,
    replicas.cached_version,
    replicas.replica_state
FROM cache_replicas replicas
JOIN cache_records records
    ON records.record_id = replicas.record_id
JOIN cache_nodes nodes
    ON nodes.node_id = replicas.node_id
WHERE replicas.replica_state <> 'VALID'
   OR replicas.cached_version <> records.version
ORDER BY records.cache_key;

-- Demonstrate transactional update and rollback protection.

DO $$
DECLARE
    selected_cluster BIGINT;
    new_version BIGINT;
BEGIN
    SELECT cluster_id
    INTO selected_cluster
    FROM cache_clusters
    WHERE cluster_name = 'customer-cache';

    IF selected_cluster IS NOT NULL THEN
        new_version := update_cached_record(
            selected_cluster,
            'customer:101',
            '{"name":"Aarav","tier":"platinum"}'::JSONB
        );

        RAISE NOTICE 'New authoritative version: %', new_version;
    END IF;
END;
$$;

COMMIT;
