/*
 * SCALABILITY ARCHITECTURE SIMULATOR
 * PostgreSQL 14+
 *
 * Features:
 * 1. Stateless request routing through deterministic hashing.
 * 2. Four logical shards.
 * 3. Three replicas per shard.
 * 4. Quorum-based read and write validation.
 * 5. Version-based conflict resolution.
 * 6. Soft deletion using tombstones.
 * 7. Replica health management.
 *
 * Important:
 * This script implements a transactional database simulation.
 * It does not automatically distribute physical data across
 * independent PostgreSQL servers.
 */

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

DROP SCHEMA IF EXISTS scalability CASCADE;

CREATE SCHEMA scalability;

SET search_path TO scalability, public;

-- ---------------------------------------------------------
-- 1. Configuration
-- ---------------------------------------------------------

CREATE TABLE cluster_config (
    config_id SMALLINT PRIMARY KEY CHECK (config_id = 1),
    shard_count INTEGER NOT NULL CHECK (shard_count > 0),
    replication_factor INTEGER NOT NULL
        CHECK (replication_factor >= 3),
    quorum_size INTEGER NOT NULL,
    CHECK (
        quorum_size = replication_factor / 2 + 1
    )
);

INSERT INTO cluster_config (
    config_id,
    shard_count,
    replication_factor,
    quorum_size
)
VALUES (1, 4, 3, 2);

-- ---------------------------------------------------------
-- 2. Shard metadata
-- ---------------------------------------------------------

CREATE TABLE shards (
    shard_id INTEGER PRIMARY KEY,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO shards (shard_id)
SELECT generate_series(0, 3);

-- ---------------------------------------------------------
-- 3. Replica metadata
-- ---------------------------------------------------------

CREATE TABLE replicas (
    shard_id INTEGER NOT NULL REFERENCES shards(shard_id),
    replica_id INTEGER NOT NULL,
    node_name TEXT NOT NULL UNIQUE,
    is_healthy BOOLEAN NOT NULL DEFAULT TRUE,
    last_health_check TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (shard_id, replica_id),

    CHECK (replica_id >= 0)
);

INSERT INTO replicas (
    shard_id,
    replica_id,
    node_name
)
SELECT
    shard_id,
    replica_id,
    'shard-' || shard_id || '-replica-' || replica_id
FROM shards
CROSS JOIN generate_series(0, 2) AS replica_id;

-- ---------------------------------------------------------
-- 4. Replicated key-value storage
-- ---------------------------------------------------------

CREATE TABLE replicated_records (
    shard_id INTEGER NOT NULL,
    replica_id INTEGER NOT NULL,
    record_key VARCHAR(256) NOT NULL,
    record_value TEXT,
    record_version BIGINT NOT NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (
        shard_id,
        replica_id,
        record_key
    ),

    FOREIGN KEY (shard_id, replica_id)
        REFERENCES replicas(shard_id, replica_id),

    CHECK (record_version > 0),

    CHECK (
        (is_deleted = TRUE AND record_value IS NULL)
        OR
        (is_deleted = FALSE AND record_value IS NOT NULL)
    )
);

CREATE INDEX idx_records_key
ON replicated_records(record_key);

CREATE INDEX idx_records_shard_version
ON replicated_records(shard_id, record_version DESC);

-- ---------------------------------------------------------
-- 5. Deterministic hash-based shard routing
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION route_shard(
    p_key TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
STRICT
AS $$
DECLARE
    v_hash BIGINT;
    v_shard_count INTEGER;
BEGIN
    IF LENGTH(p_key) = 0 OR LENGTH(p_key) > 256 THEN
        RAISE EXCEPTION 'Invalid key length';
    END IF;

    SELECT shard_count
    INTO v_shard_count
    FROM cluster_config
    WHERE config_id = 1;

    /*
     * SHA-256 provides deterministic cross-session routing.
     * The first 8 hexadecimal digits are converted to a
     * positive 32-bit integer.
     */
    v_hash := (
        ('x' || SUBSTRING(
            ENCODE(
                DIGEST(
                    CONVERT_TO(p_key, 'UTF8'),
                    'sha256'
                ),
                'hex'
            ),
            1,
            8
        ))::BIT(32)::BIGINT
    );

    RETURN MOD(v_hash, v_shard_count)::INTEGER;
END;
$$;

-- ---------------------------------------------------------
-- 6. Replica health management
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION set_replica_health(
    p_shard_id INTEGER,
    p_replica_id INTEGER,
    p_healthy BOOLEAN
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_healthy IS NULL THEN
        RAISE EXCEPTION 'Health status cannot be NULL';
    END IF;

    UPDATE replicas
    SET
        is_healthy = p_healthy,
        last_health_check = NOW()
    WHERE shard_id = p_shard_id
      AND replica_id = p_replica_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Replica does not exist';
    END IF;

    RETURN CASE
        WHEN p_healthy THEN 'REPLICA_ONLINE'
        ELSE 'REPLICA_OFFLINE'
    END;
END;
$$;

-- ---------------------------------------------------------
-- 7. Quorum validation
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION check_quorum(
    p_shard_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_healthy INTEGER;
    v_quorum INTEGER;
BEGIN
    SELECT quorum_size
    INTO v_quorum
    FROM cluster_config
    WHERE config_id = 1;

    SELECT COUNT(*)
    INTO v_healthy
    FROM replicas
    WHERE shard_id = p_shard_id
      AND is_healthy = TRUE;

    IF v_healthy < v_quorum THEN
        RAISE EXCEPTION
            'Quorum unavailable: % healthy replicas, % required',
            v_healthy,
            v_quorum;
    END IF;

    RETURN v_healthy;
END;
$$;

-- ---------------------------------------------------------
-- 8. Write operation
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION put_record(
    p_key TEXT,
    p_value TEXT
)
RETURNS TABLE (
    result TEXT,
    shard INTEGER,
    version BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_shard INTEGER;
    v_version BIGINT;
    v_current_version BIGINT;
    v_healthy INTEGER;
BEGIN
    IF p_key IS NULL OR LENGTH(p_key) = 0
       OR LENGTH(p_key) > 256 THEN
        RAISE EXCEPTION 'Invalid key';
    END IF;

    IF p_value IS NULL OR LENGTH(p_value) > 10000 THEN
        RAISE EXCEPTION 'Invalid value';
    END IF;

    v_shard := route_shard(p_key);

    -- Serialize writes for the same logical shard.
    PERFORM pg_advisory_xact_lock(v_shard);

    v_healthy := check_quorum(v_shard);

    SELECT COALESCE(MAX(record_version), 0)
    INTO v_current_version
    FROM replicated_records
    WHERE shard_id = v_shard
      AND record_key = p_key;

    v_version := v_current_version + 1;

    INSERT INTO replicated_records (
        shard_id,
        replica_id,
        record_key,
        record_value,
        record_version,
        is_deleted,
        updated_at
    )
    SELECT
        r.shard_id,
        r.replica_id,
        p_key,
        p_value,
        v_version,
        FALSE,
        NOW()
    FROM replicas r
    WHERE r.shard_id = v_shard
      AND r.is_healthy = TRUE

    ON CONFLICT (
        shard_id,
        replica_id,
        record_key
    )
    DO UPDATE SET
        record_value = EXCLUDED.record_value,
        record_version = EXCLUDED.record_version,
        is_deleted = FALSE,
        updated_at = NOW()
    WHERE replicated_records.record_version
          <= EXCLUDED.record_version;

    RETURN QUERY
    SELECT
        'STORED'::TEXT,
        v_shard,
        v_version;
END;
$$;

-- ---------------------------------------------------------
-- 9. Read operation
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION get_record(
    p_key TEXT
)
RETURNS TABLE (
    result TEXT,
    record_value TEXT,
    shard INTEGER,
    version BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_shard INTEGER;
    v_value TEXT;
    v_version BIGINT;
    v_deleted BOOLEAN;
BEGIN
    IF p_key IS NULL OR LENGTH(p_key) = 0
       OR LENGTH(p_key) > 256 THEN
        RAISE EXCEPTION 'Invalid key';
    END IF;

    v_shard := route_shard(p_key);

    PERFORM check_quorum(v_shard);

    SELECT
        rr.record_value,
        rr.record_version,
        rr.is_deleted
    INTO
        v_value,
        v_version,
        v_deleted
    FROM replicated_records rr
    JOIN replicas r
      ON r.shard_id = rr.shard_id
     AND r.replica_id = rr.replica_id
    WHERE rr.shard_id = v_shard
      AND rr.record_key = p_key
      AND r.is_healthy = TRUE
    ORDER BY rr.record_version DESC
    LIMIT 1;

    IF NOT FOUND OR v_deleted THEN
        RETURN QUERY
        SELECT
            'NOT_FOUND'::TEXT,
            NULL::TEXT,
            v_shard,
            NULL::BIGINT;

        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        'FOUND'::TEXT,
        v_value,
        v_shard,
        v_version;
END;
$$;

-- ---------------------------------------------------------
-- 10. Delete operation
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION delete_record(
    p_key TEXT
)
RETURNS TABLE (
    result TEXT,
    shard INTEGER,
    version BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_shard INTEGER;
    v_version BIGINT;
    v_current BIGINT;
    v_deleted BOOLEAN;
BEGIN
    IF p_key IS NULL OR LENGTH(p_key) = 0
       OR LENGTH(p_key) > 256 THEN
        RAISE EXCEPTION 'Invalid key';
    END IF;

    v_shard := route_shard(p_key);

    PERFORM pg_advisory_xact_lock(v_shard);

    PERFORM check_quorum(v_shard);

    SELECT
        MAX(record_version),
        BOOL_AND(is_deleted)
    INTO
        v_current,
        v_deleted
    FROM replicated_records
    WHERE shard_id = v_shard
      AND record_key = p_key;

    IF v_current IS NULL OR v_deleted THEN
        RETURN QUERY
        SELECT
            'NOT_FOUND'::TEXT,
            v_shard,
            NULL::BIGINT;

        RETURN;
    END IF;

    v_version := v_current + 1;

    INSERT INTO replicated_records (
        shard_id,
        replica_id,
        record_key,
        record_value,
        record_version,
        is_deleted,
        updated_at
    )
    SELECT
        r.shard_id,
        r.replica_id,
        p_key,
        NULL,
        v_version,
        TRUE,
        NOW()
    FROM replicas r
    WHERE r.shard_id = v_shard
      AND r.is_healthy = TRUE

    ON CONFLICT (
        shard_id,
        replica_id,
        record_key
    )
    DO UPDATE SET
        record_value = NULL,
        record_version = EXCLUDED.record_version,
        is_deleted = TRUE,
        updated_at = NOW();

    RETURN QUERY
    SELECT
        'DELETED'::TEXT,
        v_shard,
        v_version;
END;
$$;

-- ---------------------------------------------------------
-- 11. Cluster health monitoring
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW cluster_health AS
SELECT
    s.shard_id,
    COUNT(r.replica_id) AS total_replicas,
    COUNT(r.replica_id) FILTER (
        WHERE r.is_healthy
    ) AS healthy_replicas,
    c.quorum_size,
    (
        COUNT(r.replica_id) FILTER (
            WHERE r.is_healthy
        ) >= c.quorum_size
    ) AS quorum_available
FROM shards s
CROSS JOIN cluster_config c
LEFT JOIN replicas r
    ON r.shard_id = s.shard_id
GROUP BY
    s.shard_id,
    c.quorum_size;

-- ---------------------------------------------------------
-- 12. Example operations
-- ---------------------------------------------------------

-- Store a value on the healthy replicas.
-- SELECT * FROM put_record('customer-100', 'Atul');

-- Retrieve a value.
-- SELECT * FROM get_record('customer-100');

-- Delete a value using a versioned tombstone.
-- SELECT * FROM delete_record('customer-100');

-- Simulate replica failure.
-- SELECT set_replica_health(0, 0, FALSE);

-- Recover a replica.
-- SELECT set_replica_health(0, 0, TRUE);

-- Inspect cluster health.
-- SELECT * FROM cluster_health ORDER BY shard_id;

COMMIT;
