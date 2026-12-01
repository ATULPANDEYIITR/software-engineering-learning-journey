/*
============================================================
MICROSERVICES ARCHITECTURE
DECOMPOSITION AND OWNERSHIP
PostgreSQL 15+

Implements:
- Service registry
- Bounded contexts
- Business capability ownership
- Team accountability
- Service dependencies
- Database ownership
- API contracts
- Event publishing and consumption
- Transactional outbox
- Idempotency
- Architecture policies
- Service health
- Dependency-cycle validation
- Architecture reporting

The database is an architecture control-plane model.
Individual microservices should own and operate their
business databases independently in production.
============================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS architecture;

SET search_path TO architecture, public;

-- ==========================================================
-- 1. ENUMERATIONS
-- ==========================================================

CREATE TYPE service_status AS ENUM (
    'active',
    'degraded',
    'failed',
    'retired'
);

CREATE TYPE communication_type AS ENUM (
    'synchronous',
    'asynchronous'
);

CREATE TYPE event_status AS ENUM (
    'pending',
    'published',
    'failed'
);

CREATE TYPE database_operation AS ENUM (
    'read',
    'write'
);

-- ==========================================================
-- 2. TEAMS
-- ==========================================================

CREATE TABLE teams (
    team_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    team_name VARCHAR(120) NOT NULL UNIQUE,
    contact_email VARCHAR(254) NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_team_name
        CHECK (LENGTH(TRIM(team_name)) > 0)
);

-- ==========================================================
-- 3. BUSINESS CAPABILITIES
-- ==========================================================

CREATE TABLE business_capabilities (
    capability_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    capability_name VARCHAR(120) NOT NULL UNIQUE,
    description TEXT NOT NULL,

    CONSTRAINT valid_capability_name
        CHECK (LENGTH(TRIM(capability_name)) > 0)
);

-- ==========================================================
-- 4. MICROSERVICES
-- ==========================================================

CREATE TABLE microservices (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_name VARCHAR(80) NOT NULL UNIQUE,

    bounded_context VARCHAR(120) NOT NULL,

    owner_team_id BIGINT NOT NULL
        REFERENCES teams(team_id),

    database_name VARCHAR(120) NOT NULL UNIQUE,

    status service_status NOT NULL DEFAULT 'active',

    api_version VARCHAR(20) NOT NULL DEFAULT 'v1',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_name
        CHECK (
            service_name ~ '^[a-z][a-z0-9-]{1,49}$'
        ),

    CONSTRAINT valid_context
        CHECK (LENGTH(TRIM(bounded_context)) > 0),

    CONSTRAINT valid_database_name
        CHECK (LENGTH(TRIM(database_name)) > 0),

    CONSTRAINT valid_api_version
        CHECK (api_version ~ '^v[1-9][0-9]*$')
);

CREATE INDEX idx_services_owner
ON microservices(owner_team_id);

CREATE INDEX idx_services_status
ON microservices(status);

-- ==========================================================
-- 5. SERVICE CAPABILITY OWNERSHIP
-- ==========================================================

CREATE TABLE service_capabilities (
    service_id BIGINT NOT NULL
        REFERENCES microservices(service_id)
        ON DELETE CASCADE,

    capability_id BIGINT NOT NULL
        REFERENCES business_capabilities(capability_id),

    PRIMARY KEY (service_id, capability_id),

    -- A business capability has one authoritative owner.
    UNIQUE (capability_id)
);

CREATE INDEX idx_service_capabilities_capability
ON service_capabilities(capability_id);

-- ==========================================================
-- 6. SERVICE DEPENDENCIES
-- ==========================================================

CREATE TABLE service_dependencies (
    dependency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    provider_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    communication communication_type NOT NULL,

    purpose VARCHAR(250) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT no_self_dependency
        CHECK (
            consumer_service_id <> provider_service_id
        ),

    CONSTRAINT unique_service_dependency
        UNIQUE (
            consumer_service_id,
            provider_service_id
        )
);

CREATE INDEX idx_dependencies_consumer
ON service_dependencies(consumer_service_id);

CREATE INDEX idx_dependencies_provider
ON service_dependencies(provider_service_id);

-- ==========================================================
-- 7. SERVICE DATABASE OWNERSHIP
-- ==========================================================

CREATE TABLE database_resources (
    resource_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    resource_name VARCHAR(120) NOT NULL,

    resource_type VARCHAR(30) NOT NULL,

    sensitive BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_resource_type
        CHECK (
            resource_type IN (
                'table',
                'view',
                'schema',
                'database'
            )
        ),

    CONSTRAINT unique_service_resource
        UNIQUE(service_id, resource_name)
);

CREATE INDEX idx_database_resources_owner
ON database_resources(service_id);

-- ==========================================================
-- 8. API CONTRACTS
-- ==========================================================

CREATE TABLE api_contracts (
    contract_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    provider_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    consumer_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    endpoint VARCHAR(250) NOT NULL,

    http_method VARCHAR(10) NOT NULL,

    api_version VARCHAR(20) NOT NULL,

    communication communication_type NOT NULL,

    deprecated BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_http_method
        CHECK (
            http_method IN (
                'GET',
                'POST',
                'PUT',
                'PATCH',
                'DELETE'
            )
        ),

    CONSTRAINT valid_endpoint
        CHECK (endpoint LIKE '/%'),

    CONSTRAINT valid_contract_version
        CHECK (api_version ~ '^v[1-9][0-9]*$'),

    CONSTRAINT unique_api_contract
        UNIQUE (
            provider_service_id,
            consumer_service_id,
            http_method,
            endpoint,
            api_version
        )
);

CREATE INDEX idx_api_provider
ON api_contracts(provider_service_id);

CREATE INDEX idx_api_consumer
ON api_contracts(consumer_service_id);

-- ==========================================================
-- 9. DOMAIN EVENTS
-- ==========================================================

CREATE TABLE domain_events (
    event_id UUID PRIMARY KEY,

    event_type VARCHAR(120) NOT NULL,

    source_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    payload JSONB NOT NULL,

    event_status event_status NOT NULL DEFAULT 'pending',

    attempts INTEGER NOT NULL DEFAULT 0,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    published_at TIMESTAMPTZ,

    CONSTRAINT valid_event_type
        CHECK (LENGTH(TRIM(event_type)) > 0),

    CONSTRAINT valid_event_payload
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT nonnegative_attempts
        CHECK (attempts >= 0),

    CONSTRAINT published_timestamp_consistency
        CHECK (
            (event_status = 'published')
            = (published_at IS NOT NULL)
        )
);

CREATE INDEX idx_events_pending
ON domain_events(created_at)
WHERE event_status IN ('pending', 'failed');

CREATE INDEX idx_events_source
ON domain_events(source_service_id, created_at DESC);

CREATE INDEX idx_events_type
ON domain_events(event_type);

-- ==========================================================
-- 10. EVENT CONSUMPTION AND IDEMPOTENCY
-- ==========================================================

CREATE TABLE event_consumption (
    consumption_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id UUID NOT NULL
        REFERENCES domain_events(event_id),

    consumer_service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    consumed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_event_consumer
        UNIQUE(event_id, consumer_service_id)
);

CREATE INDEX idx_consumption_consumer
ON event_consumption(consumer_service_id, consumed_at DESC);

-- ==========================================================
-- 11. ARCHITECTURE POLICIES
-- ==========================================================

CREATE TABLE architecture_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(120) NOT NULL UNIQUE,

    description TEXT NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    max_dependencies INTEGER,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT nonnegative_max_dependencies
        CHECK (
            max_dependencies IS NULL
            OR max_dependencies >= 0
        )
);

CREATE TABLE service_policy_exemptions (
    exemption_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    policy_id BIGINT NOT NULL
        REFERENCES architecture_policies(policy_id),

    justification TEXT NOT NULL,

    expires_at TIMESTAMPTZ NOT NULL,

    approved_by VARCHAR(120) NOT NULL,

    CONSTRAINT unique_service_exemption
        UNIQUE(service_id, policy_id)
);

-- ==========================================================
-- 12. SERVICE HEALTH CHECKS
-- ==========================================================

CREATE TABLE service_health_checks (
    health_check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES microservices(service_id),

    healthy BOOLEAN NOT NULL,

    response_time_ms INTEGER,

    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    details JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT nonnegative_response_time
        CHECK (
            response_time_ms IS NULL
            OR response_time_ms >= 0
        ),

    CONSTRAINT valid_health_details
        CHECK (jsonb_typeof(details) = 'object')
);

CREATE INDEX idx_health_service_time
ON service_health_checks(service_id, checked_at DESC);

-- ==========================================================
-- 13. DEPENDENCY CYCLE VALIDATION
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_service_dependency_graph()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    cycle_found BOOLEAN;
BEGIN
    /*
     * Recursive traversal detects whether the newly introduced
     * dependency creates a path back to its consumer.
     */
    WITH RECURSIVE dependency_path(service_id) AS (
        SELECT NEW.provider_service_id

        UNION

        SELECT sd.provider_service_id
        FROM service_dependencies sd
        JOIN dependency_path dp
          ON sd.consumer_service_id = dp.service_id
    )
    SELECT EXISTS (
        SELECT 1
        FROM dependency_path
        WHERE service_id = NEW.consumer_service_id
    )
    INTO cycle_found;

    IF cycle_found THEN
        RAISE EXCEPTION
            'Dependency cycle detected between service IDs % and %',
            NEW.consumer_service_id,
            NEW.provider_service_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_dependency_graph
BEFORE INSERT OR UPDATE
ON service_dependencies
FOR EACH ROW
EXECUTE FUNCTION validate_service_dependency_graph();

-- ==========================================================
-- 14. DATABASE OWNERSHIP VALIDATION
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_resource_ownership()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM microservices
        WHERE service_id = NEW.service_id
    ) THEN
        RAISE EXCEPTION 'Database resource has no valid owner';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_resource_ownership
BEFORE INSERT OR UPDATE
ON database_resources
FOR EACH ROW
EXECUTE FUNCTION validate_resource_ownership();

-- ==========================================================
-- 15. API CONTRACT DEPENDENCY VALIDATION
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_api_dependency()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.provider_service_id <> NEW.consumer_service_id
       AND NOT EXISTS (
           SELECT 1
           FROM service_dependencies
           WHERE consumer_service_id = NEW.consumer_service_id
             AND provider_service_id = NEW.provider_service_id
       )
    THEN
        RAISE EXCEPTION
            'API consumer must declare a service dependency';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_api_dependency
BEFORE INSERT OR UPDATE
ON api_contracts
FOR EACH ROW
EXECUTE FUNCTION validate_api_dependency();

-- ==========================================================
-- 16. TRANSACTIONAL OUTBOX EVENT RECORDING
-- ==========================================================

CREATE OR REPLACE FUNCTION record_domain_event(
    p_event_id UUID,
    p_event_type VARCHAR,
    p_source_service_id BIGINT,
    p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO domain_events (
        event_id,
        event_type,
        source_service_id,
        payload
    )
    VALUES (
        p_event_id,
        p_event_type,
        p_source_service_id,
        p_payload
    );

    RETURN p_event_id;
END;
$$;

-- ==========================================================
-- 17. ATOMIC EVENT CONSUMPTION
-- ==========================================================

CREATE OR REPLACE FUNCTION consume_domain_event(
    p_event_id UUID,
    p_consumer_service_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    inserted_count INTEGER;
BEGIN
    /*
     * Unique(event_id, consumer_service_id) provides a
     * database-enforced idempotency boundary.
     */
    INSERT INTO event_consumption (
        event_id,
        consumer_service_id
    )
    VALUES (
        p_event_id,
        p_consumer_service_id
    )
    ON CONFLICT (
        event_id,
        consumer_service_id
    )
    DO NOTHING;

    GET DIAGNOSTICS inserted_count = ROW_COUNT;

    RETURN inserted_count = 1;
END;
$$;

-- ==========================================================
-- 18. OUTBOX DISPATCH STATE TRANSITION
-- ==========================================================

CREATE OR REPLACE PROCEDURE mark_event_published(
    p_event_id UUID
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE domain_events
    SET
        event_status = 'published',
        published_at = NOW(),
        attempts = attempts + 1
    WHERE event_id = p_event_id
      AND event_status IN ('pending', 'failed');

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Event does not exist or is already published: %',
            p_event_id;
    END IF;
END;
$$;

-- ==========================================================
-- 19. MERGE-FREE ARCHITECTURE: SAMPLE MASTER DATA
-- ==========================================================

INSERT INTO teams (
    team_name,
    contact_email
)
VALUES
    ('Customer Platform', 'customer@example.com'),
    ('Commerce Team', 'commerce@example.com'),
    ('Supply Chain Team', 'supply@example.com'),
    ('Financial Platform', 'finance@example.com'),
    ('Communication Team', 'communication@example.com');

INSERT INTO business_capabilities (
    capability_name,
    description
)
VALUES
    ('customer-registration', 'Register and identify customers'),
    ('customer-profiles', 'Maintain customer profiles'),
    ('order-management', 'Create and manage orders'),
    ('inventory-reservation', 'Reserve and release stock'),
    ('payment-authorization', 'Authorize and capture payments'),
    ('notification-delivery', 'Deliver customer notifications');

INSERT INTO microservices (
    service_name,
    bounded_context,
    owner_team_id,
    database_name
)
SELECT
    data.service_name,
    data.context_name,
    team.team_id,
    data.database_name
FROM (
    VALUES
        (
            'customer-service',
            'Customer Management',
            'Customer Platform',
            'customer_db'
        ),
        (
            'order-service',
            'Order Management',
            'Commerce Team',
            'order_db'
        ),
        (
            'inventory-service',
            'Inventory Management',
            'Supply Chain Team',
            'inventory_db'
        ),
        (
            'payment-service',
            'Payment Processing',
            'Financial Platform',
            'payment_db'
        ),
        (
            'notification-service',
            'Customer Communication',
            'Communication Team',
            'notification_db'
        )
) AS data(service_name, context_name, team_name, database_name)
JOIN teams team
    ON team.team_name = data.team_name;

INSERT INTO service_capabilities (
    service_id,
    capability_id
)
SELECT
    service.service_id,
    capability.capability_id
FROM (
    VALUES
        ('customer-service', 'customer-registration'),
        ('customer-service', 'customer-profiles'),
        ('order-service', 'order-management'),
        ('inventory-service', 'inventory-reservation'),
        ('payment-service', 'payment-authorization'),
        ('notification-service', 'notification-delivery')
) AS mapping(service_name, capability_name)
JOIN microservices service
    ON service.service_name = mapping.service_name
JOIN business_capabilities capability
    ON capability.capability_name = mapping.capability_name;

-- ==========================================================
-- 20. SERVICE DEPENDENCIES
-- ==========================================================

INSERT INTO service_dependencies (
    consumer_service_id,
    provider_service_id,
    communication,
    purpose
)
SELECT
    consumer.service_id,
    provider.service_id,
    data.communication::communication_type,
    data.purpose
FROM (
    VALUES
        (
            'order-service',
            'customer-service',
            'synchronous',
            'Validate customer identity'
        ),
        (
            'order-service',
            'inventory-service',
            'synchronous',
            'Reserve inventory'
        ),
        (
            'order-service',
            'payment-service',
            'synchronous',
            'Authorize payment'
        ),
        (
            'notification-service',
            'order-service',
            'asynchronous',
            'Receive order lifecycle events'
        )
) AS data(
    consumer_name,
    provider_name,
    communication,
    purpose
)
JOIN microservices consumer
    ON consumer.service_name = data.consumer_name
JOIN microservices provider
    ON provider.service_name = data.provider_name;

-- ==========================================================
-- 21. DATABASE RESOURCES
-- ==========================================================

INSERT INTO database_resources (
    service_id,
    resource_name,
    resource_type,
    sensitive
)
SELECT
    service_id,
    resource_name,
    'table',
    sensitive
FROM (
    VALUES
        ('customer-service', 'customers', TRUE),
        ('order-service', 'orders', FALSE),
        ('inventory-service', 'stock_items', FALSE),
        ('payment-service', 'payment_transactions', TRUE),
        ('notification-service', 'notification_logs', FALSE)
) AS data(service_name, resource_name, sensitive)
JOIN microservices service
    ON service.service_name = data.service_name;

-- ==========================================================
-- 22. API CONTRACTS
-- ==========================================================

INSERT INTO api_contracts (
    provider_service_id,
    consumer_service_id,
    endpoint,
    http_method,
    api_version,
    communication
)
SELECT
    provider.service_id,
    consumer.service_id,
    '/api/v1/customers/{id}',
    'GET',
    'v1',
    'synchronous'
FROM microservices provider
JOIN microservices consumer
    ON consumer.service_name = 'order-service'
WHERE provider.service_name = 'customer-service';

-- ==========================================================
-- 23. ARCHITECTURE POLICIES
-- ==========================================================

INSERT INTO architecture_policies (
    policy_name,
    description,
    enabled,
    max_dependencies
)
VALUES
    (
        'single-capability-owner',
        'Every business capability has one authoritative owner',
        TRUE,
        NULL
    ),
    (
        'dependency-limit',
        'Limit direct service dependencies',
        TRUE,
        4
    ),
    (
        'service-accountability',
        'Every service must have an accountable team',
        TRUE,
        NULL
    ),
    (
        'database-ownership',
        'Every database resource must have one owning service',
        TRUE,
        NULL
    );

-- ==========================================================
-- 24. SAMPLE DOMAIN EVENT
-- ==========================================================

SELECT record_domain_event(
    '11111111-1111-4111-8111-111111111001',
    'OrderCreated',
    (
        SELECT service_id
        FROM microservices
        WHERE service_name = 'order-service'
    ),
    '{
        "order_id": "ORD-1001",
        "customer_id": "CUS-101",
        "amount": 2500,
        "currency": "INR"
    }'::JSONB
);

-- ==========================================================
-- 25. SERVICE HEALTH DATA
-- ==========================================================

INSERT INTO service_health_checks (
    service_id,
    healthy,
    response_time_ms,
    details
)
SELECT
    service_id,
    TRUE,
    45,
    '{"region":"ap-south-1","instance":"instance-01"}'::JSONB
FROM microservices
WHERE status = 'active';

-- ==========================================================
-- 26. REPORTING VIEW
-- ==========================================================

CREATE OR REPLACE VIEW service_ownership_report AS
SELECT
    service.service_id,
    service.service_name,
    service.bounded_context,
    team.team_name AS owner_team,
    service.database_name,
    service.status,
    COUNT(DISTINCT capability.capability_id)
        AS capability_count,
    COUNT(DISTINCT dependency.dependency_id)
        AS dependency_count
FROM microservices service
JOIN teams team
    ON team.team_id = service.owner_team_id
LEFT JOIN service_capabilities mapping
    ON mapping.service_id = service.service_id
LEFT JOIN business_capabilities capability
    ON capability.capability_id = mapping.capability_id
LEFT JOIN service_dependencies dependency
    ON dependency.consumer_service_id = service.service_id
GROUP BY
    service.service_id,
    service.service_name,
    service.bounded_context,
    team.team_name,
    service.database_name,
    service.status;

-- ==========================================================
-- 27. DEPENDENCY REPORT
-- ==========================================================

CREATE OR REPLACE VIEW service_dependency_report AS
SELECT
    consumer.service_name AS consumer,
    provider.service_name AS provider,
    dependency.communication,
    dependency.purpose
FROM service_dependencies dependency
JOIN microservices consumer
    ON consumer.service_id = dependency.consumer_service_id
JOIN microservices provider
    ON provider.service_id = dependency.provider_service_id;

-- ==========================================================
-- 28. ARCHITECTURE POLICY EVALUATION
-- ==========================================================

CREATE OR REPLACE VIEW architecture_violations AS

SELECT
    service.service_name,
    'EXCESSIVE_DEPENDENCIES'::TEXT AS violation,
    COUNT(dependency.dependency_id)::TEXT AS actual_value
FROM microservices service
JOIN architecture_policies policy
    ON policy.policy_name = 'dependency-limit'
   AND policy.enabled
LEFT JOIN service_dependencies dependency
    ON dependency.consumer_service_id = service.service_id
GROUP BY
    service.service_name,
    policy.max_dependencies
HAVING
    COUNT(dependency.dependency_id) >
    COALESCE(policy.max_dependencies, 2147483647)

UNION ALL

SELECT
    service.service_name,
    'FAILED_SERVICE',
    service.status::TEXT
FROM microservices service
WHERE service.status = 'failed'

UNION ALL

SELECT
    service.service_name,
    'NO_OWNED_CAPABILITY',
    '0'
FROM microservices service
WHERE NOT EXISTS (
    SELECT 1
    FROM service_capabilities capability
    WHERE capability.service_id = service.service_id
);

-- ==========================================================
-- 29. AGGREGATED ARCHITECTURE REPORT
-- ==========================================================

CREATE OR REPLACE VIEW architecture_summary AS
SELECT
    COUNT(*) AS total_services,

    COUNT(*) FILTER (
        WHERE status = 'active'
    ) AS active_services,

    COUNT(*) FILTER (
        WHERE status = 'degraded'
    ) AS degraded_services,

    COUNT(*) FILTER (
        WHERE status = 'failed'
    ) AS failed_services,

    COUNT(DISTINCT owner_team_id) AS owning_teams

FROM microservices;

-- ==========================================================
-- 30. ELIGIBILITY FUNCTION
-- ==========================================================

CREATE OR REPLACE FUNCTION is_service_architecture_eligible(
    p_service_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    eligible BOOLEAN;
BEGIN
    SELECT
        service.status = 'active'
        AND EXISTS (
            SELECT 1
            FROM service_capabilities capability
            WHERE capability.service_id = service.service_id
        )
        AND NOT EXISTS (
            SELECT 1
            FROM architecture_violations violation
            WHERE violation.service_name = service.service_name
        )
    INTO eligible
    FROM microservices service
    WHERE service.service_id = p_service_id;

    RETURN COALESCE(eligible, FALSE);
END;
$$;

-- ==========================================================
-- 31. RETRIEVAL QUERIES
-- ==========================================================

SELECT *
FROM service_ownership_report
ORDER BY service_name;

SELECT *
FROM service_dependency_report
ORDER BY consumer, provider;

SELECT
    service_name,
    bounded_context,
    owner_team,
    database_name
FROM service_ownership_report
WHERE status = 'active';

-- ==========================================================
-- 32. VALIDATION QUERIES
-- ==========================================================

-- Services without capabilities.
SELECT service_name
FROM microservices service
WHERE NOT EXISTS (
    SELECT 1
    FROM service_capabilities mapping
    WHERE mapping.service_id = service.service_id
);

-- Resources without an accountable service owner.
SELECT resource_name
FROM database_resources
WHERE service_id IS NULL;

-- Consumers without registered API dependency.
SELECT
    contract.contract_id,
    consumer.service_name,
    provider.service_name
FROM api_contracts contract
JOIN microservices consumer
    ON consumer.service_id = contract.consumer_service_id
JOIN microservices provider
    ON provider.service_id = contract.provider_service_id
WHERE consumer.service_id <> provider.service_id
AND NOT EXISTS (
    SELECT 1
    FROM service_dependencies dependency
    WHERE dependency.consumer_service_id = consumer.service_id
      AND dependency.provider_service_id = provider.service_id
);

-- ==========================================================
-- 33. AGGREGATION QUERIES
-- ==========================================================

SELECT
    team.team_name,
    COUNT(service.service_id) AS service_count
FROM teams team
LEFT JOIN microservices service
    ON service.owner_team_id = team.team_id
GROUP BY team.team_id, team.team_name
ORDER BY service_count DESC;

SELECT
    communication,
    COUNT(*) AS dependency_count
FROM service_dependencies
GROUP BY communication;

SELECT
    source.service_name,
    COUNT(event.event_id) AS event_count
FROM microservices source
LEFT JOIN domain_events event
    ON event.source_service_id = source.service_id
GROUP BY source.service_id, source.service_name;

-- ==========================================================
-- 34. RECURSIVE DEPENDENCY ANALYSIS
-- ==========================================================

WITH RECURSIVE dependency_tree AS (

    SELECT
        consumer_service_id,
        provider_service_id,
        1 AS depth,
        ARRAY[
            consumer_service_id,
            provider_service_id
        ] AS path
    FROM service_dependencies

    UNION ALL

    SELECT
        tree.consumer_service_id,
        dependency.provider_service_id,
        tree.depth + 1,
        tree.path || dependency.provider_service_id
    FROM dependency_tree tree
    JOIN service_dependencies dependency
        ON dependency.consumer_service_id =
           tree.provider_service_id
    WHERE tree.depth < 20
      AND NOT dependency.provider_service_id = ANY(tree.path)
)
SELECT
    consumer.service_name AS root_service,
    provider.service_name AS downstream_service,
    MAX(tree.depth) AS dependency_depth
FROM dependency_tree tree
JOIN microservices consumer
    ON consumer.service_id = tree.consumer_service_id
JOIN microservices provider
    ON provider.service_id = tree.provider_service_id
GROUP BY consumer.service_name, provider.service_name
ORDER BY root_service, dependency_depth;

-- ==========================================================
-- 35. EVENT RETRIEVAL AND PROCESSING
-- ==========================================================

SELECT
    event_id,
    event_type,
    event_status,
    attempts,
    payload
FROM domain_events
WHERE event_status IN ('pending', 'failed')
ORDER BY created_at;

-- Idempotent event consumption.
SELECT consume_domain_event(
    '11111111-1111-4111-8111-111111111001',
    (
        SELECT service_id
        FROM microservices
        WHERE service_name = 'notification-service'
    )
);

-- A repeated call returns FALSE rather than creating
-- a duplicate consumption record.
SELECT consume_domain_event(
    '11111111-1111-4111-8111-111111111001',
    (
        SELECT service_id
        FROM microservices
        WHERE service_name = 'notification-service'
    )
);

-- ==========================================================
-- 36. EVENT STATUS TRANSITION
-- ==========================================================

CALL mark_event_published(
    '11111111-1111-4111-8111-111111111001'
);

-- ==========================================================
-- 37. ELIGIBILITY REPORT
-- ==========================================================

SELECT
    service_name,
    is_service_architecture_eligible(service_id)
        AS architecture_eligible
FROM microservices
ORDER BY service_name;

-- ==========================================================
-- 38. FAILURE CASE: OWNERSHIP CONFLICT
-- ==========================================================

DO $$
DECLARE
    customer_service_id BIGINT;
BEGIN
    SELECT service_id
    INTO customer_service_id
    FROM microservices
    WHERE service_name = 'customer-service';

    BEGIN
        INSERT INTO service_capabilities (
            service_id,
            capability_id
        )
        SELECT
            customer_service_id,
            capability_id
        FROM business_capabilities
        WHERE capability_name = 'order-management';

        RAISE NOTICE 'Unexpected ownership assignment';
    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE
                'Ownership conflict correctly rejected';
    END;
END;
$$;

-- ==========================================================
-- 39. FAILURE CASE: CIRCULAR DEPENDENCY
-- ==========================================================

DO $$
DECLARE
    customer_id BIGINT;
    order_id BIGINT;
BEGIN
    SELECT service_id INTO customer_id
    FROM microservices
    WHERE service_name = 'customer-service';

    SELECT service_id INTO order_id
    FROM microservices
    WHERE service_name = 'order-service';

    BEGIN
        INSERT INTO service_dependencies (
            consumer_service_id,
            provider_service_id,
            communication,
            purpose
        )
        VALUES (
            customer_id,
            order_id,
            'synchronous',
            'Intentional cycle test'
        );

        RAISE NOTICE 'Unexpected dependency insertion';

    EXCEPTION
        WHEN raise_exception THEN
            RAISE NOTICE
                'Circular dependency correctly rejected';
    END;
END;
$$;

-- ==========================================================
-- 40. FAILURE CASE: UNAUTHORIZED API DEPENDENCY
-- ==========================================================

DO $$
DECLARE
    payment_id BIGINT;
    notification_id BIGINT;
BEGIN
    SELECT service_id INTO payment_id
    FROM microservices
    WHERE service_name = 'payment-service';

    SELECT service_id INTO notification_id
    FROM microservices
    WHERE service_name = 'notification-service';

    BEGIN
        INSERT INTO api_contracts (
            provider_service_id,
            consumer_service_id,
            endpoint,
            http_method,
            api_version,
            communication
        )
        VALUES (
            payment_id,
            notification_id,
            '/api/v1/payments',
            'GET',
            'v1',
            'synchronous'
        );

        RAISE NOTICE 'Unexpected API registration';

    EXCEPTION
        WHEN raise_exception THEN
            RAISE NOTICE
                'Undeclared API dependency correctly rejected';
    END;
END;
$$;

-- ==========================================================
-- 41. FAILURE CASE: INVALID EVENT PAYLOAD
-- ==========================================================

DO $$
BEGIN
    BEGIN
        INSERT INTO domain_events (
            event_id,
            event_type,
            source_service_id,
            payload
        )
        VALUES (
            '11111111-1111-4111-8111-111111111099',
            'InvalidEvent',
            (
                SELECT service_id
                FROM microservices
                WHERE service_name = 'order-service'
            ),
            '[]'::JSONB
        );

        RAISE NOTICE 'Unexpected event insertion';

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE
                'Invalid event payload correctly rejected';
    END;
END;
$$;

-- ==========================================================
-- 42. REPORTING
-- ==========================================================

SELECT * FROM architecture_summary;

SELECT * FROM architecture_violations;

SELECT
    event_type,
    event_status,
    COUNT(*) AS event_count
FROM domain_events
GROUP BY event_type, event_status
ORDER BY event_type, event_status;

SELECT
    service.service_name,
    MAX(health.checked_at) AS last_health_check,
    BOOL_AND(health.healthy) AS all_recorded_checks_healthy,
    ROUND(AVG(health.response_time_ms), 2)
        AS average_response_time_ms
FROM microservices service
LEFT JOIN service_health_checks health
    ON health.service_id = service.service_id
GROUP BY service.service_id, service.service_name
ORDER BY service.service_name;

-- ==========================================================
-- 43. TRANSACTION HANDLING
-- ==========================================================

SAVEPOINT architecture_change;

-- A service status change is atomic within the transaction.
UPDATE microservices
SET status = 'degraded'
WHERE service_name = 'notification-service';

-- Restore the original state for this demonstration.
ROLLBACK TO SAVEPOINT architecture_change;

RELEASE SAVEPOINT architecture_change;

COMMIT;

/*
============================================================
PRODUCTION SECURITY AND OPERATING REQUIREMENTS

1. Give each microservice separate database credentials.
2. Enforce ownership through PostgreSQL roles and GRANT/REVOKE.
3. Do not treat this central architecture registry as a
   shared business database.
4. Use transactional outbox storage in the same transaction
   as the originating business state change.
5. Use a durable message broker for event distribution.
6. Implement retries with bounded backoff and dead-letter
   handling outside this metadata model.
7. Use idempotency keys for event consumers.
8. Monitor API latency, dependency failures and event lag.
9. Apply schema migration ownership independently.
10. Protect sensitive payloads and credentials.
11. Use distributed tracing and correlation identifiers.
12. Validate architecture rules in CI/CD pipelines.

The sample uses one PostgreSQL schema to demonstrate
relational architecture governance. It does not replace
database-per-service deployment isolation.
============================================================
*/
