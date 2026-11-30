-- ============================================================
-- MICROSERVICES: SERVICE BOUNDARIES AND COMMUNICATION
-- PostgreSQL 14+
--
-- Relational architecture simulator.
--
-- Models:
--   Organizations and service ownership
--   Microservices and API contracts
--   Service dependencies
--   Service instances and health
--   Synchronous requests
--   Asynchronous domain events
--   Event delivery and idempotency
--   Orders and distributed transactions
--   Payment and inventory services
--   Saga execution and compensation
--   Retries and circuit-breaker state
--   Distributed tracing
--   Service-level metrics
--
-- The database represents the durable control and audit plane.
-- Actual HTTP transport and broker delivery are performed by
-- application infrastructure, not PostgreSQL itself.
--
-- Run with:
--   psql -U postgres -d postgres -f microservices.sql
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS microservices;

SET search_path TO microservices, public;

-- ============================================================
-- 1. ENUM TYPES
-- ============================================================

CREATE TYPE service_status AS ENUM (
    'HEALTHY',
    'DEGRADED',
    'UNAVAILABLE'
);

CREATE TYPE communication_type AS ENUM (
    'SYNCHRONOUS',
    'ASYNCHRONOUS'
);

CREATE TYPE request_status AS ENUM (
    'PENDING',
    'PROCESSING',
    'SUCCEEDED',
    'FAILED',
    'TIMED_OUT'
);

CREATE TYPE event_status AS ENUM (
    'PENDING',
    'PROCESSING',
    'DELIVERED',
    'FAILED',
    'DEAD_LETTER'
);

CREATE TYPE order_status AS ENUM (
    'PENDING',
    'PAYMENT_AUTHORIZED',
    'INVENTORY_RESERVED',
    'COMPLETED',
    'FAILED',
    'COMPENSATED'
);

CREATE TYPE saga_status AS ENUM (
    'STARTED',
    'RUNNING',
    'COMPLETED',
    'COMPENSATING',
    'COMPENSATED',
    'FAILED'
);

CREATE TYPE circuit_status AS ENUM (
    'CLOSED',
    'OPEN',
    'HALF_OPEN'
);

CREATE TYPE trace_status AS ENUM (
    'SUCCESS',
    'ERROR',
    'IN_PROGRESS'
);

-- ============================================================
-- 2. ORGANIZATIONAL OWNERSHIP
-- ============================================================

CREATE TABLE teams (
    team_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    team_name VARCHAR(100) NOT NULL UNIQUE,
    contact_email VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_team_email
        CHECK (position('@' IN contact_email) > 1)
);

-- ============================================================
-- 3. MICROSERVICE REGISTRY
-- ============================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_name VARCHAR(100) NOT NULL UNIQUE,

    service_version VARCHAR(30) NOT NULL,

    bounded_context VARCHAR(100) NOT NULL,

    description TEXT NOT NULL,

    owner_team_id BIGINT NOT NULL
        REFERENCES teams(team_id),

    status service_status NOT NULL DEFAULT 'HEALTHY',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_version
        CHECK (service_version ~ '^v[0-9]+$'),

    CONSTRAINT valid_service_name
        CHECK (service_name ~ '^[a-z][a-z0-9-]*$')
);

CREATE INDEX idx_services_status
    ON services(status);

CREATE INDEX idx_services_owner
    ON services(owner_team_id);

-- ============================================================
-- 4. SERVICE API CONTRACTS
-- ============================================================

CREATE TABLE api_contracts (
    contract_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id)
        ON DELETE CASCADE,

    contract_name VARCHAR(150) NOT NULL,

    api_version VARCHAR(30) NOT NULL,

    endpoint VARCHAR(255) NOT NULL,

    http_method VARCHAR(10) NOT NULL,

    request_schema JSONB NOT NULL,

    response_schema JSONB NOT NULL,

    timeout_ms INTEGER NOT NULL DEFAULT 2000,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_service_contract
        UNIQUE(service_id, contract_name, api_version),

    CONSTRAINT valid_contract_method
        CHECK (
            http_method IN (
                'GET', 'POST', 'PUT',
                'PATCH', 'DELETE'
            )
        ),

    CONSTRAINT valid_contract_endpoint
        CHECK (endpoint LIKE '/%'),

    CONSTRAINT valid_contract_timeout
        CHECK (timeout_ms BETWEEN 1 AND 120000),

    CONSTRAINT valid_request_schema
        CHECK (jsonb_typeof(request_schema) = 'object'),

    CONSTRAINT valid_response_schema
        CHECK (jsonb_typeof(response_schema) = 'object')
);

CREATE INDEX idx_api_contracts_active
    ON api_contracts(service_id, is_active);

-- ============================================================
-- 5. SERVICE DEPENDENCIES
-- ============================================================

CREATE TABLE service_dependencies (
    dependency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    provider_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    communication communication_type NOT NULL,

    is_mandatory BOOLEAN NOT NULL DEFAULT TRUE,

    description TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT no_self_dependency
        CHECK (consumer_service_id <> provider_service_id),

    CONSTRAINT unique_dependency
        UNIQUE(
            consumer_service_id,
            provider_service_id,
            communication
        )
);

CREATE INDEX idx_dependencies_provider
    ON service_dependencies(provider_service_id);

CREATE INDEX idx_dependencies_consumer
    ON service_dependencies(consumer_service_id);

-- ============================================================
-- 6. SERVICE INSTANCES
-- ============================================================

CREATE TABLE service_instances (
    instance_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id)
        ON DELETE CASCADE,

    instance_name VARCHAR(150) NOT NULL UNIQUE,

    host_name VARCHAR(255) NOT NULL,

    port INTEGER NOT NULL,

    status service_status NOT NULL DEFAULT 'HEALTHY',

    last_health_check TIMESTAMPTZ,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_port
        CHECK (port BETWEEN 1 AND 65535)
);

CREATE INDEX idx_service_instances_discovery
    ON service_instances(service_id, status);

-- ============================================================
-- 7. DISTRIBUTED REQUEST RECORDS
-- ============================================================

CREATE TABLE service_requests (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    correlation_id UUID NOT NULL,

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    provider_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    contract_id BIGINT
        REFERENCES api_contracts(contract_id),

    communication communication_type NOT NULL,

    idempotency_key VARCHAR(200),

    request_payload JSONB NOT NULL DEFAULT '{}'::jsonb,

    response_payload JSONB,

    status request_status NOT NULL DEFAULT 'PENDING',

    attempt_count INTEGER NOT NULL DEFAULT 0,

    latency_ms NUMERIC(12, 3),

    error_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_attempt_count
        CHECK (attempt_count >= 0),

    CONSTRAINT valid_request_latency
        CHECK (latency_ms IS NULL OR latency_ms >= 0),

    CONSTRAINT no_request_self_call
        CHECK (consumer_service_id <> provider_service_id)
);

CREATE UNIQUE INDEX uq_request_idempotency
    ON service_requests(
        consumer_service_id,
        idempotency_key
    )
    WHERE idempotency_key IS NOT NULL;

CREATE INDEX idx_requests_correlation
    ON service_requests(correlation_id);

CREATE INDEX idx_requests_provider_status
    ON service_requests(provider_service_id, status);

CREATE INDEX idx_requests_created
    ON service_requests(created_at DESC);

-- ============================================================
-- 8. DOMAIN EVENTS
-- ============================================================

CREATE TABLE domain_events (
    event_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    event_type VARCHAR(120) NOT NULL,

    aggregate_type VARCHAR(100) NOT NULL,

    aggregate_id VARCHAR(150) NOT NULL,

    producer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    correlation_id UUID NOT NULL,

    payload JSONB NOT NULL,

    status event_status NOT NULL DEFAULT 'PENDING',

    retry_count INTEGER NOT NULL DEFAULT 0,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    published_at TIMESTAMPTZ,

    CONSTRAINT valid_event_retry
        CHECK (retry_count >= 0),

    CONSTRAINT valid_event_payload
        CHECK (jsonb_typeof(payload) = 'object')
);

CREATE INDEX idx_events_pending
    ON domain_events(created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_events_aggregate
    ON domain_events(aggregate_type, aggregate_id);

CREATE INDEX idx_events_correlation
    ON domain_events(correlation_id);

CREATE INDEX idx_events_type
    ON domain_events(event_type, created_at DESC);

-- ============================================================
-- 9. EVENT SUBSCRIPTIONS
-- ============================================================

CREATE TABLE event_subscriptions (
    subscription_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    event_type VARCHAR(120) NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(consumer_service_id, event_type)
);

-- ============================================================
-- 10. EVENT DELIVERY AND IDEMPOTENCY
-- ============================================================

CREATE TABLE event_deliveries (
    delivery_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id UUID NOT NULL
        REFERENCES domain_events(event_id),

    subscription_id BIGINT NOT NULL
        REFERENCES event_subscriptions(subscription_id),

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    status event_status NOT NULL DEFAULT 'PENDING',

    attempt_count INTEGER NOT NULL DEFAULT 0,

    error_message TEXT,

    delivered_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_event_consumer
        UNIQUE(event_id, consumer_service_id),

    CONSTRAINT valid_delivery_attempts
        CHECK (attempt_count >= 0)
);

CREATE INDEX idx_deliveries_pending
    ON event_deliveries(created_at)
    WHERE status = 'PENDING';

CREATE TABLE processed_events (
    event_id UUID NOT NULL
        REFERENCES domain_events(event_id),

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    result JSONB NOT NULL DEFAULT '{}'::jsonb,

    PRIMARY KEY(event_id, consumer_service_id)
);

-- ============================================================
-- 11. ORDERS
-- ============================================================

CREATE TABLE orders (
    order_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    customer_reference VARCHAR(100) NOT NULL,

    product_code VARCHAR(50) NOT NULL,

    quantity INTEGER NOT NULL,

    amount NUMERIC(14, 2) NOT NULL,

    status order_status NOT NULL DEFAULT 'PENDING',

    correlation_id UUID NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_order_quantity
        CHECK (quantity > 0),

    CONSTRAINT valid_order_amount
        CHECK (amount > 0 AND amount <= 100000),

    CONSTRAINT valid_product_code
        CHECK (product_code ~ '^[A-Z0-9_-]+$')
);

CREATE INDEX idx_orders_status
    ON orders(status, created_at DESC);

CREATE INDEX idx_orders_correlation
    ON orders(correlation_id);

-- ============================================================
-- 12. PAYMENT SERVICE DATA
-- ============================================================

CREATE TABLE payments (
    payment_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    order_id UUID NOT NULL UNIQUE
        REFERENCES orders(order_id),

    transaction_reference VARCHAR(150) NOT NULL UNIQUE,

    amount NUMERIC(14, 2) NOT NULL,

    authorized BOOLEAN NOT NULL DEFAULT FALSE,

    refunded BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_payment_amount
        CHECK (amount > 0)
);

CREATE INDEX idx_payments_order
    ON payments(order_id);

-- ============================================================
-- 13. INVENTORY SERVICE DATA
-- ============================================================

CREATE TABLE inventory (
    product_code VARCHAR(50) PRIMARY KEY,

    available_quantity INTEGER NOT NULL,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT nonnegative_stock
        CHECK (available_quantity >= 0)
);

CREATE TABLE inventory_reservations (
    reservation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_id UUID NOT NULL UNIQUE
        REFERENCES orders(order_id),

    product_code VARCHAR(50) NOT NULL
        REFERENCES inventory(product_code),

    quantity INTEGER NOT NULL,

    is_released BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_reservation_quantity
        CHECK (quantity > 0)
);

CREATE INDEX idx_inventory_reservations_product
    ON inventory_reservations(product_code);

-- ============================================================
-- 14. SAGA EXECUTION
-- ============================================================

CREATE TABLE sagas (
    saga_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    order_id UUID NOT NULL UNIQUE
        REFERENCES orders(order_id),

    status saga_status NOT NULL DEFAULT 'STARTED',

    current_step INTEGER NOT NULL DEFAULT 0,

    correlation_id UUID NOT NULL,

    error_message TEXT,

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_saga_step
        CHECK (current_step >= 0)
);

CREATE TABLE saga_steps (
    step_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    saga_id UUID NOT NULL
        REFERENCES sagas(saga_id)
        ON DELETE CASCADE,

    step_number INTEGER NOT NULL,

    action_name VARCHAR(120) NOT NULL,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    is_compensation BOOLEAN NOT NULL DEFAULT FALSE,

    is_completed BOOLEAN NOT NULL DEFAULT FALSE,

    executed_at TIMESTAMPTZ,

    error_message TEXT,

    UNIQUE(saga_id, step_number, is_compensation)
);

CREATE INDEX idx_saga_status
    ON sagas(status, started_at);

-- ============================================================
-- 15. CIRCUIT BREAKER STATE
-- ============================================================

CREATE TABLE circuit_breakers (
    circuit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    provider_service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    state circuit_status NOT NULL DEFAULT 'CLOSED',

    failure_count INTEGER NOT NULL DEFAULT 0,

    failure_threshold INTEGER NOT NULL DEFAULT 3,

    recovery_timeout_seconds INTEGER NOT NULL DEFAULT 30,

    opened_at TIMESTAMPTZ,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(consumer_service_id, provider_service_id),

    CHECK (failure_count >= 0),
    CHECK (failure_threshold > 0),
    CHECK (recovery_timeout_seconds > 0)
);

-- ============================================================
-- 16. DISTRIBUTED TRACING
-- ============================================================

CREATE TABLE trace_spans (
    span_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    trace_id UUID NOT NULL,

    parent_span_id UUID
        REFERENCES trace_spans(span_id),

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    operation_name VARCHAR(150) NOT NULL,

    status trace_status NOT NULL DEFAULT 'IN_PROGRESS',

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    ended_at TIMESTAMPTZ,

    attributes JSONB NOT NULL DEFAULT '{}'::jsonb,

    error_message TEXT,

    CONSTRAINT valid_span_duration
        CHECK (
            ended_at IS NULL OR ended_at >= started_at
        )
);

CREATE INDEX idx_trace_lookup
    ON trace_spans(trace_id, started_at);

CREATE INDEX idx_trace_service
    ON trace_spans(service_id, started_at DESC);

-- ============================================================
-- 17. SERVICE METRICS
-- ============================================================

CREATE TABLE service_metrics (
    metric_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    request_count BIGINT NOT NULL DEFAULT 0,

    success_count BIGINT NOT NULL DEFAULT 0,

    failure_count BIGINT NOT NULL DEFAULT 0,

    average_latency_ms NUMERIC(12, 3) NOT NULL DEFAULT 0,

    CONSTRAINT valid_metrics
        CHECK (
            request_count >= 0
            AND success_count >= 0
            AND failure_count >= 0
            AND success_count + failure_count <= request_count
            AND average_latency_ms >= 0
        )
);

CREATE INDEX idx_metrics_service_time
    ON service_metrics(service_id, recorded_at DESC);

-- ============================================================
-- 18. AUDIT LOG
-- ============================================================

CREATE TABLE service_audit_log (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT
        REFERENCES services(service_id),

    action VARCHAR(100) NOT NULL,

    entity_type VARCHAR(100) NOT NULL,

    entity_reference VARCHAR(150),

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 19. TIMESTAMP MAINTENANCE FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_orders_updated
BEFORE UPDATE ON orders
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

-- ============================================================
-- 20. ORDER STATUS TRANSITION VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_order_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'PENDING'
       AND NEW.status IN (
           'PAYMENT_AUTHORIZED',
           'FAILED'
       ) THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'PAYMENT_AUTHORIZED'
       AND NEW.status IN (
           'INVENTORY_RESERVED',
           'FAILED'
       ) THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'INVENTORY_RESERVED'
       AND NEW.status IN (
           'COMPLETED',
           'FAILED'
       ) THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'FAILED'
       AND NEW.status = 'COMPENSATED' THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION
        'Invalid order transition: % -> %',
        OLD.status,
        NEW.status;
END;
$$;

CREATE TRIGGER trg_validate_order_transition
BEFORE UPDATE OF status ON orders
FOR EACH ROW
EXECUTE FUNCTION validate_order_transition();

-- ============================================================
-- 21. EVENT CREATION USING TRANSACTIONAL OUTBOX
-- ============================================================

CREATE OR REPLACE FUNCTION record_order_event()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_type VARCHAR(120);
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_event_type := 'order.created';

    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        v_event_type := 'order.' || lower(NEW.status::TEXT);

    ELSE
        RETURN NEW;
    END IF;

    INSERT INTO domain_events (
        event_type,
        aggregate_type,
        aggregate_id,
        producer_service_id,
        correlation_id,
        payload
    )
    SELECT
        v_event_type,
        'ORDER',
        NEW.order_id::TEXT,
        service_id,
        NEW.correlation_id,
        jsonb_build_object(
            'order_id', NEW.order_id,
            'product_code', NEW.product_code,
            'quantity', NEW.quantity,
            'amount', NEW.amount,
            'status', NEW.status
        )
    FROM services
    WHERE service_name = 'order';

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_order_outbox
AFTER INSERT OR UPDATE OF status ON orders
FOR EACH ROW
EXECUTE FUNCTION record_order_event();

-- ============================================================
-- 22. INVENTORY RESERVATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION reserve_inventory(
    p_order_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_product VARCHAR(50);
    v_quantity INTEGER;
    v_available INTEGER;
BEGIN
    SELECT product_code, quantity
    INTO v_product, v_quantity
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist: %', p_order_id;
    END IF;

    -- Idempotency: repeated execution must not reserve stock twice.
    IF EXISTS (
        SELECT 1
        FROM inventory_reservations
        WHERE order_id = p_order_id
    ) THEN
        RETURN TRUE;
    END IF;

    SELECT available_quantity
    INTO v_available
    FROM inventory
    WHERE product_code = v_product
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown product: %', v_product;
    END IF;

    IF v_available < v_quantity THEN
        RETURN FALSE;
    END IF;

    UPDATE inventory
    SET available_quantity =
        available_quantity - v_quantity
    WHERE product_code = v_product;

    INSERT INTO inventory_reservations (
        order_id,
        product_code,
        quantity
    )
    VALUES (
        p_order_id,
        v_product,
        v_quantity
    );

    UPDATE orders
    SET status = 'INVENTORY_RESERVED'
    WHERE order_id = p_order_id
      AND status = 'PAYMENT_AUTHORIZED';

    RETURN TRUE;
END;
$$;

-- ============================================================
-- 23. INVENTORY COMPENSATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION release_inventory(
    p_order_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_product VARCHAR(50);
    v_quantity INTEGER;
BEGIN
    UPDATE inventory_reservations
    SET is_released = TRUE
    WHERE order_id = p_order_id
      AND is_released = FALSE
    RETURNING product_code, quantity
    INTO v_product, v_quantity;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    UPDATE inventory
    SET available_quantity =
        available_quantity + v_quantity
    WHERE product_code = v_product;

    RETURN TRUE;
END;
$$;

-- ============================================================
-- 24. EVENT DELIVERY CLAIM
-- ============================================================

CREATE OR REPLACE FUNCTION claim_pending_events(
    p_limit INTEGER DEFAULT 20
)
RETURNS TABLE (
    claimed_event_id UUID,
    claimed_event_type VARCHAR(120),
    claimed_payload JSONB
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_limit <= 0 OR p_limit > 1000 THEN
        RAISE EXCEPTION 'Invalid event batch size';
    END IF;

    RETURN QUERY
    WITH candidates AS (
        SELECT e.event_id
        FROM domain_events e
        WHERE e.status = 'PENDING'
        ORDER BY e.created_at
        FOR UPDATE SKIP LOCKED
        LIMIT p_limit
    ),
    claimed AS (
        UPDATE domain_events e
        SET status = 'PROCESSING'
        FROM candidates c
        WHERE e.event_id = c.event_id
        RETURNING e.event_id, e.event_type, e.payload
    )
    SELECT
        claimed.event_id,
        claimed.event_type,
        claimed.payload
    FROM claimed;
END;
$$;

-- ============================================================
-- 25. IDEMPOTENT EVENT PROCESSING
-- ============================================================

CREATE OR REPLACE FUNCTION record_event_processing(
    p_event_id UUID,
    p_consumer_service_id BIGINT,
    p_result JSONB DEFAULT '{}'::jsonb
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_inserted INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM domain_events
        WHERE event_id = p_event_id
    ) THEN
        RAISE EXCEPTION 'Unknown event: %', p_event_id;
    END IF;

    INSERT INTO processed_events (
        event_id,
        consumer_service_id,
        result
    )
    VALUES (
        p_event_id,
        p_consumer_service_id,
        p_result
    )
    ON CONFLICT (event_id, consumer_service_id)
    DO NOTHING;

    GET DIAGNOSTICS v_inserted = ROW_COUNT;

    RETURN v_inserted = 1;
END;
$$;

-- ============================================================
-- 26. SERVICE HEALTH VIEW
-- ============================================================

CREATE OR REPLACE VIEW service_health AS
SELECT
    s.service_id,
    s.service_name,
    s.service_version,
    s.bounded_context,
    t.team_name AS owner_team,
    s.status AS service_status,
    COUNT(i.instance_id) AS total_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'HEALTHY'
    ) AS healthy_instances
FROM services s
JOIN teams t
    ON t.team_id = s.owner_team_id
LEFT JOIN service_instances i
    ON i.service_id = s.service_id
GROUP BY
    s.service_id,
    s.service_name,
    s.service_version,
    s.bounded_context,
    t.team_name,
    s.status;

-- ============================================================
-- 27. SERVICE COMMUNICATION REPORT
-- ============================================================

CREATE OR REPLACE VIEW service_communication_report AS
SELECT
    consumer.service_name AS consumer,
    provider.service_name AS provider,
    d.communication,
    d.is_mandatory,
    d.description
FROM service_dependencies d
JOIN services consumer
    ON consumer.service_id = d.consumer_service_id
JOIN services provider
    ON provider.service_id = d.provider_service_id;

-- ============================================================
-- 28. REQUEST PERFORMANCE REPORT
-- ============================================================

CREATE OR REPLACE VIEW request_performance_report AS
SELECT
    s.service_name,
    r.status,
    COUNT(*) AS request_count,
    ROUND(
        AVG(r.latency_ms),
        2
    ) AS average_latency_ms,
    MAX(r.latency_ms) AS maximum_latency_ms
FROM service_requests r
JOIN services s
    ON s.service_id = r.provider_service_id
GROUP BY
    s.service_name,
    r.status;

-- ============================================================
-- 29. SAGA ELIGIBILITY VIEW
-- ============================================================

CREATE OR REPLACE VIEW order_workflow_report AS
SELECT
    o.order_id,
    o.customer_reference,
    o.product_code,
    o.quantity,
    o.amount,
    o.status AS order_status,
    s.saga_id,
    s.status AS saga_status,
    p.authorized AS payment_authorized,
    p.refunded AS payment_refunded,
    ir.is_released AS inventory_released,
    ir.quantity AS reserved_quantity
FROM orders o
LEFT JOIN sagas s
    ON s.order_id = o.order_id
LEFT JOIN payments p
    ON p.order_id = o.order_id
LEFT JOIN inventory_reservations ir
    ON ir.order_id = o.order_id;

-- ============================================================
-- 30. SEED ORGANIZATIONAL DATA
-- ============================================================

INSERT INTO teams (
    team_name,
    contact_email
)
VALUES
    ('Order Engineering', 'orders@example.com'),
    ('Payment Engineering', 'payments@example.com'),
    ('Inventory Engineering', 'inventory@example.com'),
    ('Notification Engineering', 'notifications@example.com');

-- ============================================================
-- 31. SEED MICROSERVICES
-- ============================================================

INSERT INTO services (
    service_name,
    service_version,
    bounded_context,
    description,
    owner_team_id
)
SELECT
    data.service_name,
    'v1',
    data.bounded_context,
    data.description,
    t.team_id
FROM (
    VALUES
        (
            'order',
            'Order Management',
            'Owns customer orders and order lifecycle',
            'Order Engineering'
        ),
        (
            'payment',
            'Payment Processing',
            'Owns authorization and refunds',
            'Payment Engineering'
        ),
        (
            'inventory',
            'Inventory Management',
            'Owns product availability and reservations',
            'Inventory Engineering'
        ),
        (
            'notification',
            'Customer Communication',
            'Consumes business events and sends notifications',
            'Notification Engineering'
        )
) AS data(
    service_name,
    bounded_context,
    description,
    team_name
)
JOIN teams t
    ON t.team_name = data.team_name;

-- ============================================================
-- 32. SEED API CONTRACTS
-- ============================================================

INSERT INTO api_contracts (
    service_id,
    contract_name,
    api_version,
    endpoint,
    http_method,
    request_schema,
    response_schema,
    timeout_ms
)
SELECT
    s.service_id,
    c.contract_name,
    'v1',
    c.endpoint,
    c.method,
    c.request_schema,
    c.response_schema,
    c.timeout_ms
FROM (
    VALUES
    (
        'order',
        'Create Order',
        '/api/v1/orders',
        'POST',
        '{"product_code":"string","quantity":"integer","amount":"number"}'::jsonb,
        '{"order_id":"uuid","status":"string"}'::jsonb,
        2000
    ),
    (
        'payment',
        'Authorize Payment',
        '/api/v1/payments',
        'POST',
        '{"order_id":"uuid","amount":"number"}'::jsonb,
        '{"authorized":"boolean","transaction_reference":"string"}'::jsonb,
        1500
    ),
    (
        'inventory',
        'Reserve Inventory',
        '/api/v1/reservations',
        'POST',
        '{"order_id":"uuid","product_code":"string","quantity":"integer"}'::jsonb,
        '{"reserved":"boolean","remaining_quantity":"integer"}'::jsonb,
        1500
    )
) AS c(
    service_name,
    contract_name,
    endpoint,
    method,
    request_schema,
    response_schema,
    timeout_ms
)
JOIN services s
    ON s.service_name = c.service_name;

-- ============================================================
-- 33. SEED SERVICE DEPENDENCIES
-- ============================================================

INSERT INTO service_dependencies (
    consumer_service_id,
    provider_service_id,
    communication,
    is_mandatory,
    description
)
SELECT
    consumer.service_id,
    provider.service_id,
    d.communication::communication_type,
    d.mandatory,
    d.description
FROM (
    VALUES
    (
        'order',
        'payment',
        'SYNCHRONOUS',
        TRUE,
        'Payment authorization during order processing'
    ),
    (
        'order',
        'inventory',
        'SYNCHRONOUS',
        TRUE,
        'Inventory reservation during order processing'
    ),
    (
        'notification',
        'order',
        'ASYNCHRONOUS',
        FALSE,
        'Consumes order lifecycle events'
    )
) AS d(
    consumer_name,
    provider_name,
    communication,
    mandatory,
    description
)
JOIN services consumer
    ON consumer.service_name = d.consumer_name
JOIN services provider
    ON provider.service_name = d.provider_name;

-- ============================================================
-- 34. SEED SERVICE INSTANCES
-- ============================================================

INSERT INTO service_instances (
    service_id,
    instance_name,
    host_name,
    port,
    status,
    last_health_check
)
SELECT
    service_id,
    service_name || '-instance-01',
    '127.0.0.1',
    CASE service_name
        WHEN 'order' THEN 8001
        WHEN 'payment' THEN 8002
        WHEN 'inventory' THEN 8003
        WHEN 'notification' THEN 8004
    END,
    'HEALTHY',
    NOW()
FROM services;

-- ============================================================
-- 35. SEED INVENTORY
-- ============================================================

INSERT INTO inventory (
    product_code,
    available_quantity
)
VALUES
    ('LAPTOP', 10),
    ('PHONE', 20),
    ('TABLET', 5);

-- ============================================================
-- 36. SEED ORDERS
-- ============================================================

INSERT INTO orders (
    order_id,
    customer_reference,
    product_code,
    quantity,
    amount,
    status,
    correlation_id
)
VALUES
(
    '10000000-0000-0000-0000-000000000001',
    'CUSTOMER-001',
    'LAPTOP',
    2,
    75000,
    'PENDING',
    '20000000-0000-0000-0000-000000000001'
),
(
    '10000000-0000-0000-0000-000000000002',
    'CUSTOMER-002',
    'TABLET',
    50,
    5000,
    'PENDING',
    '20000000-0000-0000-0000-000000000002'
),
(
    '10000000-0000-0000-0000-000000000003',
    'CUSTOMER-003',
    'PHONE',
    1,
    15000,
    'PENDING',
    '20000000-0000-0000-0000-000000000003'
);

-- ============================================================
-- 37. SEED CIRCUIT BREAKERS
-- ============================================================

INSERT INTO circuit_breakers (
    consumer_service_id,
    provider_service_id,
    state,
    failure_threshold,
    recovery_timeout_seconds
)
SELECT
    consumer.service_id,
    provider.service_id,
    'CLOSED',
    3,
    30
FROM (
    VALUES
        ('order', 'payment'),
        ('order', 'inventory')
) AS d(consumer_name, provider_name)
JOIN services consumer
    ON consumer.service_name = d.consumer_name
JOIN services provider
    ON provider.service_name = d.provider_name;

-- ============================================================
-- 38. SEED SAGA
-- ============================================================

INSERT INTO sagas (
    saga_id,
    order_id,
    status,
    current_step,
    correlation_id
)
SELECT
    '30000000-0000-0000-0000-000000000001',
    order_id,
    'STARTED',
    0,
    correlation_id
FROM orders
WHERE customer_reference = 'CUSTOMER-001';

INSERT INTO saga_steps (
    saga_id,
    step_number,
    action_name,
    service_id,
    is_compensation
)
SELECT
    s.saga_id,
    steps.step_number,
    steps.action_name,
    service.service_id,
    steps.compensation
FROM sagas s
CROSS JOIN (
    VALUES
        (1, 'AUTHORIZE_PAYMENT', 'payment', FALSE),
        (2, 'RESERVE_INVENTORY', 'inventory', FALSE),
        (3, 'RELEASE_INVENTORY', 'inventory', TRUE),
        (4, 'REFUND_PAYMENT', 'payment', TRUE)
) AS steps(
    step_number,
    action_name,
    service_name,
    compensation
)
JOIN services service
    ON service.service_name = steps.service_name
WHERE s.order_id = (
    SELECT order_id
    FROM orders
    WHERE customer_reference = 'CUSTOMER-001'
);

-- ============================================================
-- 39. PROCESS A SUCCESSFUL ORDER
-- ============================================================

DO $$
DECLARE
    v_order_id UUID;
    v_amount NUMERIC(14, 2);
    v_saga_id UUID;
BEGIN
    SELECT order_id, amount
    INTO v_order_id, v_amount
    FROM orders
    WHERE customer_reference = 'CUSTOMER-001';

    SELECT saga_id
    INTO v_saga_id
    FROM sagas
    WHERE order_id = v_order_id;

    -- Payment and inventory operations share this local
    -- database transaction for demonstration purposes.
    -- In production, separate services use a Saga and outbox.
    INSERT INTO payments (
        order_id,
        transaction_reference,
        amount,
        authorized
    )
    VALUES (
        v_order_id,
        'PAY-' || v_order_id::TEXT,
        v_amount,
        TRUE
    )
    ON CONFLICT (order_id) DO NOTHING;

    UPDATE orders
    SET status = 'PAYMENT_AUTHORIZED'
    WHERE order_id = v_order_id;

    UPDATE sagas
    SET status = 'RUNNING',
        current_step = 1
    WHERE saga_id = v_saga_id;

    IF reserve_inventory(v_order_id) THEN

        UPDATE orders
        SET status = 'COMPLETED'
        WHERE order_id = v_order_id;

        UPDATE sagas
        SET status = 'COMPLETED',
            current_step = 2,
            completed_at = NOW()
        WHERE saga_id = v_saga_id;

        UPDATE saga_steps
        SET is_completed = TRUE,
            executed_at = NOW()
        WHERE saga_id = v_saga_id
          AND step_number IN (1, 2)
          AND is_compensation = FALSE;

    ELSE
        UPDATE payments
        SET refunded = TRUE
        WHERE order_id = v_order_id;

        UPDATE orders
        SET status = 'FAILED'
        WHERE order_id = v_order_id;

        UPDATE sagas
        SET status = 'COMPENSATED',
            completed_at = NOW(),
            error_message = 'Inventory unavailable'
        WHERE saga_id = v_saga_id;
    END IF;
END;
$$;

-- ============================================================
-- 40. PROCESS A FAILED ORDER WITH COMPENSATION
-- ============================================================

DO $$
DECLARE
    v_order_id UUID;
BEGIN
    SELECT order_id
    INTO v_order_id
    FROM orders
    WHERE customer_reference = 'CUSTOMER-002';

    INSERT INTO payments (
        order_id,
        transaction_reference,
        amount,
        authorized
    )
    SELECT
        order_id,
        'PAY-' || order_id::TEXT,
        amount,
        TRUE
    FROM orders
    WHERE order_id = v_order_id
    ON CONFLICT (order_id) DO NOTHING;

    UPDATE orders
    SET status = 'PAYMENT_AUTHORIZED'
    WHERE order_id = v_order_id;

    -- The requested quantity exceeds available inventory.
    IF NOT reserve_inventory(v_order_id) THEN

        UPDATE payments
        SET refunded = TRUE
        WHERE order_id = v_order_id;

        UPDATE orders
        SET status = 'FAILED'
        WHERE order_id = v_order_id;

        INSERT INTO service_audit_log (
            service_id,
            action,
            entity_type,
            entity_reference,
            details
        )
        SELECT
            service_id,
            'PAYMENT_COMPENSATED',
            'ORDER',
            v_order_id::TEXT,
            jsonb_build_object(
                'reason',
                'Insufficient inventory',
                'compensation',
                'Refund'
            )
        FROM services
        WHERE service_name = 'payment';
    END IF;
END;
$$;

-- ============================================================
-- 41. ASYNCHRONOUS EVENT SUBSCRIPTIONS
-- ============================================================

INSERT INTO event_subscriptions (
    consumer_service_id,
    event_type
)
SELECT
    s.service_id,
    event_type
FROM services s
CROSS JOIN (
    VALUES
        ('order.created'),
        ('order.completed'),
        ('order.failed')
) AS events(event_type)
WHERE s.service_name = 'notification';

-- ============================================================
-- 42. CREATE EVENT DELIVERY RECORDS
-- ============================================================

INSERT INTO event_deliveries (
    event_id,
    subscription_id,
    consumer_service_id,
    status
)
SELECT
    e.event_id,
    subscription.subscription_id,
    subscription.consumer_service_id,
    'PENDING'
FROM domain_events e
JOIN event_subscriptions subscription
    ON subscription.event_type = e.event_type
WHERE subscription.is_active = TRUE
ON CONFLICT (event_id, consumer_service_id)
DO NOTHING;

-- ============================================================
-- 43. DISTRIBUTED TRACE EXAMPLE
-- ============================================================

DO $$
DECLARE
    v_trace_id UUID :=
        '40000000-0000-0000-0000-000000000001';

    v_root_span UUID;
BEGIN
    INSERT INTO trace_spans (
        trace_id,
        service_id,
        operation_name,
        status,
        attributes
    )
    SELECT
        v_trace_id,
        service_id,
        'create_order',
        'SUCCESS',
        '{"component":"api"}'::jsonb
    FROM services
    WHERE service_name = 'order'
    RETURNING span_id INTO v_root_span;

    INSERT INTO trace_spans (
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        status,
        attributes
    )
    SELECT
        v_trace_id,
        v_root_span,
        service_id,
        'authorize_payment',
        'SUCCESS',
        '{"protocol":"HTTP"}'::jsonb
    FROM services
    WHERE service_name = 'payment';

    INSERT INTO trace_spans (
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        status,
        attributes
    )
    SELECT
        v_trace_id,
        v_root_span,
        service_id,
        'reserve_inventory',
        'SUCCESS',
        '{"protocol":"HTTP"}'::jsonb
    FROM services
    WHERE service_name = 'inventory';
END;
$$;

-- ============================================================
-- 44. IDEMPOTENCY DEMONSTRATION
-- ============================================================

DO $$
DECLARE
    v_event_id UUID;
    v_consumer_id BIGINT;
    v_first BOOLEAN;
    v_second BOOLEAN;
BEGIN
    SELECT event_id
    INTO v_event_id
    FROM domain_events
    ORDER BY created_at
    LIMIT 1;

    SELECT service_id
    INTO v_consumer_id
    FROM services
    WHERE service_name = 'notification';

    IF v_event_id IS NOT NULL THEN

        v_first := record_event_processing(
            v_event_id,
            v_consumer_id,
            '{"notification":"sent"}'::jsonb
        );

        v_second := record_event_processing(
            v_event_id,
            v_consumer_id,
            '{"notification":"duplicate"}'::jsonb
        );

        RAISE NOTICE
            'First delivery accepted: %, duplicate accepted: %',
            v_first,
            v_second;

        IF v_first <> TRUE OR v_second <> FALSE THEN
            RAISE EXCEPTION 'Idempotency test failed';
        END IF;
    END IF;
END;
$$;

-- ============================================================
-- 45. VALIDATION QUERIES
-- ============================================================

-- A. Service contracts without healthy instances.

SELECT
    s.service_name,
    COUNT(i.instance_id) AS total_instances,
    COUNT(i.instance_id) FILTER (
        WHERE i.status = 'HEALTHY'
    ) AS healthy_instances
FROM services s
LEFT JOIN service_instances i
    ON i.service_id = s.service_id
GROUP BY s.service_id, s.service_name
ORDER BY s.service_name;

-- B. Dependency graph.

SELECT *
FROM service_communication_report
ORDER BY consumer, provider;

-- C. Orders that failed and were compensated.

SELECT
    order_id,
    customer_reference,
    status,
    amount
FROM orders
WHERE status IN ('FAILED', 'COMPENSATED');

-- D. Orders without payment authorization.

SELECT
    o.order_id,
    o.status,
    p.authorized
FROM orders o
LEFT JOIN payments p
    ON p.order_id = o.order_id
WHERE o.status = 'COMPLETED'
  AND COALESCE(p.authorized, FALSE) = FALSE;

-- E. Inventory integrity.

SELECT
    i.product_code,
    i.available_quantity,
    COALESCE(
        SUM(r.quantity) FILTER (
            WHERE r.is_released = FALSE
        ),
        0
    ) AS active_reserved_quantity
FROM inventory i
LEFT JOIN inventory_reservations r
    ON r.product_code = i.product_code
GROUP BY
    i.product_code,
    i.available_quantity;

-- ============================================================
-- 46. AGGREGATION AND PERFORMANCE REPORTS
-- ============================================================

-- Request success and failure distribution.

SELECT
    provider.service_name,
    r.status,
    COUNT(*) AS total_requests,
    ROUND(AVG(r.latency_ms), 2) AS average_latency_ms
FROM service_requests r
JOIN services provider
    ON provider.service_id = r.provider_service_id
GROUP BY provider.service_name, r.status
ORDER BY provider.service_name, r.status;

-- Domain event volume.

SELECT
    event_type,
    status,
    COUNT(*) AS event_count
FROM domain_events
GROUP BY event_type, status
ORDER BY event_type, status;

-- Saga execution report.

SELECT
    status,
    COUNT(*) AS saga_count,
    ROUND(
        AVG(
            EXTRACT(
                EPOCH FROM (
                    COALESCE(completed_at, NOW()) - started_at
                )
            )
        ),
        3
    ) AS average_duration_seconds
FROM sagas
GROUP BY status
ORDER BY status;

-- ============================================================
-- 47. EVENT PROCESSING WORKFLOW
-- ============================================================

-- This query claims a bounded batch of pending events.
-- FOR UPDATE SKIP LOCKED allows multiple workers to claim
-- different records without waiting for one another.
--
-- The transaction must remain short. External broker publishing
-- should use a durable publisher and retry protocol.

SELECT *
FROM claim_pending_events(20);

-- ============================================================
-- 48. SERVICE ELIGIBILITY AND HEALTH REPORT
-- ============================================================

SELECT
    service_name,
    service_version,
    owner_team,
    service_status,
    total_instances,
    healthy_instances,
    CASE
        WHEN total_instances = 0
            THEN 'NO_INSTANCES'
        WHEN healthy_instances = 0
            THEN 'UNAVAILABLE'
        WHEN healthy_instances < total_instances
            THEN 'DEGRADED'
        ELSE 'READY'
    END AS operational_readiness
FROM service_health
ORDER BY service_name;

-- ============================================================
-- 49. TRACE REPORT
-- ============================================================

SELECT
    trace_id,
    service_id,
    operation_name,
    parent_span_id,
    status,
    started_at,
    ended_at,
    attributes
FROM trace_spans
ORDER BY trace_id, started_at;

-- ============================================================
-- 50. DEAD-LETTER AND FAILED DELIVERY REPORT
-- ============================================================

SELECT
    e.event_id,
    e.event_type,
    d.consumer_service_id,
    d.status,
    d.attempt_count,
    d.error_message
FROM event_deliveries d
JOIN domain_events e
    ON e.event_id = d.event_id
WHERE d.status IN ('FAILED', 'DEAD_LETTER')
ORDER BY d.created_at DESC;

-- ============================================================
-- 51. OPERATIONAL GOVERNANCE REPORT
-- ============================================================

SELECT
    s.service_name,
    t.team_name,
    COUNT(DISTINCT c.contract_id) AS active_contracts,
    COUNT(DISTINCT d.dependency_id) AS dependencies,
    COUNT(DISTINCT i.instance_id) AS registered_instances
FROM services s
JOIN teams t
    ON t.team_id = s.owner_team_id
LEFT JOIN api_contracts c
    ON c.service_id = s.service_id
   AND c.is_active = TRUE
LEFT JOIN service_dependencies d
    ON d.consumer_service_id = s.service_id
LEFT JOIN service_instances i
    ON i.service_id = s.service_id
GROUP BY
    s.service_id,
    s.service_name,
    t.team_name
ORDER BY s.service_name;

-- ============================================================
-- 52. DATABASE PERMISSIONS
-- ============================================================

-- Application deployments should use separate database roles.
-- The following role creation is intentionally omitted because
-- role creation requires deployment-specific credentials and
-- privileges. Production deployments should grant each service
-- access only to its owned tables and approved procedures.
--
-- Example principle:
-- Order service: orders and saga operations.
-- Payment service: payment records.
-- Inventory service: inventory and reservations.
-- Notification service: event subscriptions and deliveries.
--
-- Avoid granting application roles unrestricted schema access.

COMMIT;

-- ============================================================
-- END OF MICROSERVICES DATABASE IMPLEMENTATION
-- ============================================================
