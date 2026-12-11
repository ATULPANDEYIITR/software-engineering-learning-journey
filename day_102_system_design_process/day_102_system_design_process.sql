/*
===============================================================================
SYSTEM DESIGN PROCESS
FUNCTIONAL AND NON-FUNCTIONAL REQUIREMENTS
===============================================================================

Database: PostgreSQL 15+
Schema: system_design

Implements:
1. Stakeholder management
2. Functional requirements
3. Non-functional requirements
4. MoSCoW prioritization
5. Requirement dependencies
6. Acceptance criteria
7. Requirement lifecycle
8. Quality attribute measurements
9. Architecture decision records
10. Design risks
11. Capacity planning
12. Availability SLO calculations
13. Design readiness evaluation
14. Audit history
15. Reporting and traceability

Run using:
psql -U postgres -d postgres -f system_design.sql

The script is repeatable and recreates its own schema.
*/

BEGIN;

DROP SCHEMA IF EXISTS system_design CASCADE;

CREATE SCHEMA system_design;

SET search_path TO system_design, public;

-- ============================================================================
-- ENUMERATIONS
-- ============================================================================

CREATE TYPE requirement_type AS ENUM (
    'functional',
    'non_functional'
);

CREATE TYPE requirement_priority AS ENUM (
    'must',
    'should',
    'could',
    'wont'
);

CREATE TYPE requirement_status AS ENUM (
    'proposed',
    'approved',
    'implemented',
    'verified',
    'rejected'
);

CREATE TYPE quality_attribute AS ENUM (
    'performance',
    'availability',
    'security',
    'scalability',
    'reliability',
    'maintainability',
    'usability',
    'observability',
    'portability'
);

CREATE TYPE risk_level AS ENUM (
    'low',
    'medium',
    'high',
    'critical'
);

-- ============================================================================
-- STAKEHOLDERS
-- ============================================================================

CREATE TABLE stakeholders (
    stakeholder_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    stakeholder_code VARCHAR(30) NOT NULL UNIQUE,

    full_name VARCHAR(150) NOT NULL,

    role_name VARCHAR(100) NOT NULL,

    department VARCHAR(100) NOT NULL,

    influence_score SMALLINT NOT NULL
        CHECK (influence_score BETWEEN 1 AND 5),

    interest_score SMALLINT NOT NULL
        CHECK (interest_score BETWEEN 1 AND 5),

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT stakeholder_name_nonempty
        CHECK (LENGTH(TRIM(full_name)) > 0)
);

-- ============================================================================
-- SYSTEMS AND PROJECTS
-- ============================================================================

CREATE TABLE systems (
    system_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    system_code VARCHAR(40) NOT NULL UNIQUE,

    system_name VARCHAR(200) NOT NULL,

    business_domain VARCHAR(100) NOT NULL,

    description TEXT NOT NULL,

    lifecycle_status VARCHAR(30) NOT NULL DEFAULT 'design',

    owner_id BIGINT NOT NULL
        REFERENCES stakeholders(stakeholder_id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT system_status_valid
        CHECK (
            lifecycle_status IN (
                'discovery',
                'design',
                'development',
                'testing',
                'production',
                'retired'
            )
        )
);

-- ============================================================================
-- REQUIREMENTS
-- ============================================================================

CREATE TABLE requirements (
    requirement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    requirement_code VARCHAR(40) NOT NULL UNIQUE,

    system_id BIGINT NOT NULL
        REFERENCES systems(system_id)
        ON DELETE CASCADE,

    title VARCHAR(200) NOT NULL,

    description TEXT NOT NULL,

    type requirement_type NOT NULL,

    priority requirement_priority NOT NULL,

    status requirement_status NOT NULL DEFAULT 'proposed',

    quality_attribute quality_attribute,

    measurable_target TEXT,

    stakeholder_id BIGINT NOT NULL
        REFERENCES stakeholders(stakeholder_id),

    estimated_effort NUMERIC(10,2) NOT NULL DEFAULT 1,

    version INTEGER NOT NULL DEFAULT 1,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT requirement_title_nonempty
        CHECK (LENGTH(TRIM(title)) > 0),

    CONSTRAINT requirement_description_minimum
        CHECK (LENGTH(TRIM(description)) >= 10),

    CONSTRAINT requirement_effort_positive
        CHECK (estimated_effort > 0),

    CONSTRAINT requirement_version_positive
        CHECK (version > 0),

    CONSTRAINT functional_nfr_classification
        CHECK (
            (
                type = 'functional'
                AND quality_attribute IS NULL
                AND measurable_target IS NULL
            )
            OR
            (
                type = 'non_functional'
                AND quality_attribute IS NOT NULL
                AND measurable_target IS NOT NULL
                AND LENGTH(TRIM(measurable_target)) > 0
            )
        )
);

-- ============================================================================
-- ACCEPTANCE CRITERIA
-- ============================================================================

CREATE TABLE acceptance_criteria (
    criterion_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    criterion_number INTEGER NOT NULL,

    criterion_description TEXT NOT NULL,

    verification_method VARCHAR(50) NOT NULL,

    verified BOOLEAN NOT NULL DEFAULT FALSE,

    verified_at TIMESTAMPTZ,

    CONSTRAINT criterion_number_positive
        CHECK (criterion_number > 0),

    CONSTRAINT criterion_unique_per_requirement
        UNIQUE(requirement_id, criterion_number),

    CONSTRAINT criterion_description_nonempty
        CHECK (LENGTH(TRIM(criterion_description)) > 0),

    CONSTRAINT verification_method_valid
        CHECK (
            verification_method IN (
                'unit_test',
                'integration_test',
                'load_test',
                'security_test',
                'manual_test',
                'inspection',
                'monitoring'
            )
        ),

    CONSTRAINT verification_timestamp_consistent
        CHECK (
            (verified = FALSE AND verified_at IS NULL)
            OR
            (verified = TRUE AND verified_at IS NOT NULL)
        )
);

-- ============================================================================
-- REQUIREMENT DEPENDENCIES
-- ============================================================================

CREATE TABLE requirement_dependencies (
    requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    depends_on_requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    dependency_reason TEXT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (
        requirement_id,
        depends_on_requirement_id
    ),

    CONSTRAINT no_self_dependency
        CHECK (requirement_id <> depends_on_requirement_id)
);

CREATE INDEX idx_requirement_dependencies_reverse
    ON requirement_dependencies(depends_on_requirement_id);

-- ============================================================================
-- QUALITY ATTRIBUTE MEASUREMENTS
-- ============================================================================

CREATE TABLE quality_measurements (
    measurement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    attribute quality_attribute NOT NULL,

    target_value NUMERIC(18,4) NOT NULL,

    actual_value NUMERIC(18,4) NOT NULL,

    unit VARCHAR(30) NOT NULL,

    comparison_direction VARCHAR(10) NOT NULL,

    measured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    environment VARCHAR(30) NOT NULL,

    CONSTRAINT target_nonnegative
        CHECK (target_value >= 0),

    CONSTRAINT actual_nonnegative
        CHECK (actual_value >= 0),

    CONSTRAINT comparison_direction_valid
        CHECK (comparison_direction IN ('minimum', 'maximum')),

    CONSTRAINT environment_valid
        CHECK (
            environment IN (
                'development',
                'testing',
                'staging',
                'production'
            )
        )
);

CREATE INDEX idx_quality_requirement_time
    ON quality_measurements(requirement_id, measured_at DESC);

CREATE INDEX idx_quality_attribute_time
    ON quality_measurements(attribute, measured_at DESC);

-- ============================================================================
-- ARCHITECTURE DECISION RECORDS
-- ============================================================================

CREATE TABLE architecture_decisions (
    decision_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    system_id BIGINT NOT NULL
        REFERENCES systems(system_id)
        ON DELETE CASCADE,

    decision_code VARCHAR(40) NOT NULL,

    title VARCHAR(200) NOT NULL,

    context TEXT NOT NULL,

    decision_text TEXT NOT NULL,

    consequences TEXT NOT NULL,

    alternatives JSONB NOT NULL DEFAULT '[]'::JSONB,

    status VARCHAR(20) NOT NULL DEFAULT 'accepted',

    decided_by BIGINT NOT NULL
        REFERENCES stakeholders(stakeholder_id),

    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(system_id, decision_code),

    CONSTRAINT decision_status_valid
        CHECK (
            status IN (
                'proposed',
                'accepted',
                'superseded',
                'rejected'
            )
        ),

    CONSTRAINT alternatives_array
        CHECK (jsonb_typeof(alternatives) = 'array')
);

CREATE TABLE decision_requirements (
    decision_id BIGINT NOT NULL
        REFERENCES architecture_decisions(decision_id)
        ON DELETE CASCADE,

    requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    PRIMARY KEY(decision_id, requirement_id)
);

-- ============================================================================
-- RISK REGISTER
-- ============================================================================

CREATE TABLE design_risks (
    risk_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    system_id BIGINT NOT NULL
        REFERENCES systems(system_id)
        ON DELETE CASCADE,

    risk_code VARCHAR(40) NOT NULL,

    description TEXT NOT NULL,

    probability SMALLINT NOT NULL
        CHECK (probability BETWEEN 1 AND 5),

    impact SMALLINT NOT NULL
        CHECK (impact BETWEEN 1 AND 5),

    mitigation TEXT NOT NULL,

    status VARCHAR(20) NOT NULL DEFAULT 'open',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(system_id, risk_code),

    CONSTRAINT risk_status_valid
        CHECK (
            status IN (
                'open',
                'mitigating',
                'accepted',
                'closed'
            )
        )
);

-- ============================================================================
-- CAPACITY PLANNING
-- ============================================================================

CREATE TABLE capacity_scenarios (
    capacity_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    system_id BIGINT NOT NULL
        REFERENCES systems(system_id)
        ON DELETE CASCADE,

    scenario_name VARCHAR(100) NOT NULL,

    daily_active_users BIGINT NOT NULL
        CHECK (daily_active_users > 0),

    requests_per_user BIGINT NOT NULL
        CHECK (requests_per_user > 0),

    peak_multiplier NUMERIC(8,2) NOT NULL
        CHECK (peak_multiplier >= 1),

    average_latency_ms NUMERIC(12,2) NOT NULL
        CHECK (average_latency_ms > 0),

    target_utilization NUMERIC(5,4) NOT NULL
        CHECK (
            target_utilization > 0
            AND target_utilization <= 1
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(system_id, scenario_name)
);

-- ============================================================================
-- AVAILABILITY TARGETS
-- ============================================================================

CREATE TABLE availability_targets (
    availability_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    system_id BIGINT NOT NULL
        REFERENCES systems(system_id)
        ON DELETE CASCADE,

    target_percentage NUMERIC(7,4) NOT NULL
        CHECK (
            target_percentage >= 0
            AND target_percentage <= 100
        ),

    measurement_period_days INTEGER NOT NULL DEFAULT 30
        CHECK (measurement_period_days > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- AUDIT HISTORY
-- ============================================================================

CREATE TABLE requirement_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    requirement_id BIGINT NOT NULL
        REFERENCES requirements(requirement_id)
        ON DELETE CASCADE,

    old_status requirement_status,

    new_status requirement_status NOT NULL,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    database_user TEXT NOT NULL DEFAULT CURRENT_USER,

    revision INTEGER NOT NULL
);

CREATE INDEX idx_requirement_audit_history
    ON requirement_audit(requirement_id, changed_at DESC);

-- ============================================================================
-- REQUIREMENT UPDATE TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION update_requirement_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();

    IF OLD.status IS DISTINCT FROM NEW.status THEN
        NEW.version := OLD.version + 1;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_requirement_metadata
BEFORE UPDATE ON requirements
FOR EACH ROW
EXECUTE FUNCTION update_requirement_metadata();

-- ============================================================================
-- REQUIREMENT STATUS AUDIT TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION audit_requirement_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status THEN
        INSERT INTO requirement_audit (
            requirement_id,
            old_status,
            new_status,
            revision
        )
        VALUES (
            NEW.requirement_id,
            OLD.status,
            NEW.status,
            NEW.version
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_requirement_status_audit
AFTER UPDATE ON requirements
FOR EACH ROW
EXECUTE FUNCTION audit_requirement_status();

-- ============================================================================
-- STATE TRANSITION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION transition_requirement(
    p_requirement_id BIGINT,
    p_next_status requirement_status
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    current_status requirement_status;
    allowed BOOLEAN := FALSE;
BEGIN
    SELECT status
    INTO current_status
    FROM requirements
    WHERE requirement_id = p_requirement_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown requirement ID: %',
            p_requirement_id;
    END IF;

    allowed := CASE current_status
        WHEN 'proposed' THEN
            p_next_status IN ('approved', 'rejected')
        WHEN 'approved' THEN
            p_next_status IN ('implemented', 'rejected')
        WHEN 'implemented' THEN
            p_next_status IN ('verified', 'approved')
        WHEN 'verified' THEN
            FALSE
        WHEN 'rejected' THEN
            p_next_status = 'proposed'
        ELSE FALSE
    END;

    IF NOT allowed THEN
        RAISE EXCEPTION
            'Invalid transition from % to %',
            current_status,
            p_next_status;
    END IF;

    UPDATE requirements
    SET status = p_next_status
    WHERE requirement_id = p_requirement_id;
END;
$$;

-- ============================================================================
-- DEPENDENCY VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION validate_requirement_dependencies(
    p_requirement_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    invalid_dependency BIGINT;
BEGIN
    WITH RECURSIVE dependency_tree AS (
        SELECT
            d.depends_on_requirement_id AS node_id,
            ARRAY[
                d.requirement_id,
                d.depends_on_requirement_id
            ]::BIGINT[] AS visited,
            FALSE AS cycle_detected
        FROM requirement_dependencies d
        WHERE d.requirement_id = p_requirement_id

        UNION ALL

        SELECT
            d.depends_on_requirement_id,
            dt.visited || d.depends_on_requirement_id,
            d.depends_on_requirement_id = ANY(dt.visited)
        FROM dependency_tree dt
        JOIN requirement_dependencies d
            ON d.requirement_id = dt.node_id
        WHERE NOT dt.cycle_detected
    )
    SELECT node_id
    INTO invalid_dependency
    FROM dependency_tree
    WHERE cycle_detected
    LIMIT 1;

    IF invalid_dependency IS NOT NULL THEN
        RAISE EXCEPTION
            'Circular dependency detected involving requirement %',
            invalid_dependency;
    END IF;

    RETURN TRUE;
END;
$$;

-- ============================================================================
-- QUALITY EVALUATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION evaluate_quality_measurement(
    p_measurement_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    measurement quality_measurements%ROWTYPE;
BEGIN
    SELECT *
    INTO measurement
    FROM quality_measurements
    WHERE measurement_id = p_measurement_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Unknown quality measurement: %',
            p_measurement_id;
    END IF;

    RETURN CASE measurement.comparison_direction
        WHEN 'minimum' THEN
            measurement.actual_value >= measurement.target_value
        WHEN 'maximum' THEN
            measurement.actual_value <= measurement.target_value
    END;
END;
$$;

-- ============================================================================
-- CAPACITY CALCULATION
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_capacity(
    p_capacity_id BIGINT
)
RETURNS TABLE (
    daily_requests NUMERIC,
    average_rps NUMERIC,
    peak_rps NUMERIC,
    estimated_concurrency NUMERIC,
    recommended_concurrency NUMERIC
)
LANGUAGE plpgsql
AS $$
DECLARE
    scenario capacity_scenarios%ROWTYPE;
BEGIN
    SELECT *
    INTO scenario
    FROM capacity_scenarios
    WHERE capacity_id = p_capacity_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Unknown capacity scenario: %',
            p_capacity_id;
    END IF;

    RETURN QUERY
    WITH calculations AS (
        SELECT
            scenario.daily_active_users::NUMERIC
                * scenario.requests_per_user AS daily_count
    ),
    rates AS (
        SELECT
            daily_count,
            daily_count / 86400.0 AS average_rate
        FROM calculations
    ),
    peaks AS (
        SELECT
            daily_count,
            average_rate,
            average_rate * scenario.peak_multiplier AS peak_rate
        FROM rates
    )
    SELECT
        daily_count,
        ROUND(average_rate, 4),
        ROUND(peak_rate, 4),
        CEIL(
            peak_rate * scenario.average_latency_ms / 1000.0
        ),
        CEIL(
            (
                peak_rate * scenario.average_latency_ms / 1000.0
            ) / scenario.target_utilization
        )
    FROM peaks;
END;
$$;

-- ============================================================================
-- AVAILABILITY DOWNTIME BUDGET
-- ============================================================================

CREATE OR REPLACE FUNCTION calculate_downtime_budget(
    p_availability NUMERIC,
    p_period_days INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_availability < 0 OR p_availability > 100 THEN
        RAISE EXCEPTION 'Availability must be between 0 and 100';
    END IF;

    IF p_period_days <= 0 THEN
        RAISE EXCEPTION 'Period must be positive';
    END IF;

    RETURN ROUND(
        p_period_days * 1440.0 *
        (1 - p_availability / 100.0),
        4
    );
END;
$$;

-- ============================================================================
-- RISK EVALUATION
-- ============================================================================

CREATE OR REPLACE FUNCTION evaluate_risk_level(
    p_probability INTEGER,
    p_impact INTEGER
)
RETURNS risk_level
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    risk_score INTEGER;
BEGIN
    IF p_probability NOT BETWEEN 1 AND 5
       OR p_impact NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Probability and impact must be between 1 and 5';
    END IF;

    risk_score := p_probability * p_impact;

    RETURN CASE
        WHEN risk_score >= 20 THEN 'critical'::risk_level
        WHEN risk_score >= 15 THEN 'high'::risk_level
        WHEN risk_score >= 8 THEN 'medium'::risk_level
        ELSE 'low'::risk_level
    END;
END;
$$;

-- ============================================================================
-- REPORTING VIEWS
-- ============================================================================

CREATE VIEW requirement_register AS
SELECT
    r.requirement_id,
    r.requirement_code,
    s.system_code,
    s.system_name,
    r.title,
    r.type,
    r.priority,
    r.status,
    r.quality_attribute,
    r.measurable_target,
    st.full_name AS stakeholder,
    r.estimated_effort,
    r.version,
    r.created_at,
    r.updated_at
FROM requirements r
JOIN systems s
    ON s.system_id = r.system_id
JOIN stakeholders st
    ON st.stakeholder_id = r.stakeholder_id;

CREATE VIEW requirement_coverage AS
SELECT
    r.requirement_id,
    r.requirement_code,
    COUNT(ac.criterion_id) AS total_criteria,
    COUNT(ac.criterion_id) FILTER (
        WHERE ac.verified
    ) AS verified_criteria,
    CASE
        WHEN COUNT(ac.criterion_id) = 0 THEN 0
        ELSE ROUND(
            100.0 *
            COUNT(ac.criterion_id) FILTER (WHERE ac.verified)
            / COUNT(ac.criterion_id),
            2
        )
    END AS verification_percentage
FROM requirements r
LEFT JOIN acceptance_criteria ac
    ON ac.requirement_id = r.requirement_id
GROUP BY r.requirement_id, r.requirement_code;

CREATE VIEW system_requirement_summary AS
SELECT
    s.system_id,
    s.system_code,
    s.system_name,
    COUNT(r.requirement_id) AS total_requirements,
    COUNT(r.requirement_id) FILTER (
        WHERE r.type = 'functional'
    ) AS functional_requirements,
    COUNT(r.requirement_id) FILTER (
        WHERE r.type = 'non_functional'
    ) AS non_functional_requirements,
    COUNT(r.requirement_id) FILTER (
        WHERE r.priority = 'must'
    ) AS mandatory_requirements,
    COUNT(r.requirement_id) FILTER (
        WHERE r.status = 'approved'
    ) AS approved_requirements
FROM systems s
LEFT JOIN requirements r
    ON r.system_id = s.system_id
GROUP BY s.system_id, s.system_code, s.system_name;

-- ============================================================================
-- DESIGN READINESS REPORT
-- ============================================================================

CREATE VIEW design_readiness AS
SELECT
    s.system_id,
    s.system_code,
    s.system_name,

    COUNT(r.requirement_id) AS total_requirements,

    COUNT(r.requirement_id) FILTER (
        WHERE r.status IN (
            'approved',
            'implemented',
            'verified'
        )
    ) AS approved_requirements,

    COUNT(r.requirement_id) FILTER (
        WHERE r.type = 'functional'
    ) AS functional_requirements,

    COUNT(r.requirement_id) FILTER (
        WHERE r.type = 'non_functional'
    ) AS non_functional_requirements,

    COUNT(r.requirement_id) FILTER (
        WHERE r.type = 'non_functional'
          AND r.measurable_target IS NOT NULL
    ) AS measurable_nfrs,

    COUNT(DISTINCT ad.decision_id) AS architecture_decisions,

    (
        COUNT(r.requirement_id) > 0
        AND COUNT(r.requirement_id) FILTER (
            WHERE r.status IN (
                'approved',
                'implemented',
                'verified'
            )
        ) = COUNT(r.requirement_id)
        AND COUNT(r.requirement_id) FILTER (
            WHERE r.type = 'non_functional'
              AND r.measurable_target IS NOT NULL
        ) = COUNT(r.requirement_id) FILTER (
            WHERE r.type = 'non_functional'
        )
        AND COUNT(DISTINCT ad.decision_id) > 0
    ) AS structurally_ready

FROM systems s

LEFT JOIN requirements r
    ON r.system_id = s.system_id

LEFT JOIN architecture_decisions ad
    ON ad.system_id = s.system_id
   AND ad.status = 'accepted'

GROUP BY s.system_id, s.system_code, s.system_name;

-- ============================================================================
-- SAMPLE DATA
-- ============================================================================

INSERT INTO stakeholders (
    stakeholder_code,
    full_name,
    role_name,
    department,
    influence_score,
    interest_score
)
VALUES
(
    'ST-001',
    'Aarav Sharma',
    'Product Owner',
    'Product',
    5,
    5
),
(
    'ST-002',
    'Meera Singh',
    'Solution Architect',
    'Engineering',
    5,
    4
),
(
    'ST-003',
    'Kabir Verma',
    'Security Engineer',
    'Security',
    4,
    5
),
(
    'ST-004',
    'Ananya Rao',
    'Operations Manager',
    'Operations',
    4,
    4
),
(
    'ST-005',
    'Rohan Gupta',
    'Business Analyst',
    'Business',
    3,
    5
);

INSERT INTO systems (
    system_code,
    system_name,
    business_domain,
    description,
    lifecycle_status,
    owner_id
)
SELECT
    'SYS-ORDER-001',
    'Enterprise Order Management System',
    'E-Commerce',
    'An enterprise platform for secure order submission and processing.',
    'design',
    stakeholder_id
FROM stakeholders
WHERE stakeholder_code = 'ST-001';

-- ============================================================================
-- FUNCTIONAL REQUIREMENTS
-- ============================================================================

INSERT INTO requirements (
    requirement_code,
    system_id,
    title,
    description,
    type,
    priority,
    status,
    stakeholder_id,
    estimated_effort
)
SELECT
    v.requirement_code,
    s.system_id,
    v.title,
    v.description,
    'functional',
    v.priority::requirement_priority,
    'proposed',
    st.stakeholder_id,
    v.effort
FROM (
    VALUES
    (
        'FR-001',
        'User authentication',
        'Users must authenticate before accessing protected resources.',
        'must',
        'ST-003',
        8.0
    ),
    (
        'FR-002',
        'Order processing',
        'Authenticated customers must be able to submit orders.',
        'must',
        'ST-001',
        13.0
    ),
    (
        'FR-003',
        'Order tracking',
        'Customers must retrieve their own order history.',
        'should',
        'ST-001',
        5.0
    ),
    (
        'FR-004',
        'Order cancellation',
        'Customers may cancel eligible orders before dispatch.',
        'could',
        'ST-005',
        5.0
    )
) AS v(
    requirement_code,
    title,
    description,
    priority,
    stakeholder_code,
    effort
)
CROSS JOIN systems s
JOIN stakeholders st
    ON st.stakeholder_code = v.stakeholder_code
WHERE s.system_code = 'SYS-ORDER-001';

-- ============================================================================
-- NON-FUNCTIONAL REQUIREMENTS
-- ============================================================================

INSERT INTO requirements (
    requirement_code,
    system_id,
    title,
    description,
    type,
    priority,
    quality_attribute,
    measurable_target,
    stakeholder_id,
    estimated_effort
)
SELECT
    v.requirement_code,
    s.system_id,
    v.title,
    v.description,
    'non_functional',
    v.priority::requirement_priority,
    v.attribute::quality_attribute,
    v.target,
    st.stakeholder_id,
    v.effort
FROM (
    VALUES
    (
        'NFR-001',
        'API response latency',
        'The order API must maintain predictable response latency.',
        'must',
        'performance',
        'p95 latency <= 200 ms at 1000 RPS',
        'ST-002',
        8.0
    ),
    (
        'NFR-002',
        'Service availability',
        'The production order service must meet its availability target.',
        'must',
        'availability',
        'Monthly availability >= 99.95%',
        'ST-004',
        13.0
    ),
    (
        'NFR-003',
        'Transport security',
        'External service communication must use encrypted transport.',
        'must',
        'security',
        'TLS 1.2 or higher',
        'ST-003',
        5.0
    ),
    (
        'NFR-004',
        'Horizontal scalability',
        'The system must support increasing order processing workloads.',
        'should',
        'scalability',
        'Support three times baseline traffic',
        'ST-002',
        13.0
    ),
    (
        'NFR-005',
        'Operational observability',
        'The service must expose useful operational measurements.',
        'should',
        'observability',
        'Centralized logs, metrics and distributed traces',
        'ST-004',
        5.0
    )
) AS v(
    requirement_code,
    title,
    description,
    priority,
    attribute,
    target,
    stakeholder_code,
    effort
)
CROSS JOIN systems s
JOIN stakeholders st
    ON st.stakeholder_code = v.stakeholder_code
WHERE s.system_code = 'SYS-ORDER-001';

-- ============================================================================
-- ACCEPTANCE CRITERIA
-- ============================================================================

INSERT INTO acceptance_criteria (
    requirement_id,
    criterion_number,
    criterion_description,
    verification_method
)
SELECT
    r.requirement_id,
    v.criterion_number,
    v.description,
    v.method
FROM (
    VALUES
    ('FR-001', 1, 'Valid credentials create an authenticated session.', 'integration_test'),
    ('FR-001', 2, 'Invalid credentials are rejected.', 'security_test'),
    ('FR-002', 1, 'Valid orders are persisted.', 'integration_test'),
    ('FR-002', 2, 'Duplicate idempotency keys do not create duplicate orders.', 'integration_test'),
    ('FR-003', 1, 'Order history is paginated.', 'integration_test'),
    ('FR-003', 2, 'Users cannot retrieve another user orders.', 'security_test'),
    ('NFR-001', 1, 'p95 response latency remains below 200 milliseconds at target load.', 'load_test'),
    ('NFR-001', 2, 'Peak traffic is included in performance testing.', 'load_test'),
    ('NFR-002', 1, 'Monthly availability is measured.', 'monitoring'),
    ('NFR-002', 2, 'Recovery procedures are tested.', 'manual_test'),
    ('NFR-003', 1, 'External communication uses TLS.', 'security_test'),
    ('NFR-003', 2, 'Certificate validation is enforced.', 'security_test'),
    ('NFR-004', 1, 'Application instances can scale horizontally.', 'load_test'),
    ('NFR-004', 2, 'Shared state does not prevent horizontal scaling.', 'integration_test'),
    ('NFR-005', 1, 'Application logs are centrally available.', 'inspection'),
    ('NFR-005', 2, 'Service metrics and traces are collected.', 'monitoring')
) AS v(
    requirement_code,
    criterion_number,
    description,
    method
)
JOIN requirements r
    ON r.requirement_code = v.requirement_code;

-- ============================================================================
-- REQUIREMENT DEPENDENCIES
-- ============================================================================

INSERT INTO requirement_dependencies (
    requirement_id,
    depends_on_requirement_id,
    dependency_reason
)
SELECT
    source.requirement_id,
    target.requirement_id,
    v.reason
FROM (
    VALUES
    (
        'FR-002',
        'FR-001',
        'Order submission requires an authenticated user.'
    ),
    (
        'FR-003',
        'FR-001',
        'Order history requires authenticated access.'
    ),
    (
        'FR-003',
        'FR-002',
        'Order tracking depends on order creation.'
    )
) AS v(source_code, target_code, reason)
JOIN requirements source
    ON source.requirement_code = v.source_code
JOIN requirements target
    ON target.requirement_code = v.target_code;

-- ============================================================================
-- ARCHITECTURE DECISIONS
-- ============================================================================

INSERT INTO architecture_decisions (
    system_id,
    decision_code,
    title,
    context,
    decision_text,
    consequences,
    alternatives,
    status,
    decided_by
)
SELECT
    s.system_id,
    v.decision_code,
    v.title,
    v.context,
    v.decision_text,
    v.consequences,
    v.alternatives::JSONB,
    'accepted',
    st.stakeholder_id
FROM (
    VALUES
    (
        'ADR-001',
        'Stateless application services',
        'Application instances must scale independently.',
        'Use stateless application instances with centralized session management.',
        'Independent horizontal scaling; centralized session infrastructure needs monitoring.',
        '["Local in-memory sessions","Single application instance"]'::TEXT,
        'ST-002'
    ),
    (
        'ADR-002',
        'Transactional relational persistence',
        'Order processing requires consistent durable writes.',
        'Use PostgreSQL transactions and unique idempotency keys.',
        'ACID integrity; database capacity and connection usage need monitoring.',
        '["Non-transactional document persistence","In-memory storage"]'::TEXT,
        'ST-002'
    )
) AS v(
    decision_code,
    title,
    context,
    decision_text,
    consequences,
    alternatives,
    stakeholder_code
)
CROSS JOIN systems s
JOIN stakeholders st
    ON st.stakeholder_code = v.stakeholder_code
WHERE s.system_code = 'SYS-ORDER-001';

INSERT INTO decision_requirements (
    decision_id,
    requirement_id
)
SELECT
    ad.decision_id,
    r.requirement_id
FROM (
    VALUES
    ('ADR-001', 'FR-001'),
    ('ADR-001', 'NFR-004'),
    ('ADR-002', 'FR-002'),
    ('ADR-002', 'NFR-002')
) AS v(decision_code, requirement_code)
JOIN architecture_decisions ad
    ON ad.decision_code = v.decision_code
JOIN requirements r
    ON r.requirement_code = v.requirement_code;

-- ============================================================================
-- QUALITY MEASUREMENTS
-- ============================================================================

INSERT INTO quality_measurements (
    requirement_id,
    attribute,
    target_value,
    actual_value,
    unit,
    comparison_direction,
    environment
)
SELECT
    r.requirement_id,
    v.attribute::quality_attribute,
    v.target,
    v.actual,
    v.unit,
    v.direction,
    'testing'
FROM (
    VALUES
    ('NFR-001', 'performance', 200.0, 185.0, 'ms', 'maximum'),
    ('NFR-002', 'availability', 99.95, 99.97, '%', 'minimum'),
    ('NFR-004', 'scalability', 3.0, 3.5, 'x', 'minimum')
) AS v(
    requirement_code,
    attribute,
    target,
    actual,
    unit,
    direction
)
JOIN requirements r
    ON r.requirement_code = v.requirement_code;

-- Demonstrate a failed quality measurement.
INSERT INTO quality_measurements (
    requirement_id,
    attribute,
    target_value,
    actual_value,
    unit,
    comparison_direction,
    environment
)
SELECT
    requirement_id,
    'performance',
    200,
    350,
    'ms',
    'maximum',
    'testing'
FROM requirements
WHERE requirement_code = 'NFR-001';

-- ============================================================================
-- CAPACITY SCENARIOS
-- ============================================================================

INSERT INTO capacity_scenarios (
    system_id,
    scenario_name,
    daily_active_users,
    requests_per_user,
    peak_multiplier,
    average_latency_ms,
    target_utilization
)
SELECT
    system_id,
    'Baseline peak workload',
    100000,
    20,
    5,
    200,
    0.70
FROM systems
WHERE system_code = 'SYS-ORDER-001';

INSERT INTO capacity_scenarios (
    system_id,
    scenario_name,
    daily_active_users,
    requests_per_user,
    peak_multiplier,
    average_latency_ms,
    target_utilization
)
SELECT
    system_id,
    'Growth workload',
    300000,
    20,
    5,
    200,
    0.70
FROM systems
WHERE system_code = 'SYS-ORDER-001';

-- ============================================================================
-- AVAILABILITY TARGET
-- ============================================================================

INSERT INTO availability_targets (
    system_id,
    target_percentage,
    measurement_period_days
)
SELECT
    system_id,
    99.95,
    30
FROM systems
WHERE system_code = 'SYS-ORDER-001';

-- ============================================================================
-- RISK RECORDS
-- ============================================================================

INSERT INTO design_risks (
    system_id,
    risk_code,
    description,
    probability,
    impact,
    mitigation
)
SELECT
    system_id,
    v.risk_code,
    v.description,
    v.probability,
    v.impact,
    v.mitigation
FROM (
    VALUES
    (
        'R-001',
        'Database saturation during traffic spikes.',
        4,
        5,
        'Use connection pooling, capacity testing and query monitoring.'
    ),
    (
        'R-002',
        'Unauthorized access to customer information.',
        3,
        5,
        'Enforce authorization, encryption and audit logging.'
    ),
    (
        'R-003',
        'Insufficient operational visibility.',
        3,
        3,
        'Implement centralized logs, metrics and distributed tracing.'
    )
) AS v(
    risk_code,
    description,
    probability,
    impact,
    mitigation
)
CROSS JOIN systems s
WHERE s.system_code = 'SYS-ORDER-001';

COMMIT;

-- ============================================================================
-- WORKFLOW PROCESSING
-- ============================================================================
-- Locking and state transitions are performed within one transaction.
-- Invalid transitions cause the transaction to fail.

BEGIN;

UPDATE requirements
SET status = 'approved'
WHERE requirement_code IN (
    'FR-001',
    'FR-002',
    'FR-003',
    'NFR-001',
    'NFR-002',
    'NFR-003',
    'NFR-004',
    'NFR-005'
);

COMMIT;

-- ============================================================================
-- RETRIEVAL: FUNCTIONAL REQUIREMENTS
-- ============================================================================

SELECT
    requirement_code,
    title,
    priority,
    status,
    stakeholder
FROM requirement_register
WHERE type = 'functional'
ORDER BY
    CASE priority
        WHEN 'must' THEN 1
        WHEN 'should' THEN 2
        WHEN 'could' THEN 3
        WHEN 'wont' THEN 4
    END,
    requirement_code;

-- ============================================================================
-- RETRIEVAL: NON-FUNCTIONAL REQUIREMENTS
-- ============================================================================

SELECT
    requirement_code,
    title,
    quality_attribute,
    measurable_target,
    priority
FROM requirement_register
WHERE type = 'non_functional'
ORDER BY quality_attribute;

-- ============================================================================
-- REQUIREMENT TRACEABILITY
-- ============================================================================

SELECT
    source.requirement_code,
    source.title,
    target.requirement_code AS dependency,
    d.dependency_reason
FROM requirement_dependencies d
JOIN requirements source
    ON source.requirement_id = d.requirement_id
JOIN requirements target
    ON target.requirement_id = d.depends_on_requirement_id
ORDER BY source.requirement_code;

-- ============================================================================
-- ACCEPTANCE CRITERIA COVERAGE
-- ============================================================================

SELECT *
FROM requirement_coverage
ORDER BY requirement_code;

-- ============================================================================
-- QUALITY EVALUATION
-- ============================================================================

SELECT
    r.requirement_code,
    qm.attribute,
    qm.target_value,
    qm.actual_value,
    qm.unit,
    qm.comparison_direction,
    CASE
        WHEN qm.comparison_direction = 'minimum'
             AND qm.actual_value >= qm.target_value
            THEN 'PASS'
        WHEN qm.comparison_direction = 'maximum'
             AND qm.actual_value <= qm.target_value
            THEN 'PASS'
        ELSE 'FAIL'
    END AS evaluation
FROM quality_measurements qm
JOIN requirements r
    ON r.requirement_id = qm.requirement_id
ORDER BY r.requirement_code, qm.measured_at;

-- ============================================================================
-- QUALITY FAILURE AGGREGATION
-- ============================================================================

SELECT
    attribute,
    COUNT(*) AS measurements,
    COUNT(*) FILTER (
        WHERE
            (
                comparison_direction = 'minimum'
                AND actual_value >= target_value
            )
            OR
            (
                comparison_direction = 'maximum'
                AND actual_value <= target_value
            )
    ) AS passed,
    COUNT(*) FILTER (
        WHERE
            (
                comparison_direction = 'minimum'
                AND actual_value < target_value
            )
            OR
            (
                comparison_direction = 'maximum'
                AND actual_value > target_value
            )
    ) AS failed
FROM quality_measurements
GROUP BY attribute
ORDER BY attribute;

-- ============================================================================
-- CAPACITY PLANNING REPORT
-- ============================================================================

SELECT
    c.scenario_name,
    capacity.daily_requests,
    capacity.average_rps,
    capacity.peak_rps,
    capacity.estimated_concurrency,
    capacity.recommended_concurrency
FROM capacity_scenarios c
CROSS JOIN LATERAL calculate_capacity(c.capacity_id) capacity
ORDER BY c.scenario_name;

-- ============================================================================
-- AVAILABILITY REPORT
-- ============================================================================

SELECT
    s.system_code,
    a.target_percentage,
    a.measurement_period_days,
    calculate_downtime_budget(
        a.target_percentage,
        a.measurement_period_days
    ) AS permitted_downtime_minutes
FROM availability_targets a
JOIN systems s
    ON s.system_id = a.system_id;

-- ============================================================================
-- RISK REPORT
-- ============================================================================

SELECT
    risk_code,
    description,
    probability,
    impact,
    probability * impact AS risk_score,
    evaluate_risk_level(
        probability,
        impact
    ) AS evaluated_level,
    mitigation
FROM design_risks
ORDER BY probability * impact DESC;

-- ============================================================================
-- ARCHITECTURE DECISION TRACEABILITY
-- ============================================================================

SELECT
    ad.decision_code,
    ad.title,
    r.requirement_code,
    r.title AS related_requirement
FROM architecture_decisions ad
JOIN decision_requirements dr
    ON dr.decision_id = ad.decision_id
JOIN requirements r
    ON r.requirement_id = dr.requirement_id
ORDER BY ad.decision_code, r.requirement_code;

-- ============================================================================
-- DESIGN READINESS
-- ============================================================================

SELECT *
FROM design_readiness
ORDER BY system_code;

-- ============================================================================
-- PRIORITY AGGREGATION
-- ============================================================================

SELECT
    type,
    priority,
    COUNT(*) AS requirement_count,
    SUM(estimated_effort) AS total_effort
FROM requirements
GROUP BY type, priority
ORDER BY type, priority;

-- ============================================================================
-- AUDIT HISTORY
-- ============================================================================

SELECT
    r.requirement_code,
    a.old_status,
    a.new_status,
    a.changed_at,
    a.database_user,
    a.revision
FROM requirement_audit a
JOIN requirements r
    ON r.requirement_id = a.requirement_id
ORDER BY a.changed_at DESC;

-- ============================================================================
-- VALIDATION QUERIES
-- ============================================================================

-- Requirements without acceptance criteria.
SELECT
    r.requirement_code,
    r.title
FROM requirements r
LEFT JOIN acceptance_criteria ac
    ON ac.requirement_id = r.requirement_id
GROUP BY r.requirement_id
HAVING COUNT(ac.criterion_id) = 0;

-- Non-functional requirements missing measurable targets.
-- The table constraint prevents these records from being inserted.
SELECT requirement_code
FROM requirements
WHERE type = 'non_functional'
  AND (
      quality_attribute IS NULL
      OR measurable_target IS NULL
  );

-- Requirements with incomplete verification.
SELECT
    r.requirement_code,
    COUNT(ac.criterion_id) AS total_criteria,
    COUNT(ac.criterion_id) FILTER (
        WHERE ac.verified
    ) AS verified_criteria
FROM requirements r
LEFT JOIN acceptance_criteria ac
    ON ac.requirement_id = r.requirement_id
GROUP BY r.requirement_id
HAVING COUNT(ac.criterion_id) FILTER (
    WHERE ac.verified
) < COUNT(ac.criterion_id);

-- ============================================================================
-- DEMONSTRATE STATE TRANSITION FUNCTION
-- ============================================================================

BEGIN;

SELECT transition_requirement(
    (
        SELECT requirement_id
        FROM requirements
        WHERE requirement_code = 'FR-001'
    ),
    'implemented'
);

COMMIT;

-- ============================================================================
-- DEMONSTRATE DEPENDENCY VALIDATION
-- ============================================================================

SELECT validate_requirement_dependencies(
    (
        SELECT requirement_id
        FROM requirements
        WHERE requirement_code = 'FR-003'
    )
);

-- ============================================================================
-- TRANSACTION FAILURE EXAMPLE
-- ============================================================================
-- Run this section separately when testing rollback behavior.
-- It intentionally attempts an invalid state transition.

-- BEGIN;
-- SELECT transition_requirement(
--     (SELECT requirement_id
--      FROM requirements
--      WHERE requirement_code = 'FR-001'),
--     'proposed'
-- );
-- ROLLBACK;

-- ============================================================================
-- SECURITY AND PERFORMANCE NOTES
-- ============================================================================
--
-- 1. Use a restricted database role for application access.
-- 2. Do not grant unrestricted DDL privileges to application accounts.
-- 3. Apply row-level security when different tenants require isolation.
-- 4. Keep database credentials outside SQL source files.
-- 5. Use parameterized queries in application code.
-- 6. Audit sensitive changes and restrict audit table modification.
-- 7. The dependency graph is checked by a recursive CTE.
-- 8. Dependency validation should also be performed at application
--    transaction boundaries to prevent concurrent graph changes.
-- 9. The current dependency validator is intended for controlled
--    design workflows. A production implementation should enforce
--    graph-wide validation under suitable transaction isolation.
-- 10. Add retention and partitioning policies for growing measurement
--     and audit tables.
-- 11. Indexes are selected for requirement lookup, dependency traversal,
--     stakeholder relationships and measurement history.
-- 12. Quality measurements represent observations, not proof that
--     every production request satisfies an SLO.
--
-- END OF SYSTEM DESIGN DATABASE MODEL
