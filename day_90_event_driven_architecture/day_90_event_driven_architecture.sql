-- ============================================================
-- EVENT-DRIVEN ARCHITECTURE
-- PostgreSQL 15+
--
-- Domain:
-- Events, producers, consumers, topics, subscriptions,
-- consumer groups, event deliveries, retries, dead letters,
-- event ordering, and processing observability.
--
-- Execute using a PostgreSQL database with appropriate
-- schema-creation permissions.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS event_platform;

SET search_path TO event_platform, public;

-- ============================================================
-- 1. ENUMERATIONS
-- ============================================================

CREATE TYPE event_status AS ENUM (
    'published',
    'processing',
    'processed',
    'failed',
    'dead_lettered'
);

CREATE TYPE consumer_status AS ENUM (
    'active',
    'paused',
    'disabled'
);

CREATE TYPE delivery_status AS ENUM (
    'pending',
    'processing',
    'acknowledged',
    'failed',
    'dead_lettered',
    'filtered'
);

CREATE TYPE producer_status AS ENUM (
    'active',
    'disabled'
);

-- ============================================================
-- 2. PRODUCERS
-- ============================================================

CREATE TABLE producers (
    producer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    producer_name VARCHAR(120) NOT NULL UNIQUE,

    service_name VARCHAR(120) NOT NULL,

    status producer_status NOT NULL DEFAULT 'active',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 3. TOPICS
-- ============================================================

CREATE TABLE topics (
    topic_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    topic_name VARCHAR(160) NOT NULL UNIQUE,

    description TEXT,

    retention_days INTEGER NOT NULL DEFAULT 30,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_topic_retention
        CHECK (retention_days BETWEEN 1 AND 3650),

    CONSTRAINT valid_topic_name
        CHECK (
            topic_name ~ '^[a-z][a-z0-9._-]*$'
        )
);

-- ============================================================
-- 4. PRODUCER-TOPIC PERMISSIONS
-- ============================================================

CREATE TABLE producer_topic_permissions (
    producer_id BIGINT NOT NULL
        REFERENCES producers(producer_id),

    topic_id BIGINT NOT NULL
        REFERENCES topics(topic_id),

    can_publish BOOLEAN NOT NULL DEFAULT TRUE,

    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (producer_id, topic_id)
);

-- ============================================================
-- 5. CONSUMERS
-- ============================================================

CREATE TABLE consumers (
    consumer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_name VARCHAR(120) NOT NULL UNIQUE,

    service_name VARCHAR(120) NOT NULL,

    status consumer_status NOT NULL DEFAULT 'active',

    max_retries INTEGER NOT NULL DEFAULT 3,

    retry_delay_ms INTEGER NOT NULL DEFAULT 100,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_retry_count
        CHECK (max_retries BETWEEN 0 AND 20),

    CONSTRAINT valid_retry_delay
        CHECK (retry_delay_ms BETWEEN 0 AND 60000)
);

-- ============================================================
-- 6. CONSUMER GROUPS
-- ============================================================

CREATE TABLE consumer_groups (
    group_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    group_name VARCHAR(120) NOT NULL UNIQUE,

    description TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE consumer_group_members (
    group_id BIGINT NOT NULL
        REFERENCES consumer_groups(group_id)
        ON DELETE CASCADE,

    consumer_id BIGINT NOT NULL
        REFERENCES consumers(consumer_id)
        ON DELETE CASCADE,

    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (group_id, consumer_id)
);

-- ============================================================
-- 7. SUBSCRIPTIONS
-- ============================================================

CREATE TABLE subscriptions (
    subscription_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    topic_id BIGINT NOT NULL
        REFERENCES topics(topic_id),

    consumer_id BIGINT
        REFERENCES consumers(consumer_id),

    group_id BIGINT
        REFERENCES consumer_groups(group_id),

    filter_expression JSONB NOT NULL DEFAULT '{}'::jsonb,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT subscription_target_required
        CHECK (
            (consumer_id IS NOT NULL)::INTEGER
            +
            (group_id IS NOT NULL)::INTEGER
            = 1
        ),

    CONSTRAINT valid_filter_expression
        CHECK (jsonb_typeof(filter_expression) = 'object')
);

CREATE UNIQUE INDEX unique_direct_subscription
    ON subscriptions(topic_id, consumer_id)
    WHERE consumer_id IS NOT NULL;

CREATE UNIQUE INDEX unique_group_subscription
    ON subscriptions(topic_id, group_id)
    WHERE group_id IS NOT NULL;

-- ============================================================
-- 8. EVENT STORE
-- ============================================================

CREATE TABLE events (
    event_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    topic_id BIGINT NOT NULL
        REFERENCES topics(topic_id),

    producer_id BIGINT NOT NULL
        REFERENCES producers(producer_id),

    event_type VARCHAR(160) NOT NULL,

    aggregate_type VARCHAR(120) NOT NULL,

    aggregate_id VARCHAR(160) NOT NULL,

    aggregate_sequence BIGINT NOT NULL,

    correlation_id UUID NOT NULL,

    causation_id UUID,

    schema_version INTEGER NOT NULL DEFAULT 1,

    payload JSONB NOT NULL,

    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,

    status event_status NOT NULL DEFAULT 'published',

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    stored_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_event_type
        CHECK (
            event_type ~ '^[a-z][a-z0-9._-]*$'
        ),

    CONSTRAINT valid_schema_version
        CHECK (schema_version > 0),

    CONSTRAINT valid_aggregate_sequence
        CHECK (aggregate_sequence > 0),

    CONSTRAINT valid_payload
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT valid_metadata
        CHECK (jsonb_typeof(metadata) = 'object'),

    CONSTRAINT unique_aggregate_sequence
        UNIQUE (
            aggregate_type,
            aggregate_id,
            aggregate_sequence
        )
);

-- ============================================================
-- 9. EVENT DELIVERY TRACKING
-- ============================================================

CREATE TABLE event_deliveries (
    delivery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id UUID NOT NULL
        REFERENCES events(event_id),

    subscription_id BIGINT NOT NULL
        REFERENCES subscriptions(subscription_id),

    consumer_id BIGINT NOT NULL
        REFERENCES consumers(consumer_id),

    delivery_status delivery_status NOT NULL DEFAULT 'pending',

    attempt_count INTEGER NOT NULL DEFAULT 0,

    next_attempt_at TIMESTAMPTZ,

    first_attempt_at TIMESTAMPTZ,

    acknowledged_at TIMESTAMPTZ,

    last_error TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_attempt_count
        CHECK (attempt_count >= 0),

    CONSTRAINT unique_event_consumer_delivery
        UNIQUE (event_id, consumer_id)
);

CREATE INDEX idx_delivery_pending
    ON event_deliveries(
        delivery_status,
        next_attempt_at
    )
    WHERE delivery_status IN ('pending', 'failed');

CREATE INDEX idx_delivery_consumer_status
    ON event_deliveries(
        consumer_id,
        delivery_status
    );

-- ============================================================
-- 10. DEAD-LETTER QUEUE
-- ============================================================

CREATE TABLE dead_letters (
    dead_letter_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    delivery_id BIGINT NOT NULL UNIQUE
        REFERENCES event_deliveries(delivery_id),

    event_id UUID NOT NULL
        REFERENCES events(event_id),

    consumer_id BIGINT NOT NULL
        REFERENCES consumers(consumer_id),

    failure_reason TEXT NOT NULL,

    attempts INTEGER NOT NULL,

    original_failure_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    resolved_at TIMESTAMPTZ,

    resolution_note TEXT,

    CONSTRAINT valid_dead_letter_attempts
        CHECK (attempts > 0)
);

CREATE INDEX idx_dead_letter_unresolved
    ON dead_letters(original_failure_at)
    WHERE resolved_at IS NULL;

-- ============================================================
-- 11. EVENT PROCESSING AUDIT
-- ============================================================

CREATE TABLE processing_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    delivery_id BIGINT
        REFERENCES event_deliveries(delivery_id),

    previous_status delivery_status,

    new_status delivery_status NOT NULL,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 12. DELIVERY STATUS AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_delivery_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.delivery_status IS DISTINCT FROM
       NEW.delivery_status THEN

        INSERT INTO processing_audit (
            delivery_id,
            previous_status,
            new_status,
            details
        )
        VALUES (
            NEW.delivery_id,
            OLD.delivery_status,
            NEW.delivery_status,
            jsonb_build_object(
                'attempt_count', NEW.attempt_count,
                'last_error', NEW.last_error
            )
        );
    END IF;

    NEW.updated_at := NOW();

    RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_status_audit
BEFORE UPDATE ON event_deliveries
FOR EACH ROW
EXECUTE FUNCTION audit_delivery_status();

-- ============================================================
-- 13. PRODUCER AUTHORIZATION AND EVENT VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_event_publication()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    producer_active BOOLEAN;
    permission_exists BOOLEAN;
BEGIN
    SELECT status = 'active'
    INTO producer_active
    FROM producers
    WHERE producer_id = NEW.producer_id;

    IF producer_active IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION
            'Producer % is not active',
            NEW.producer_id;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM producer_topic_permissions p
        WHERE p.producer_id = NEW.producer_id
          AND p.topic_id = NEW.topic_id
          AND p.can_publish = TRUE
    )
    INTO permission_exists;

    IF NOT permission_exists THEN
        RAISE EXCEPTION
            'Producer % cannot publish to topic %',
            NEW.producer_id,
            NEW.topic_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER event_publication_authorization
BEFORE INSERT ON events
FOR EACH ROW
EXECUTE FUNCTION validate_event_publication();

-- ============================================================
-- 14. AUTOMATIC DELIVERY CREATION
-- ============================================================

CREATE OR REPLACE FUNCTION create_event_deliveries()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    INSERT INTO event_deliveries (
        event_id,
        subscription_id,
        consumer_id
    )
    SELECT
        NEW.event_id,
        s.subscription_id,
        c.consumer_id
    FROM subscriptions s
    JOIN consumers c
        ON c.consumer_id = s.consumer_id
    WHERE s.topic_id = NEW.topic_id
      AND s.active = TRUE
      AND c.status = 'active'

    ON CONFLICT (event_id, consumer_id)
    DO NOTHING;

    -- Group subscriptions create one logical delivery
    -- for each eligible active group member.
    INSERT INTO event_deliveries (
        event_id,
        subscription_id,
        consumer_id
    )
    SELECT
        NEW.event_id,
        s.subscription_id,
        c.consumer_id
    FROM subscriptions s
    JOIN consumer_group_members gm
        ON gm.group_id = s.group_id
    JOIN consumers c
        ON c.consumer_id = gm.consumer_id
    WHERE s.topic_id = NEW.topic_id
      AND s.active = TRUE
      AND s.group_id IS NOT NULL
      AND c.status = 'active'

    ON CONFLICT (event_id, consumer_id)
    DO NOTHING;

    RETURN NEW;
END;
$$;

CREATE TRIGGER event_delivery_creation
AFTER INSERT ON events
FOR EACH ROW
EXECUTE FUNCTION create_event_deliveries();

-- ============================================================
-- 15. DELIVERY CLAIMING
-- ============================================================

CREATE OR REPLACE FUNCTION claim_next_deliveries(
    p_consumer_id BIGINT,
    p_batch_size INTEGER DEFAULT 10
)
RETURNS SETOF event_deliveries
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_batch_size < 1 OR p_batch_size > 500 THEN
        RAISE EXCEPTION
            'Batch size must be between 1 and 500';
    END IF;

    RETURN QUERY
    WITH selected AS (
        SELECT d.delivery_id
        FROM event_deliveries d
        JOIN subscriptions s
            ON s.subscription_id = d.subscription_id
        WHERE d.consumer_id = p_consumer_id
          AND s.active = TRUE
          AND d.delivery_status IN ('pending', 'failed')
          AND (
              d.next_attempt_at IS NULL
              OR d.next_attempt_at <= NOW()
          )
        ORDER BY d.created_at, d.delivery_id
        FOR UPDATE OF d SKIP LOCKED
        LIMIT p_batch_size
    )
    UPDATE event_deliveries d
    SET
        delivery_status = 'processing',
        attempt_count = d.attempt_count + 1,
        first_attempt_at = COALESCE(
            d.first_attempt_at,
            NOW()
        )
    FROM selected
    WHERE d.delivery_id = selected.delivery_id
    RETURNING d.*;
END;
$$;

-- SKIP LOCKED supports concurrent workers without
-- claiming the same delivery record simultaneously.

-- ============================================================
-- 16. DELIVERY ACKNOWLEDGEMENT
-- ============================================================

CREATE OR REPLACE FUNCTION acknowledge_delivery(
    p_delivery_id BIGINT
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    current_status delivery_status;
BEGIN
    SELECT delivery_status
    INTO current_status
    FROM event_deliveries
    WHERE delivery_id = p_delivery_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Delivery % does not exist',
            p_delivery_id;
    END IF;

    IF current_status <> 'processing' THEN
        RAISE EXCEPTION
            'Only processing deliveries can be acknowledged';
    END IF;

    UPDATE event_deliveries
    SET
        delivery_status = 'acknowledged',
        acknowledged_at = NOW(),
        last_error = NULL
    WHERE delivery_id = p_delivery_id;
END;
$$;

-- ============================================================
-- 17. DELIVERY FAILURE AND RETRY POLICY
-- ============================================================

CREATE OR REPLACE FUNCTION fail_delivery(
    p_delivery_id BIGINT,
    p_error TEXT
)
RETURNS delivery_status
LANGUAGE plpgsql
AS $$
DECLARE
    current_attempts INTEGER;
    retry_limit INTEGER;
    retry_delay INTEGER;
    current_consumer BIGINT;
    final_status delivery_status;
BEGIN
    SELECT
        d.attempt_count,
        c.max_retries,
        c.retry_delay_ms,
        d.consumer_id
    INTO
        current_attempts,
        retry_limit,
        retry_delay,
        current_consumer
    FROM event_deliveries d
    JOIN consumers c
        ON c.consumer_id = d.consumer_id
    WHERE d.delivery_id = p_delivery_id
    FOR UPDATE OF d;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Delivery not found';
    END IF;

    IF current_attempts <= retry_limit THEN
        final_status := 'failed';

        UPDATE event_deliveries
        SET
            delivery_status = 'failed',
            last_error = LEFT(p_error, 4000),
            next_attempt_at =
                NOW() +
                (
                    retry_delay *
                    POWER(2, GREATEST(current_attempts - 1, 0))
                ) * INTERVAL '1 millisecond'
        WHERE delivery_id = p_delivery_id;

    ELSE
        final_status := 'dead_lettered';

        UPDATE event_deliveries
        SET
            delivery_status = 'dead_lettered',
            last_error = LEFT(p_error, 4000),
            next_attempt_at = NULL
        WHERE delivery_id = p_delivery_id;

        INSERT INTO dead_letters (
            delivery_id,
            event_id,
            consumer_id,
            failure_reason,
            attempts
        )
        SELECT
            delivery_id,
            event_id,
            consumer_id,
            LEFT(p_error, 4000),
            attempt_count
        FROM event_deliveries
        WHERE delivery_id = p_delivery_id;
    END IF;

    RETURN final_status;
END;
$$;

-- ============================================================
-- 18. DEAD-LETTER RESOLUTION
-- ============================================================

CREATE OR REPLACE FUNCTION resolve_dead_letter(
    p_dead_letter_id BIGINT,
    p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE dead_letters
    SET
        resolved_at = NOW(),
        resolution_note = LEFT(p_note, 2000)
    WHERE dead_letter_id = p_dead_letter_id
      AND resolved_at IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Unresolved dead letter not found';
    END IF;
END;
$$;

-- ============================================================
-- 19. OPERATIONAL VIEWS
-- ============================================================

CREATE VIEW event_delivery_overview AS
SELECT
    e.event_id,
    t.topic_name,
    e.event_type,
    e.aggregate_id,
    p.producer_name,
    e.correlation_id,
    e.status AS event_status,
    d.delivery_id,
    c.consumer_name,
    d.delivery_status,
    d.attempt_count,
    d.last_error,
    d.created_at AS delivery_created_at
FROM events e
JOIN topics t
    ON t.topic_id = e.topic_id
JOIN producers p
    ON p.producer_id = e.producer_id
LEFT JOIN event_deliveries d
    ON d.event_id = e.event_id
LEFT JOIN consumers c
    ON c.consumer_id = d.consumer_id;

CREATE VIEW consumer_performance AS
SELECT
    c.consumer_id,
    c.consumer_name,
    COUNT(d.delivery_id) AS total_deliveries,
    COUNT(*) FILTER (
        WHERE d.delivery_status = 'acknowledged'
    ) AS successful_deliveries,
    COUNT(*) FILTER (
        WHERE d.delivery_status = 'failed'
    ) AS failed_deliveries,
    COUNT(*) FILTER (
        WHERE d.delivery_status = 'dead_lettered'
    ) AS dead_lettered_deliveries,
    COALESCE(SUM(d.attempt_count), 0) AS total_attempts
FROM consumers c
LEFT JOIN event_deliveries d
    ON d.consumer_id = c.consumer_id
GROUP BY
    c.consumer_id,
    c.consumer_name;

CREATE VIEW unresolved_dead_letters AS
SELECT
    dl.dead_letter_id,
    e.event_type,
    e.aggregate_id,
    c.consumer_name,
    dl.failure_reason,
    dl.attempts,
    dl.original_failure_at
FROM dead_letters dl
JOIN events e
    ON e.event_id = dl.event_id
JOIN consumers c
    ON c.consumer_id = dl.consumer_id
WHERE dl.resolved_at IS NULL;

-- ============================================================
-- 20. SEED DATA
-- ============================================================

INSERT INTO producers (
    producer_name,
    service_name
)
VALUES
    ('order-producer', 'order-service'),
    ('payment-producer', 'payment-service');

INSERT INTO topics (
    topic_name,
    description,
    retention_days
)
VALUES
    (
        'order.created',
        'New order creation events',
        90
    ),
    (
        'payment.completed',
        'Successful payment events',
        90
    ),
    (
        'inventory.reserved',
        'Inventory reservation events',
        60
    );

INSERT INTO consumers (
    consumer_name,
    service_name,
    max_retries,
    retry_delay_ms
)
VALUES
    ('inventory-consumer', 'inventory-service', 2, 100),
    ('notification-consumer', 'notification-service', 3, 100),
    ('analytics-consumer', 'analytics-service', 3, 50),
    ('billing-consumer', 'billing-service', 2, 200);

INSERT INTO consumer_groups (
    group_name,
    description
)
VALUES
    (
        'notification-workers',
        'Notification processing worker group'
    );

INSERT INTO consumer_group_members (
    group_id,
    consumer_id
)
SELECT
    g.group_id,
    c.consumer_id
FROM consumer_groups g
JOIN consumers c
    ON c.consumer_name IN (
        'notification-consumer',
        'billing-consumer'
    )
WHERE g.group_name = 'notification-workers';

-- Producer permissions.
INSERT INTO producer_topic_permissions (
    producer_id,
    topic_id
)
SELECT
    p.producer_id,
    t.topic_id
FROM producers p
JOIN topics t
    ON t.topic_name = 'order.created'
WHERE p.producer_name = 'order-producer';

INSERT INTO producer_topic_permissions (
    producer_id,
    topic_id
)
SELECT
    p.producer_id,
    t.topic_id
FROM producers p
JOIN topics t
    ON t.topic_name = 'payment.completed'
WHERE p.producer_name = 'payment-producer';

-- Direct subscriptions.
INSERT INTO subscriptions (
    topic_id,
    consumer_id
)
SELECT
    t.topic_id,
    c.consumer_id
FROM topics t
CROSS JOIN consumers c
WHERE t.topic_name = 'order.created'
  AND c.consumer_name IN (
      'inventory-consumer',
      'analytics-consumer'
  );

-- Group subscription.
INSERT INTO subscriptions (
    topic_id,
    group_id
)
SELECT
    t.topic_id,
    g.group_id
FROM topics t
CROSS JOIN consumer_groups g
WHERE t.topic_name = 'order.created'
  AND g.group_name = 'notification-workers';

-- ============================================================
-- 21. PUBLISH SAMPLE EVENTS
-- ============================================================

INSERT INTO events (
    topic_id,
    producer_id,
    event_type,
    aggregate_type,
    aggregate_id,
    aggregate_sequence,
    correlation_id,
    payload,
    metadata
)
SELECT
    t.topic_id,
    p.producer_id,
    'order.created',
    'order',
    sample.order_id,
    1,
    sample.correlation_id,
    sample.payload,
    '{"environment":"development"}'::jsonb
FROM (
    VALUES
    (
        'ORD-6001',
        gen_random_uuid(),
        '{"customer_id":"CUST-101","amount":12000,"currency":"INR"}'::jsonb
    ),
    (
        'ORD-6002',
        gen_random_uuid(),
        '{"customer_id":"CUST-102","amount":18000,"currency":"INR"}'::jsonb
    ),
    (
        'ORD-6003',
        gen_random_uuid(),
        '{"customer_id":"CUST-103","amount":25000,"currency":"INR"}'::jsonb
    ),
    (
        'ORD-6004',
        gen_random_uuid(),
        '{"customer_id":"CUST-104","amount":150000,"currency":"INR"}'::jsonb
    )
) AS sample(
    order_id,
    correlation_id,
    payload
)
JOIN topics t
    ON t.topic_name = 'order.created'
JOIN producers p
    ON p.producer_name = 'order-producer';

-- ============================================================
-- 22. RETRIEVAL: EVENT HISTORY
-- ============================================================

SELECT
    event_id,
    event_type,
    aggregate_id,
    aggregate_sequence,
    correlation_id,
    payload,
    occurred_at
FROM events
ORDER BY occurred_at, aggregate_id;

-- ============================================================
-- 23. RETRIEVAL: CONSUMER DELIVERIES
-- ============================================================

SELECT
    event_id,
    consumer_id,
    delivery_status,
    attempt_count,
    next_attempt_at
FROM event_deliveries
ORDER BY delivery_id;

-- ============================================================
-- 24. PROCESSING: CLAIM A BATCH
-- ============================================================

BEGIN;

SELECT *
FROM claim_next_deliveries(
    (
        SELECT consumer_id
        FROM consumers
        WHERE consumer_name = 'inventory-consumer'
    ),
    10
);

COMMIT;

-- ============================================================
-- 25. VALIDATION: PRODUCER PERMISSIONS
-- ============================================================

SELECT
    p.producer_name,
    t.topic_name,
    permission.can_publish
FROM producer_topic_permissions permission
JOIN producers p
    ON p.producer_id = permission.producer_id
JOIN topics t
    ON t.topic_id = permission.topic_id
ORDER BY p.producer_name, t.topic_name;

-- ============================================================
-- 26. EVALUATION: CONSUMER PERFORMANCE
-- ============================================================

SELECT *
FROM consumer_performance
ORDER BY consumer_name;

-- ============================================================
-- 27. AGGREGATION: EVENT VOLUME
-- ============================================================

SELECT
    t.topic_name,
    e.event_type,
    COUNT(*) AS total_events,
    COUNT(DISTINCT e.aggregate_id) AS distinct_aggregates
FROM events e
JOIN topics t
    ON t.topic_id = e.topic_id
GROUP BY
    t.topic_name,
    e.event_type
ORDER BY total_events DESC;

-- ============================================================
-- 28. REPORTING: DELIVERY SUCCESS RATES
-- ============================================================

SELECT
    c.consumer_name,
    COUNT(d.delivery_id) AS total_deliveries,
    ROUND(
        100.0 *
        COUNT(*) FILTER (
            WHERE d.delivery_status = 'acknowledged'
        )
        /
        NULLIF(COUNT(d.delivery_id), 0),
        2
    ) AS success_percentage
FROM consumers c
LEFT JOIN event_deliveries d
    ON d.consumer_id = c.consumer_id
GROUP BY c.consumer_name
ORDER BY c.consumer_name;

-- ============================================================
-- 29. FAILURE PROCESSING EXAMPLE
-- ============================================================

-- This transaction demonstrates failure recording and
-- dead-letter creation. It selects one pending delivery
-- for the high-value order and applies the configured policy.

DO $$
DECLARE
    selected_delivery BIGINT;
BEGIN
    SELECT d.delivery_id
    INTO selected_delivery
    FROM event_deliveries d
    JOIN events e
        ON e.event_id = d.event_id
    JOIN consumers c
        ON c.consumer_id = d.consumer_id
    WHERE e.aggregate_id = 'ORD-6004'
      AND c.consumer_name = 'inventory-consumer'
    LIMIT 1;

    IF selected_delivery IS NOT NULL THEN

        UPDATE event_deliveries
        SET
            delivery_status = 'processing',
            attempt_count = 1,
            first_attempt_at = NOW()
        WHERE delivery_id = selected_delivery;

        PERFORM fail_delivery(
            selected_delivery,
            'Inventory reservation limit exceeded'
        );

    END IF;
END;
$$;

-- ============================================================
-- 30. REPORTING: UNRESOLVED DEAD LETTERS
-- ============================================================

SELECT *
FROM unresolved_dead_letters
ORDER BY original_failure_at;

-- ============================================================
-- 31. REPORTING: EVENT CORRELATION
-- ============================================================

SELECT
    correlation_id,
    COUNT(*) AS events_in_flow,
    ARRAY_AGG(
        event_type ORDER BY aggregate_sequence
    ) AS event_sequence,
    MIN(occurred_at) AS first_event,
    MAX(occurred_at) AS last_event
FROM events
GROUP BY correlation_id
ORDER BY first_event;

-- ============================================================
-- 32. PERFORMANCE: QUERY PLAN
-- ============================================================

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    delivery_id,
    event_id,
    consumer_id,
    delivery_status
FROM event_deliveries
WHERE delivery_status IN ('pending', 'failed')
  AND (
      next_attempt_at IS NULL
      OR next_attempt_at <= NOW()
  )
ORDER BY created_at
LIMIT 50;

-- ============================================================
-- 33. EXAMPLE ACKNOWLEDGEMENT
-- ============================================================

-- A real worker calls acknowledge_delivery after successful
-- business processing. This example intentionally does not
-- acknowledge every seeded event automatically.
--
-- Example:
-- SELECT acknowledge_delivery(1);

-- ============================================================
-- 34. FINAL OPERATIONAL REPORT
-- ============================================================

SELECT
    COUNT(*) AS total_events,
    COUNT(*) FILTER (
        WHERE status = 'published'
    ) AS published_events,
    COUNT(*) FILTER (
        WHERE status = 'processed'
    ) AS processed_events,
    COUNT(*) FILTER (
        WHERE status = 'failed'
    ) AS failed_events
FROM events;

COMMIT;
