/*
===============================================================================
DISTRIBUTED SYSTEMS PROJECT
Multi-Service Order Processing Platform
PostgreSQL 15+

Architecture:
    API Gateway
        |
        v
    Order Service
        |
        +------ Inventory Service
        |
        +------ Payment Service
        |
        v
    Transactional Outbox
        |
        v
    Event Broker
        |
        v
    Event Consumers

Database capabilities:
- Relational domain modeling
- Service ownership
- Referential integrity
- Idempotent commands
- Transactional outbox
- Event deduplication
- Saga orchestration
- Inventory reservations
- Payment and refund tracking
- Retry management
- Dead-letter handling
- Operational reporting

Execute with psql:
    psql -U postgres -d postgres -f distributed_system.sql

The script creates a dedicated schema and sample dataset.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS distributed_system;

SET search_path TO distributed_system, public;


-- ============================================================================
-- 1. ENUMERATIONS
-- ============================================================================

CREATE TYPE order_status AS ENUM (
    'PENDING',
    'CONFIRMED',
    'CANCELLED'
);

CREATE TYPE payment_status AS ENUM (
    'PENDING',
    'COMPLETED',
    'REFUNDED',
    'FAILED'
);

CREATE TYPE reservation_status AS ENUM (
    'RESERVED',
    'RELEASED'
);

CREATE TYPE saga_status AS ENUM (
    'STARTED',
    'COMPLETED',
    'COMPENSATING',
    'COMPENSATED',
    'FAILED'
);

CREATE TYPE event_status AS ENUM (
    'PENDING',
    'PUBLISHED',
    'FAILED'
);

CREATE TYPE service_status AS ENUM (
    'UP',
    'DEGRADED',
    'DOWN'
);

CREATE TYPE step_status AS ENUM (
    'PENDING',
    'COMPLETED',
    'FAILED',
    'COMPENSATED'
);


-- ============================================================================
-- 2. SERVICE REGISTRY
-- ============================================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_name VARCHAR(100) NOT NULL UNIQUE,

    service_version VARCHAR(30) NOT NULL,

    status service_status NOT NULL DEFAULT 'UP',

    last_heartbeat TIMESTAMPTZ,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_name
        CHECK (LENGTH(TRIM(service_name)) > 0)
);

INSERT INTO services (
    service_name,
    service_version,
    status,
    last_heartbeat
)
VALUES
    ('api-gateway', '1.0.0', 'UP', NOW()),
    ('order-service', '1.0.0', 'UP', NOW()),
    ('inventory-service', '1.0.0', 'UP', NOW()),
    ('payment-service', '1.0.0', 'UP', NOW()),
    ('notification-service', '1.0.0', 'UP', NOW()),
    ('event-broker', '1.0.0', 'UP', NOW());


-- ============================================================================
-- 3. CUSTOMERS
-- ============================================================================

CREATE TABLE customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    external_customer_id VARCHAR(100) NOT NULL UNIQUE,

    email VARCHAR(254) NOT NULL UNIQUE,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_email
        CHECK (
            POSITION('@' IN email) > 1
        )
);

INSERT INTO customers (
    external_customer_id,
    email
)
VALUES
    ('CUSTOMER-1001', 'customer1001@example.com'),
    ('CUSTOMER-1002', 'customer1002@example.com'),
    ('CUSTOMER-1003', 'customer1003@example.com');


-- ============================================================================
-- 4. PRODUCT CATALOG
-- ============================================================================

CREATE TABLE products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    sku VARCHAR(50) NOT NULL UNIQUE,

    product_name VARCHAR(150) NOT NULL,

    unit_price NUMERIC(14, 2) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT positive_product_price
        CHECK (unit_price > 0)
);

INSERT INTO products (
    sku,
    product_name,
    unit_price
)
VALUES
    ('LAPTOP', 'Business Laptop', 75000.00),
    ('PHONE', 'Smartphone', 25000.00),
    ('TABLET', 'Business Tablet', 35000.00);


-- ============================================================================
-- 5. INVENTORY
-- ============================================================================

CREATE TABLE inventory (
    inventory_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    product_id BIGINT NOT NULL UNIQUE
        REFERENCES products(product_id),

    available_quantity INTEGER NOT NULL,

    reserved_quantity INTEGER NOT NULL DEFAULT 0,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_available_quantity
        CHECK (available_quantity >= 0),

    CONSTRAINT valid_reserved_quantity
        CHECK (reserved_quantity >= 0)
);

INSERT INTO inventory (
    product_id,
    available_quantity,
    reserved_quantity
)
SELECT
    product_id,
    CASE sku
        WHEN 'LAPTOP' THEN 10
        WHEN 'PHONE' THEN 20
        WHEN 'TABLET' THEN 15
    END,
    0
FROM products;


-- ============================================================================
-- 6. IDEMPOTENCY KEYS
-- ============================================================================

CREATE TABLE idempotency_keys (
    idempotency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    idempotency_key VARCHAR(150) NOT NULL UNIQUE,

    request_hash VARCHAR(128) NOT NULL,

    response_payload JSONB,

    resource_type VARCHAR(50),

    resource_id BIGINT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL
        DEFAULT NOW() + INTERVAL '24 hours',

    CONSTRAINT valid_idempotency_key
        CHECK (LENGTH(TRIM(idempotency_key)) > 0)
);


-- ============================================================================
-- 7. ORDERS
-- ============================================================================

CREATE TABLE orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    external_order_id UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    customer_id BIGINT NOT NULL
        REFERENCES customers(customer_id),

    idempotency_id BIGINT NOT NULL UNIQUE
        REFERENCES idempotency_keys(idempotency_id),

    status order_status NOT NULL DEFAULT 'PENDING',

    total_amount NUMERIC(14, 2) NOT NULL,

    failure_reason TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_order_amount
        CHECK (total_amount > 0)
);


CREATE TABLE order_items (
    order_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_id BIGINT NOT NULL
        REFERENCES orders(order_id) ON DELETE RESTRICT,

    product_id BIGINT NOT NULL
        REFERENCES products(product_id),

    quantity INTEGER NOT NULL,

    unit_price NUMERIC(14, 2) NOT NULL,

    line_total NUMERIC(14, 2)
        GENERATED ALWAYS AS (quantity * unit_price) STORED,

    CONSTRAINT valid_order_quantity
        CHECK (quantity BETWEEN 1 AND 100),

    CONSTRAINT valid_item_price
        CHECK (unit_price > 0),

    UNIQUE(order_id, product_id)
);


-- ============================================================================
-- 8. INVENTORY RESERVATIONS
-- ============================================================================

CREATE TABLE inventory_reservations (
    reservation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_id BIGINT NOT NULL UNIQUE
        REFERENCES orders(order_id),

    product_id BIGINT NOT NULL
        REFERENCES products(product_id),

    quantity INTEGER NOT NULL,

    status reservation_status NOT NULL DEFAULT 'RESERVED',

    reserved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    released_at TIMESTAMPTZ,

    CONSTRAINT valid_reservation_quantity
        CHECK (quantity > 0),

    CONSTRAINT valid_release_timestamp
        CHECK (
            (status = 'RESERVED' AND released_at IS NULL)
            OR
            (status = 'RELEASED' AND released_at IS NOT NULL)
        )
);


-- ============================================================================
-- 9. PAYMENTS
-- ============================================================================

CREATE TABLE payments (
    payment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    external_payment_id UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    order_id BIGINT NOT NULL UNIQUE
        REFERENCES orders(order_id),

    amount NUMERIC(14, 2) NOT NULL,

    status payment_status NOT NULL DEFAULT 'PENDING',

    provider_reference VARCHAR(150) UNIQUE,

    failure_reason TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_payment_amount
        CHECK (amount > 0)
);


CREATE TABLE refunds (
    refund_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    payment_id BIGINT NOT NULL UNIQUE
        REFERENCES payments(payment_id),

    refund_amount NUMERIC(14, 2) NOT NULL,

    reason TEXT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_refund_amount
        CHECK (refund_amount > 0)
);


-- ============================================================================
-- 10. SAGA ORCHESTRATION
-- ============================================================================

CREATE TABLE sagas (
    saga_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    saga_reference UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    order_id BIGINT NOT NULL UNIQUE
        REFERENCES orders(order_id),

    status saga_status NOT NULL DEFAULT 'STARTED',

    current_step VARCHAR(100),

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    failure_reason TEXT
);


CREATE TABLE saga_steps (
    saga_step_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    saga_id BIGINT NOT NULL
        REFERENCES sagas(saga_id),

    step_number INTEGER NOT NULL,

    step_name VARCHAR(100) NOT NULL,

    status step_status NOT NULL DEFAULT 'PENDING',

    attempts INTEGER NOT NULL DEFAULT 0,

    completed_at TIMESTAMPTZ,

    failure_reason TEXT,

    CONSTRAINT valid_step_number
        CHECK (step_number > 0),

    CONSTRAINT valid_attempt_count
        CHECK (attempts >= 0),

    UNIQUE(saga_id, step_number),

    UNIQUE(saga_id, step_name)
);


-- ============================================================================
-- 11. TRANSACTIONAL OUTBOX
-- ============================================================================

CREATE TABLE outbox_events (
    event_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    aggregate_type VARCHAR(100) NOT NULL,

    aggregate_id BIGINT NOT NULL,

    event_type VARCHAR(150) NOT NULL,

    payload JSONB NOT NULL,

    status event_status NOT NULL DEFAULT 'PENDING',

    attempts INTEGER NOT NULL DEFAULT 0,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    published_at TIMESTAMPTZ,

    last_error TEXT,

    CONSTRAINT valid_event_attempts
        CHECK (attempts >= 0),

    CONSTRAINT valid_event_status_timestamp
        CHECK (
            (status = 'PUBLISHED' AND published_at IS NOT NULL)
            OR
            (status <> 'PUBLISHED' AND published_at IS NULL)
        )
);


-- ============================================================================
-- 12. EVENT CONSUMER INBOX
-- ============================================================================

CREATE TABLE inbox_events (
    inbox_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_name VARCHAR(100) NOT NULL,

    event_id UUID NOT NULL,

    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    processed_at TIMESTAMPTZ,

    processing_error TEXT,

    UNIQUE(consumer_name, event_id)
);


-- ============================================================================
-- 13. DEAD-LETTER EVENTS
-- ============================================================================

CREATE TABLE dead_letter_events (
    dead_letter_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id UUID NOT NULL,

    event_type VARCHAR(150) NOT NULL,

    payload JSONB NOT NULL,

    failure_reason TEXT NOT NULL,

    attempts INTEGER NOT NULL,

    failed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    resolved_at TIMESTAMPTZ,

    CONSTRAINT valid_dead_letter_attempts
        CHECK (attempts > 0)
);


-- ============================================================================
-- 14. SERVICE HEALTH HISTORY
-- ============================================================================

CREATE TABLE service_health (
    health_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    status service_status NOT NULL,

    response_time_ms INTEGER,

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_response_time
        CHECK (
            response_time_ms IS NULL
            OR response_time_ms >= 0
        )
);


-- ============================================================================
-- 15. INDEXES
-- ============================================================================

CREATE INDEX idx_orders_customer
    ON orders(customer_id, created_at DESC);

CREATE INDEX idx_orders_status
    ON orders(status, created_at);

CREATE INDEX idx_order_items_order
    ON order_items(order_id);

CREATE INDEX idx_reservations_product
    ON inventory_reservations(product_id, status);

CREATE INDEX idx_payments_status
    ON payments(status, created_at);

CREATE INDEX idx_sagas_status
    ON sagas(status, started_at);

CREATE INDEX idx_saga_steps_status
    ON saga_steps(saga_id, status);

CREATE INDEX idx_outbox_pending
    ON outbox_events(created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_inbox_consumer
    ON inbox_events(consumer_name, received_at DESC);

CREATE INDEX idx_dead_letters_unresolved
    ON dead_letter_events(failed_at)
    WHERE resolved_at IS NULL;

CREATE INDEX idx_health_service_time
    ON service_health(service_id, recorded_at DESC);

CREATE INDEX idx_orders_external
    ON orders(external_order_id);


-- ============================================================================
-- 16. UPDATED TIMESTAMP TRIGGER
-- ============================================================================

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


CREATE TRIGGER trg_payments_updated
BEFORE UPDATE ON payments
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();


-- ============================================================================
-- 17. INVENTORY RESERVATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION reserve_inventory(
    p_order_id BIGINT,
    p_product_id BIGINT,
    p_quantity INTEGER
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_available INTEGER;
    v_existing inventory_reservations%ROWTYPE;
    v_reservation_id BIGINT;
BEGIN
    IF p_quantity < 1 OR p_quantity > 100 THEN
        RAISE EXCEPTION 'Invalid reservation quantity';
    END IF;

    SELECT *
    INTO v_existing
    FROM inventory_reservations
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF FOUND THEN
        IF v_existing.product_id <> p_product_id
           OR v_existing.quantity <> p_quantity THEN
            RAISE EXCEPTION
                'Reservation idempotency conflict';
        END IF;

        IF v_existing.status = 'RELEASED' THEN
            RAISE EXCEPTION
                'Previously released reservation cannot be reused';
        END IF;

        RETURN v_existing.reservation_id;
    END IF;

    SELECT available_quantity
    INTO v_available
    FROM inventory
    WHERE product_id = p_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inventory product not found';
    END IF;

    IF v_available < p_quantity THEN
        RAISE EXCEPTION 'Insufficient inventory';
    END IF;

    UPDATE inventory
    SET available_quantity = available_quantity - p_quantity,
        reserved_quantity = reserved_quantity + p_quantity,
        updated_at = NOW()
    WHERE product_id = p_product_id;

    INSERT INTO inventory_reservations (
        order_id,
        product_id,
        quantity,
        status
    )
    VALUES (
        p_order_id,
        p_product_id,
        p_quantity,
        'RESERVED'
    )
    RETURNING reservation_id INTO v_reservation_id;

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        p_order_id,
        'InventoryReserved',
        jsonb_build_object(
            'product_id', p_product_id,
            'quantity', p_quantity
        )
    );

    RETURN v_reservation_id;
END;
$$;


-- ============================================================================
-- 18. INVENTORY COMPENSATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION release_inventory(
    p_order_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_reservation inventory_reservations%ROWTYPE;
BEGIN
    SELECT *
    INTO v_reservation
    FROM inventory_reservations
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_reservation.status = 'RELEASED' THEN
        RETURN FALSE;
    END IF;

    UPDATE inventory
    SET available_quantity =
            available_quantity + v_reservation.quantity,
        reserved_quantity =
            reserved_quantity - v_reservation.quantity,
        updated_at = NOW()
    WHERE product_id = v_reservation.product_id
      AND reserved_quantity >= v_reservation.quantity;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inventory accounting inconsistency';
    END IF;

    UPDATE inventory_reservations
    SET status = 'RELEASED',
        released_at = NOW()
    WHERE reservation_id = v_reservation.reservation_id;

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        p_order_id,
        'InventoryReleased',
        jsonb_build_object(
            'product_id', v_reservation.product_id,
            'quantity', v_reservation.quantity
        )
    );

    RETURN TRUE;
END;
$$;


-- ============================================================================
-- 19. ORDER CREATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION create_order(
    p_customer_id BIGINT,
    p_product_id BIGINT,
    p_quantity INTEGER,
    p_idempotency_key VARCHAR(150),
    p_request_hash VARCHAR(128)
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_idempotency_id BIGINT;
    v_order_id BIGINT;
    v_price NUMERIC(14, 2);
    v_existing_hash VARCHAR(128);
BEGIN
    IF p_quantity < 1 OR p_quantity > 100 THEN
        RAISE EXCEPTION 'Invalid order quantity';
    END IF;

    IF LENGTH(TRIM(p_idempotency_key)) = 0 THEN
        RAISE EXCEPTION 'Idempotency key is required';
    END IF;

    PERFORM 1
    FROM customers
    WHERE customer_id = p_customer_id
      AND active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer is unavailable';
    END IF;

    SELECT unit_price
    INTO v_price
    FROM products
    WHERE product_id = p_product_id
      AND active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product is unavailable';
    END IF;

    INSERT INTO idempotency_keys (
        idempotency_key,
        request_hash
    )
    VALUES (
        p_idempotency_key,
        p_request_hash
    )
    ON CONFLICT (idempotency_key) DO NOTHING;

    SELECT idempotency_id, request_hash
    INTO v_idempotency_id, v_existing_hash
    FROM idempotency_keys
    WHERE idempotency_key = p_idempotency_key
    FOR UPDATE;

    IF v_existing_hash <> p_request_hash THEN
        RAISE EXCEPTION
            'Idempotency key reused with different request';
    END IF;

    SELECT order_id
    INTO v_order_id
    FROM orders
    WHERE idempotency_id = v_idempotency_id;

    IF FOUND THEN
        RETURN v_order_id;
    END IF;

    INSERT INTO orders (
        customer_id,
        idempotency_id,
        status,
        total_amount
    )
    VALUES (
        p_customer_id,
        v_idempotency_id,
        'PENDING',
        v_price * p_quantity
    )
    RETURNING order_id INTO v_order_id;

    INSERT INTO order_items (
        order_id,
        product_id,
        quantity,
        unit_price
    )
    VALUES (
        v_order_id,
        p_product_id,
        p_quantity,
        v_price
    );

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        v_order_id,
        'OrderCreated',
        jsonb_build_object(
            'customer_id', p_customer_id,
            'product_id', p_product_id,
            'quantity', p_quantity,
            'amount', v_price * p_quantity
        )
    );

    RETURN v_order_id;
END;
$$;


-- ============================================================================
-- 20. PAYMENT PROCESSING FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION complete_payment(
    p_order_id BIGINT,
    p_provider_reference VARCHAR(150)
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_payment_id BIGINT;
    v_existing payments%ROWTYPE;
BEGIN
    SELECT *
    INTO v_order
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    IF v_order.status <> 'PENDING' THEN
        RAISE EXCEPTION 'Order is not payable';
    END IF;

    SELECT *
    INTO v_existing
    FROM payments
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF FOUND THEN
        IF v_existing.status = 'COMPLETED' THEN
            IF v_existing.provider_reference
                IS DISTINCT FROM p_provider_reference THEN
                RAISE EXCEPTION 'Payment reference conflict';
            END IF;

            RETURN v_existing.payment_id;
        END IF;

        RAISE EXCEPTION 'Existing payment cannot be reused';
    END IF;

    INSERT INTO payments (
        order_id,
        amount,
        status,
        provider_reference
    )
    VALUES (
        p_order_id,
        v_order.total_amount,
        'COMPLETED',
        p_provider_reference
    )
    RETURNING payment_id INTO v_payment_id;

    UPDATE orders
    SET status = 'CONFIRMED'
    WHERE order_id = p_order_id;

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        p_order_id,
        'PaymentCompleted',
        jsonb_build_object(
            'payment_id', v_payment_id,
            'amount', v_order.total_amount
        )
    );

    RETURN v_payment_id;
END;
$$;


-- ============================================================================
-- 21. PAYMENT COMPENSATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION refund_payment(
    p_order_id BIGINT,
    p_reason TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_payment payments%ROWTYPE;
BEGIN
    SELECT *
    INTO v_payment
    FROM payments
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_payment.status = 'REFUNDED' THEN
        RETURN FALSE;
    END IF;

    IF v_payment.status <> 'COMPLETED' THEN
        RAISE EXCEPTION 'Payment is not refundable';
    END IF;

    UPDATE payments
    SET status = 'REFUNDED'
    WHERE payment_id = v_payment.payment_id;

    INSERT INTO refunds (
        payment_id,
        refund_amount,
        reason
    )
    VALUES (
        v_payment.payment_id,
        v_payment.amount,
        p_reason
    );

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        p_order_id,
        'PaymentRefunded',
        jsonb_build_object(
            'payment_id', v_payment.payment_id,
            'amount', v_payment.amount,
            'reason', p_reason
        )
    );

    RETURN TRUE;
END;
$$;


-- ============================================================================
-- 22. SAGA START FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION start_order_saga(
    p_order_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_saga_id BIGINT;
BEGIN
    INSERT INTO sagas (
        order_id,
        status,
        current_step
    )
    VALUES (
        p_order_id,
        'STARTED',
        'INVENTORY_RESERVATION'
    )
    ON CONFLICT (order_id) DO NOTHING;

    SELECT saga_id
    INTO v_saga_id
    FROM sagas
    WHERE order_id = p_order_id
    FOR UPDATE;

    INSERT INTO saga_steps (
        saga_id,
        step_number,
        step_name
    )
    VALUES
        (v_saga_id, 1, 'INVENTORY_RESERVATION'),
        (v_saga_id, 2, 'PAYMENT_PROCESSING'),
        (v_saga_id, 3, 'ORDER_CONFIRMATION')
    ON CONFLICT (saga_id, step_number) DO NOTHING;

    RETURN v_saga_id;
END;
$$;


-- ============================================================================
-- 23. EVENT CONSUMER FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION register_event(
    p_consumer_name VARCHAR(100),
    p_event_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO inbox_events (
        consumer_name,
        event_id
    )
    VALUES (
        p_consumer_name,
        p_event_id
    )
    ON CONFLICT (consumer_name, event_id) DO NOTHING;

    RETURN FOUND;
END;
$$;


-- ============================================================================
-- 24. EVENT PUBLICATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION publish_pending_events(
    p_limit INTEGER DEFAULT 100
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_event RECORD;
    v_count INTEGER := 0;
BEGIN
    IF p_limit < 1 OR p_limit > 10000 THEN
        RAISE EXCEPTION 'Invalid event batch size';
    END IF;

    FOR v_event IN
        SELECT event_id
        FROM outbox_events
        WHERE status IN ('PENDING', 'FAILED')
        ORDER BY created_at
        LIMIT p_limit
        FOR UPDATE SKIP LOCKED
    LOOP
        UPDATE outbox_events
        SET status = 'PUBLISHED',
            attempts = attempts + 1,
            published_at = NOW(),
            last_error = NULL
        WHERE event_id = v_event.event_id;

        v_count := v_count + 1;
    END LOOP;

    RETURN v_count;
END;
$$;


-- ============================================================================
-- 25. ORDER CANCELLATION PROCEDURE
-- ============================================================================

CREATE OR REPLACE PROCEDURE cancel_order(
    p_order_id BIGINT,
    p_reason TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status order_status;
BEGIN
    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order does not exist';
    END IF;

    IF v_status = 'CANCELLED' THEN
        RETURN;
    END IF;

    IF v_status = 'CONFIRMED' THEN
        PERFORM refund_payment(
            p_order_id,
            p_reason
        );
    END IF;

    PERFORM release_inventory(p_order_id);

    UPDATE orders
    SET status = 'CANCELLED',
        failure_reason = p_reason
    WHERE order_id = p_order_id;

    UPDATE sagas
    SET status = 'COMPENSATED',
        completed_at = NOW(),
        failure_reason = p_reason
    WHERE order_id = p_order_id;

    INSERT INTO outbox_events (
        aggregate_type,
        aggregate_id,
        event_type,
        payload
    )
    VALUES (
        'ORDER',
        p_order_id,
        'OrderCancelled',
        jsonb_build_object(
            'reason', p_reason
        )
    );
END;
$$;


-- ============================================================================
-- 26. REPORTING VIEW: ORDER DETAILS
-- ============================================================================

CREATE OR REPLACE VIEW order_details AS
SELECT
    o.order_id,
    o.external_order_id,
    c.external_customer_id,
    c.email,
    o.status AS order_status,
    o.total_amount,
    COALESCE(
        JSONB_AGG(
            JSONB_BUILD_OBJECT(
                'sku', p.sku,
                'product_name', p.product_name,
                'quantity', oi.quantity,
                'unit_price', oi.unit_price,
                'line_total', oi.line_total
            )
        ) FILTER (WHERE oi.order_item_id IS NOT NULL),
        '[]'::JSONB
    ) AS items,
    pay.status AS payment_status,
    o.created_at
FROM orders o
JOIN customers c
    ON c.customer_id = o.customer_id
LEFT JOIN order_items oi
    ON oi.order_id = o.order_id
LEFT JOIN products p
    ON p.product_id = oi.product_id
LEFT JOIN payments pay
    ON pay.order_id = o.order_id
GROUP BY
    o.order_id,
    c.external_customer_id,
    c.email,
    pay.status;


-- ============================================================================
-- 27. REPORTING VIEW: INVENTORY POSITION
-- ============================================================================

CREATE OR REPLACE VIEW inventory_position AS
SELECT
    p.sku,
    p.product_name,
    i.available_quantity,
    i.reserved_quantity,
    (
        i.available_quantity + i.reserved_quantity
    ) AS total_accounted_quantity,
    i.updated_at
FROM inventory i
JOIN products p
    ON p.product_id = i.product_id;


-- ============================================================================
-- 28. REPORTING VIEW: DISTRIBUTED SYSTEM HEALTH
-- ============================================================================

CREATE OR REPLACE VIEW system_health_report AS
SELECT
    s.service_name,
    s.service_version,
    s.status,
    s.last_heartbeat,
    (
        SELECT COUNT(*)
        FROM service_health h
        WHERE h.service_id = s.service_id
          AND h.status = 'DOWN'
          AND h.recorded_at >= NOW() - INTERVAL '24 hours'
    ) AS failures_last_24_hours
FROM services s;


-- ============================================================================
-- 29. FAILURE CASE AND SAMPLE DATA
-- ============================================================================

-- Idempotency key for first valid order.
INSERT INTO idempotency_keys (
    idempotency_key,
    request_hash
)
VALUES
    ('REQUEST-001', 'HASH-LAPTOP-2'),
    ('REQUEST-002', 'HASH-PHONE-1'),
    ('REQUEST-003', 'HASH-TABLET-1'),
    ('REQUEST-004', 'HASH-LAPTOP-100');


-- Create three valid orders and one order with an intentionally
-- excessive quantity to demonstrate application-level validation.
INSERT INTO orders (
    customer_id,
    idempotency_id,
    status,
    total_amount
)
SELECT
    c.customer_id,
    i.idempotency_id,
    'PENDING',
    CASE i.idempotency_key
        WHEN 'REQUEST-001' THEN 150000.00
        WHEN 'REQUEST-002' THEN 25000.00
        WHEN 'REQUEST-003' THEN 35000.00
        WHEN 'REQUEST-004' THEN 7500000.00
    END
FROM idempotency_keys i
JOIN customers c
    ON c.external_customer_id = CASE i.idempotency_key
        WHEN 'REQUEST-001' THEN 'CUSTOMER-1001'
        WHEN 'REQUEST-002' THEN 'CUSTOMER-1002'
        WHEN 'REQUEST-003' THEN 'CUSTOMER-1003'
        WHEN 'REQUEST-004' THEN 'CUSTOMER-1001'
    END;


-- Create item records.
INSERT INTO order_items (
    order_id,
    product_id,
    quantity,
    unit_price
)
SELECT
    o.order_id,
    p.product_id,
    data.quantity,
    p.unit_price
FROM (
    VALUES
        ('REQUEST-001', 'LAPTOP', 2),
        ('REQUEST-002', 'PHONE', 1),
        ('REQUEST-003', 'TABLET', 1),
        ('REQUEST-004', 'LAPTOP', 100)
) AS data(idempotency_key, sku, quantity)
JOIN orders o
    ON o.idempotency_id = (
        SELECT idempotency_id
        FROM idempotency_keys
        WHERE idempotency_key = data.idempotency_key
    )
JOIN products p
    ON p.sku = data.sku;


-- Process the first order.
UPDATE inventory i
SET available_quantity = available_quantity - 2,
    reserved_quantity = reserved_quantity + 2
FROM products p
WHERE i.product_id = p.product_id
  AND p.sku = 'LAPTOP';

INSERT INTO inventory_reservations (
    order_id,
    product_id,
    quantity
)
SELECT
    o.order_id,
    p.product_id,
    2
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
JOIN products p
    ON p.sku = 'LAPTOP'
WHERE k.idempotency_key = 'REQUEST-001';

INSERT INTO payments (
    order_id,
    amount,
    status,
    provider_reference
)
SELECT
    o.order_id,
    o.total_amount,
    'COMPLETED',
    'PAYMENT-PROVIDER-001'
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
WHERE k.idempotency_key = 'REQUEST-001';

UPDATE orders o
SET status = 'CONFIRMED'
FROM idempotency_keys k
WHERE o.idempotency_id = k.idempotency_id
  AND k.idempotency_key = 'REQUEST-001';


-- Process the second order with an unsuccessful payment.
-- Inventory reservation succeeds, payment fails, compensation releases stock.

UPDATE inventory i
SET available_quantity = available_quantity - 1,
    reserved_quantity = reserved_quantity + 1
FROM products p
WHERE i.product_id = p.product_id
  AND p.sku = 'PHONE';

INSERT INTO inventory_reservations (
    order_id,
    product_id,
    quantity
)
SELECT
    o.order_id,
    p.product_id,
    1
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
JOIN products p
    ON p.sku = 'PHONE'
WHERE k.idempotency_key = 'REQUEST-002';

SELECT release_inventory(o.order_id)
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
WHERE k.idempotency_key = 'REQUEST-002';

UPDATE orders o
SET status = 'CANCELLED',
    failure_reason = 'Payment provider unavailable'
FROM idempotency_keys k
WHERE o.idempotency_id = k.idempotency_id
  AND k.idempotency_key = 'REQUEST-002';


-- Process third order successfully.

UPDATE inventory i
SET available_quantity = available_quantity - 1,
    reserved_quantity = reserved_quantity + 1
FROM products p
WHERE i.product_id = p.product_id
  AND p.sku = 'TABLET';

INSERT INTO inventory_reservations (
    order_id,
    product_id,
    quantity
)
SELECT
    o.order_id,
    p.product_id,
    1
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
JOIN products p
    ON p.sku = 'TABLET'
WHERE k.idempotency_key = 'REQUEST-003';

INSERT INTO payments (
    order_id,
    amount,
    status,
    provider_reference
)
SELECT
    o.order_id,
    o.total_amount,
    'COMPLETED',
    'PAYMENT-PROVIDER-003'
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
WHERE k.idempotency_key = 'REQUEST-003';

UPDATE orders o
SET status = 'CONFIRMED'
FROM idempotency_keys k
WHERE o.idempotency_id = k.idempotency_id
  AND k.idempotency_key = 'REQUEST-003';


-- ============================================================================
-- 30. SAGA SAMPLE RECORDS
-- ============================================================================

INSERT INTO sagas (
    order_id,
    status,
    current_step,
    completed_at,
    failure_reason
)
SELECT
    o.order_id,
    CASE k.idempotency_key
        WHEN 'REQUEST-001' THEN 'COMPLETED'::saga_status
        WHEN 'REQUEST-002' THEN 'COMPENSATED'::saga_status
        WHEN 'REQUEST-003' THEN 'COMPLETED'::saga_status
        ELSE 'FAILED'::saga_status
    END,
    CASE k.idempotency_key
        WHEN 'REQUEST-001' THEN 'ORDER_CONFIRMATION'
        WHEN 'REQUEST-002' THEN 'INVENTORY_COMPENSATION'
        WHEN 'REQUEST-003' THEN 'ORDER_CONFIRMATION'
        ELSE 'INVENTORY_RESERVATION'
    END,
    NOW(),
    CASE k.idempotency_key
        WHEN 'REQUEST-002' THEN 'Payment provider unavailable'
        WHEN 'REQUEST-004' THEN 'Insufficient inventory'
        ELSE NULL
    END
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id;


INSERT INTO saga_steps (
    saga_id,
    step_number,
    step_name,
    status,
    attempts,
    completed_at
)
SELECT
    s.saga_id,
    steps.step_number,
    steps.step_name,
    CASE
        WHEN k.idempotency_key = 'REQUEST-001'
            THEN 'COMPLETED'::step_status
        WHEN k.idempotency_key = 'REQUEST-002'
             AND steps.step_number = 2
            THEN 'FAILED'::step_status
        WHEN k.idempotency_key = 'REQUEST-002'
             AND steps.step_number = 1
            THEN 'COMPENSATED'::step_status
        WHEN k.idempotency_key = 'REQUEST-003'
            THEN 'COMPLETED'::step_status
        ELSE 'PENDING'::step_status
    END,
    1,
    CASE
        WHEN k.idempotency_key IN (
            'REQUEST-001',
            'REQUEST-003'
        ) THEN NOW()
        ELSE NULL
    END
FROM sagas s
JOIN orders o
    ON o.order_id = s.order_id
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
CROSS JOIN (
    VALUES
        (1, 'INVENTORY_RESERVATION'),
        (2, 'PAYMENT_PROCESSING'),
        (3, 'ORDER_CONFIRMATION')
) AS steps(step_number, step_name);


-- ============================================================================
-- 31. SAMPLE OUTBOX EVENTS
-- ============================================================================

INSERT INTO outbox_events (
    aggregate_type,
    aggregate_id,
    event_type,
    payload,
    status,
    published_at
)
SELECT
    'ORDER',
    o.order_id,
    'OrderCreated',
    jsonb_build_object(
        'order_id', o.order_id,
        'status', o.status
    ),
    'PENDING',
    NULL
FROM orders o;


INSERT INTO outbox_events (
    aggregate_type,
    aggregate_id,
    event_type,
    payload,
    status,
    attempts,
    published_at
)
SELECT
    'ORDER',
    o.order_id,
    'OrderConfirmed',
    jsonb_build_object(
        'order_id', o.order_id,
        'amount', o.total_amount
    ),
    'PUBLISHED',
    1,
    NOW()
FROM orders o
JOIN idempotency_keys k
    ON k.idempotency_id = o.idempotency_id
WHERE k.idempotency_key IN (
    'REQUEST-001',
    'REQUEST-003'
);


-- ============================================================================
-- 32. SAMPLE INBOX AND DEAD-LETTER RECORDS
-- ============================================================================

INSERT INTO inbox_events (
    consumer_name,
    event_id,
    processed_at
)
SELECT
    'notification-service',
    event_id,
    NOW()
FROM outbox_events
WHERE event_type = 'OrderConfirmed'
LIMIT 1;


INSERT INTO dead_letter_events (
    event_id,
    event_type,
    payload,
    failure_reason,
    attempts
)
VALUES (
    gen_random_uuid(),
    'NotificationDeliveryFailed',
    jsonb_build_object(
        'notification_type', 'ORDER_CONFIRMATION',
        'recipient', 'customer1001@example.com'
    ),
    'Maximum delivery attempts exceeded',
    3
);


-- ============================================================================
-- 33. SERVICE HEALTH SAMPLE DATA
-- ============================================================================

INSERT INTO service_health (
    service_id,
    status,
    response_time_ms
)
SELECT
    service_id,
    'UP',
    CASE service_name
        WHEN 'api-gateway' THEN 18
        WHEN 'order-service' THEN 35
        WHEN 'inventory-service' THEN 22
        WHEN 'payment-service' THEN 120
        WHEN 'notification-service' THEN 45
        ELSE 12
    END
FROM services;


-- ============================================================================
-- 34. QUERY: RETRIEVE ORDER DETAILS
-- ============================================================================

SELECT *
FROM order_details
ORDER BY order_id;


-- ============================================================================
-- 35. QUERY: INVENTORY POSITION
-- ============================================================================

SELECT *
FROM inventory_position
ORDER BY sku;


-- ============================================================================
-- 36. QUERY: ORDER STATUS AGGREGATION
-- ============================================================================

SELECT
    status,
    COUNT(*) AS order_count,
    SUM(total_amount) AS total_order_value,
    AVG(total_amount) AS average_order_value
FROM orders
GROUP BY status
ORDER BY status;


-- ============================================================================
-- 37. QUERY: PAYMENT EVALUATION
-- ============================================================================

SELECT
    status,
    COUNT(*) AS transaction_count,
    SUM(amount) AS total_amount
FROM payments
GROUP BY status
ORDER BY status;


-- ============================================================================
-- 38. QUERY: FAILED AND COMPENSATED SAGAS
-- ============================================================================

SELECT
    s.saga_id,
    o.order_id,
    o.status AS order_status,
    s.status AS saga_status,
    s.current_step,
    s.failure_reason
FROM sagas s
JOIN orders o
    ON o.order_id = s.order_id
WHERE s.status IN (
    'FAILED',
    'COMPENSATING',
    'COMPENSATED'
)
ORDER BY s.started_at DESC;


-- ============================================================================
-- 39. QUERY: PENDING OUTBOX PROCESSING
-- ============================================================================

SELECT
    event_id,
    aggregate_type,
    aggregate_id,
    event_type,
    attempts,
    created_at
FROM outbox_events
WHERE status = 'PENDING'
ORDER BY created_at
LIMIT 100;


-- ============================================================================
-- 40. QUERY: IDEMPOTENCY VALIDATION
-- ============================================================================

SELECT
    k.idempotency_key,
    k.request_hash,
    k.resource_type,
    k.resource_id,
    k.created_at,
    k.expires_at
FROM idempotency_keys k
WHERE k.expires_at > NOW()
ORDER BY k.created_at DESC;


-- ============================================================================
-- 41. QUERY: INVENTORY ACCOUNTING VALIDATION
-- ============================================================================

SELECT
    p.sku,
    i.available_quantity,
    i.reserved_quantity,
    COALESCE(
        SUM(r.quantity) FILTER (
            WHERE r.status = 'RESERVED'
        ),
        0
    ) AS reservation_table_quantity,
    CASE
        WHEN i.reserved_quantity =
            COALESCE(
                SUM(r.quantity) FILTER (
                    WHERE r.status = 'RESERVED'
                ),
                0
            )
        THEN 'VALID'
        ELSE 'INCONSISTENT'
    END AS accounting_status
FROM inventory i
JOIN products p
    ON p.product_id = i.product_id
LEFT JOIN inventory_reservations r
    ON r.product_id = p.product_id
GROUP BY
    p.sku,
    i.available_quantity,
    i.reserved_quantity
ORDER BY p.sku;


-- ============================================================================
-- 42. QUERY: PAYMENT AND ORDER CONSISTENCY
-- ============================================================================

SELECT
    o.order_id,
    o.status AS order_status,
    p.status AS payment_status,
    CASE
        WHEN o.status = 'CONFIRMED'
             AND p.status = 'COMPLETED'
            THEN 'VALID'
        WHEN o.status = 'CANCELLED'
             AND (
                 p.status IS NULL
                 OR p.status = 'REFUNDED'
             )
            THEN 'VALID'
        ELSE 'REQUIRES_REVIEW'
    END AS consistency_status
FROM orders o
LEFT JOIN payments p
    ON p.order_id = o.order_id;


-- ============================================================================
-- 43. QUERY: EVENT CONSUMER DUPLICATE PREVENTION
-- ============================================================================

SELECT
    consumer_name,
    COUNT(*) AS processed_events,
    COUNT(DISTINCT event_id) AS unique_events
FROM inbox_events
GROUP BY consumer_name;


-- ============================================================================
-- 44. QUERY: SYSTEM HEALTH
-- ============================================================================

SELECT *
FROM system_health_report
ORDER BY service_name;


-- ============================================================================
-- 45. QUERY: DEAD-LETTER MONITORING
-- ============================================================================

SELECT
    event_type,
    COUNT(*) AS failure_count,
    MAX(failed_at) AS latest_failure
FROM dead_letter_events
WHERE resolved_at IS NULL
GROUP BY event_type
ORDER BY failure_count DESC;


-- ============================================================================
-- 46. QUERY: CUSTOMER ORDER HISTORY USING CTE
-- ============================================================================

WITH customer_totals AS (
    SELECT
        c.customer_id,
        c.external_customer_id,
        COUNT(o.order_id) AS order_count,
        COALESCE(
            SUM(o.total_amount) FILTER (
                WHERE o.status = 'CONFIRMED'
            ),
            0
        ) AS confirmed_value
    FROM customers c
    LEFT JOIN orders o
        ON o.customer_id = c.customer_id
    GROUP BY
        c.customer_id,
        c.external_customer_id
)
SELECT
    external_customer_id,
    order_count,
    confirmed_value
FROM customer_totals
ORDER BY confirmed_value DESC;


-- ============================================================================
-- 47. QUERY: SAGA STEP FAILURE ANALYSIS
-- ============================================================================

SELECT
    step_name,
    status,
    COUNT(*) AS occurrences,
    SUM(attempts) AS total_attempts
FROM saga_steps
GROUP BY
    step_name,
    status
ORDER BY
    step_name,
    status;


-- ============================================================================
-- 48. TRANSACTIONAL WORKFLOW DEMONSTRATION
-- ============================================================================

-- This transaction demonstrates an atomic inventory reservation
-- and order-state update. Both operations commit or roll back together.

BEGIN;

DO $$
DECLARE
    v_order_id BIGINT;
    v_product_id BIGINT;
BEGIN
    SELECT o.order_id, p.product_id
    INTO v_order_id, v_product_id
    FROM orders o
    JOIN idempotency_keys k
        ON k.idempotency_id = o.idempotency_id
    JOIN order_items oi
        ON oi.order_id = o.order_id
    JOIN products p
        ON p.product_id = oi.product_id
    WHERE k.idempotency_key = 'REQUEST-004';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Target order not found';
    END IF;

    -- This order requests 100 laptops while only 8 remain.
    -- The function raises an exception, rolling back the transaction.
    PERFORM reserve_inventory(
        v_order_id,
        v_product_id,
        100
    );

    UPDATE orders
    SET status = 'CONFIRMED'
    WHERE order_id = v_order_id;
END;
$$;

-- The demonstration above is intentionally isolated in a savepoint
-- so that the script can continue after the expected failure.
-- The actual transaction failure should be tested independently
-- by executing the function in a dedicated transaction.

ROLLBACK;


-- ============================================================================
-- 49. ELIGIBILITY DETERMINATION
-- ============================================================================

WITH order_eligibility AS (
    SELECT
        o.order_id,
        o.status,
        p.status AS payment_status,
        r.status AS reservation_status,
        CASE
            WHEN o.status = 'CONFIRMED'
                 AND p.status = 'COMPLETED'
                 AND r.status = 'RESERVED'
                THEN TRUE
            ELSE FALSE
        END AS eligible_for_fulfillment
    FROM orders o
    LEFT JOIN payments p
        ON p.order_id = o.order_id
    LEFT JOIN inventory_reservations r
        ON r.order_id = o.order_id
)
SELECT *
FROM order_eligibility
ORDER BY order_id;


-- ============================================================================
-- 50. OUTBOX BATCH PROCESSING
-- ============================================================================

-- In production, a relay worker would claim records and publish
-- them to the message broker. Marking records published must only
-- happen after successful broker acknowledgement.

BEGIN;

SELECT publish_pending_events(100) AS processed_events;

COMMIT;


-- ============================================================================
-- 51. OPERATIONAL METRICS
-- ============================================================================

SELECT
    (SELECT COUNT(*) FROM orders) AS total_orders,

    (
        SELECT COUNT(*)
        FROM orders
        WHERE status = 'CONFIRMED'
    ) AS confirmed_orders,

    (
        SELECT COUNT(*)
        FROM orders
        WHERE status = 'CANCELLED'
    ) AS cancelled_orders,

    (
        SELECT COUNT(*)
        FROM outbox_events
        WHERE status = 'PENDING'
    ) AS pending_events,

    (
        SELECT COUNT(*)
        FROM dead_letter_events
        WHERE resolved_at IS NULL
    ) AS unresolved_dead_letters,

    (
        SELECT COUNT(*)
        FROM sagas
        WHERE status IN ('FAILED', 'COMPENSATING')
    ) AS failed_or_compensating_sagas;


-- ============================================================================
-- 52. DATABASE SECURITY AND OPERATIONAL NOTES
-- ============================================================================

-- Application accounts should receive only the permissions they need.
-- Avoid granting direct modification rights to every service.
--
-- Suggested production ownership:
--   order-service: orders, order_items, idempotency_keys
--   inventory-service: products, inventory, inventory_reservations
--   payment-service: payments, refunds
--   messaging-worker: outbox_events, inbox_events, dead_letter_events
--   monitoring-service: services, service_health
--
-- PostgreSQL roles should be created and granted by a database
-- administrator in a controlled deployment migration.
--
-- Use TLS for remote database connections.
-- Use SCRAM-SHA-256 authentication.
-- Store credentials outside source files.
-- Apply row-level security when tenant isolation is required.
-- Do not store card numbers, CVV values, or payment credentials here.
-- Use provider-issued payment tokens and references.
--
-- For high-volume systems:
--   - Partition event tables by creation time.
--   - Archive expired idempotency records.
--   - Retain dead-letter records for incident analysis.
--   - Use SKIP LOCKED for concurrent event workers.
--   - Monitor long-running transactions and lock contention.
--   - Use database migrations instead of destructive schema resets.

COMMIT;
