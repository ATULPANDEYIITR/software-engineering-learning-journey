-- ============================================================
-- SYSTEM DESIGN FUNDAMENTALS
-- Requirements, constraints, workload estimation and feasibility
-- PostgreSQL 15+
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS system_design;

SET search_path TO system_design, public;

-- ------------------------------------------------------------
-- Enumerated domain types
-- ------------------------------------------------------------

CREATE TYPE requirement_type AS ENUM (
    'functional',
    'non_functional',
    'constraint'
);

CREATE TYPE requirement_priority AS ENUM (
    'must',
    'should',
    'could'
);

CREATE TYPE risk_level AS ENUM (
    'low',
    'medium',
    'high'
);

CREATE TYPE assessment_status AS ENUM (
    'draft',
    'validated',
    'approved',
    'rejected'
);

CREATE TYPE feasibility_status AS ENUM (
    'feasible',
    'infeasible',
    'not_evaluated'
);

-- ------------------------------------------------------------
-- Organizations and systems
-- ------------------------------------------------------------

CREATE TABLE organizations (
    organization_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_name VARCHAR(150) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT organization_name_not_blank
        CHECK (length(trim(organization_name)) > 0)
);

CREATE TABLE systems (
    system_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_id BIGINT NOT NULL
        REFERENCES organizations(organization_id),
    system_name VARCHAR(200) NOT NULL,
    system_description TEXT NOT NULL,
    assessment_status assessment_status NOT NULL DEFAULT 'draft',
    version_number INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_system_version
        UNIQUE (organization_id, system_name, version_number),

    CONSTRAINT valid_system_name
        CHECK (length(trim(system_name)) > 0),

    CONSTRAINT valid_version
        CHECK (version_number > 0)
);

CREATE INDEX idx_systems_organization
    ON systems(organization_id, system_name);

-- ------------------------------------------------------------
-- Requirements register
-- ------------------------------------------------------------

CREATE TABLE requirements (
    requirement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    requirement_code VARCHAR(40) NOT NULL,
    description TEXT NOT NULL,
    category requirement_type NOT NULL,
    priority requirement_priority NOT NULL,
    measurable_target TEXT NOT NULL,
    acceptance_criteria TEXT NOT NULL,
    verified BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_requirement_code
        UNIQUE (system_id, requirement_code),

    CONSTRAINT requirement_code_not_blank
        CHECK (length(trim(requirement_code)) > 0),

    CONSTRAINT requirement_description_not_blank
        CHECK (length(trim(description)) > 0),

    CONSTRAINT requirement_target_not_blank
        CHECK (length(trim(measurable_target)) > 0),

    CONSTRAINT requirement_acceptance_not_blank
        CHECK (length(trim(acceptance_criteria)) > 0)
);

CREATE INDEX idx_requirements_system_category
    ON requirements(system_id, category, priority);

CREATE INDEX idx_requirements_unverified
    ON requirements(system_id, requirement_id)
    WHERE verified = FALSE;

-- ------------------------------------------------------------
-- Constraints and risks
-- ------------------------------------------------------------

CREATE TABLE system_constraints (
    constraint_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    constraint_name VARCHAR(120) NOT NULL,
    description TEXT NOT NULL,
    mandatory BOOLEAN NOT NULL DEFAULT TRUE,
    risk risk_level NOT NULL,
    mitigation TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_constraint_name
        UNIQUE (system_id, constraint_name),

    CONSTRAINT constraint_name_not_blank
        CHECK (length(trim(constraint_name)) > 0),

    CONSTRAINT valid_constraint_description
        CHECK (length(trim(description)) > 0),

    CONSTRAINT valid_mitigation
        CHECK (length(trim(mitigation)) > 0)
);

CREATE INDEX idx_constraints_system_risk
    ON system_constraints(system_id, risk);

-- ------------------------------------------------------------
-- Workload assumptions
-- ------------------------------------------------------------

CREATE TABLE workload_models (
    workload_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    scenario_name VARCHAR(120) NOT NULL,
    daily_active_users BIGINT NOT NULL,
    requests_per_user_per_day INTEGER NOT NULL,
    peak_multiplier NUMERIC(10, 3) NOT NULL,
    average_request_bytes BIGINT NOT NULL,
    average_response_bytes BIGINT NOT NULL,
    storage_bytes_per_user BIGINT NOT NULL,
    replication_factor INTEGER NOT NULL DEFAULT 1,
    annual_growth_rate NUMERIC(8, 5) NOT NULL,
    availability_target NUMERIC(9, 6) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_workload_scenario
        UNIQUE (system_id, scenario_name),

    CONSTRAINT valid_daily_users
        CHECK (daily_active_users > 0),

    CONSTRAINT valid_requests_per_user
        CHECK (requests_per_user_per_day > 0),

    CONSTRAINT valid_peak_multiplier
        CHECK (peak_multiplier >= 1),

    CONSTRAINT valid_request_size
        CHECK (average_request_bytes > 0),

    CONSTRAINT valid_response_size
        CHECK (average_response_bytes > 0),

    CONSTRAINT valid_storage_size
        CHECK (storage_bytes_per_user > 0),

    CONSTRAINT valid_replication_factor
        CHECK (replication_factor > 0),

    CONSTRAINT valid_growth_rate
        CHECK (annual_growth_rate BETWEEN 0 AND 5),

    CONSTRAINT valid_availability
        CHECK (availability_target > 0 AND availability_target < 1)
);

CREATE INDEX idx_workloads_system
    ON workload_models(system_id, scenario_name);

-- ------------------------------------------------------------
-- Capacity estimation results
-- ------------------------------------------------------------

CREATE TABLE capacity_estimates (
    estimate_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    workload_id BIGINT NOT NULL
        REFERENCES workload_models(workload_id) ON DELETE CASCADE,
    daily_requests NUMERIC(24, 0) NOT NULL,
    average_rps NUMERIC(20, 4) NOT NULL,
    peak_rps NUMERIC(20, 4) NOT NULL,
    inbound_bytes_per_second NUMERIC(30, 4) NOT NULL,
    outbound_bytes_per_second NUMERIC(30, 4) NOT NULL,
    annual_storage_bytes NUMERIC(30, 0) NOT NULL,
    three_year_storage_bytes NUMERIC(30, 0) NOT NULL,
    replicated_storage_bytes NUMERIC(30, 0) NOT NULL,
    monthly_downtime_minutes NUMERIC(15, 4) NOT NULL,
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_workload_estimate
        UNIQUE (workload_id, estimate_id),

    CONSTRAINT nonnegative_estimates CHECK (
        daily_requests >= 0
        AND average_rps >= 0
        AND peak_rps >= 0
        AND inbound_bytes_per_second >= 0
        AND outbound_bytes_per_second >= 0
        AND annual_storage_bytes >= 0
        AND three_year_storage_bytes >= 0
        AND replicated_storage_bytes >= 0
        AND monthly_downtime_minutes >= 0
    )
);

CREATE INDEX idx_capacity_latest
    ON capacity_estimates(workload_id, calculated_at DESC);

-- ------------------------------------------------------------
-- Project estimation
-- ------------------------------------------------------------

CREATE TABLE project_tasks (
    task_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    task_name VARCHAR(150) NOT NULL,
    estimated_hours NUMERIC(12, 2) NOT NULL,
    actual_hours NUMERIC(12, 2),
    contingency_included BOOLEAN NOT NULL DEFAULT FALSE,

    CONSTRAINT unique_task_name
        UNIQUE (system_id, task_name),

    CONSTRAINT valid_estimated_hours
        CHECK (estimated_hours >= 0),

    CONSTRAINT valid_actual_hours
        CHECK (actual_hours IS NULL OR actual_hours >= 0)
);

CREATE TABLE task_dependencies (
    task_id BIGINT NOT NULL
        REFERENCES project_tasks(task_id) ON DELETE CASCADE,
    prerequisite_task_id BIGINT NOT NULL
        REFERENCES project_tasks(task_id) ON DELETE CASCADE,

    PRIMARY KEY (task_id, prerequisite_task_id),

    CONSTRAINT no_self_dependency
        CHECK (task_id <> prerequisite_task_id)
);

CREATE INDEX idx_task_dependencies_prerequisite
    ON task_dependencies(prerequisite_task_id);

-- ------------------------------------------------------------
-- Cost assumptions
-- ------------------------------------------------------------

CREATE TABLE cost_models (
    cost_model_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    scenario_name VARCHAR(120) NOT NULL,
    compute_hours NUMERIC(14, 2) NOT NULL,
    compute_hourly_rate NUMERIC(14, 4) NOT NULL,
    storage_gb NUMERIC(18, 2) NOT NULL,
    storage_rate_per_gb NUMERIC(14, 4) NOT NULL,
    network_gb NUMERIC(18, 2) NOT NULL,
    network_rate_per_gb NUMERIC(14, 4) NOT NULL,
    monthly_budget NUMERIC(18, 2) NOT NULL,

    CONSTRAINT unique_cost_scenario
        UNIQUE (system_id, scenario_name),

    CONSTRAINT valid_cost_inputs CHECK (
        compute_hours >= 0
        AND compute_hourly_rate >= 0
        AND storage_gb >= 0
        AND storage_rate_per_gb >= 0
        AND network_gb >= 0
        AND network_rate_per_gb >= 0
        AND monthly_budget >= 0
    )
);

-- ------------------------------------------------------------
-- Feasibility assessments
-- ------------------------------------------------------------

CREATE TABLE feasibility_assessments (
    assessment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    system_id BIGINT NOT NULL
        REFERENCES systems(system_id) ON DELETE CASCADE,
    workload_id BIGINT NOT NULL
        REFERENCES workload_models(workload_id),
    cost_model_id BIGINT NOT NULL
        REFERENCES cost_models(cost_model_id),
    measured_peak_rps NUMERIC(20, 4) NOT NULL,
    estimated_monthly_cost NUMERIC(18, 2) NOT NULL,
    measured_p95_latency_ms NUMERIC(14, 3) NOT NULL,
    maximum_supported_rps NUMERIC(20, 4) NOT NULL,
    maximum_monthly_cost NUMERIC(18, 2) NOT NULL,
    maximum_p95_latency_ms NUMERIC(14, 3) NOT NULL,
    status feasibility_status NOT NULL DEFAULT 'not_evaluated',
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_feasibility_measurements CHECK (
        measured_peak_rps >= 0
        AND estimated_monthly_cost >= 0
        AND measured_p95_latency_ms >= 0
        AND maximum_supported_rps > 0
        AND maximum_monthly_cost >= 0
        AND maximum_p95_latency_ms > 0
    )
);

CREATE INDEX idx_feasibility_system_status
    ON feasibility_assessments(system_id, status, evaluated_at DESC);

-- ------------------------------------------------------------
-- Automatic timestamp maintenance
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_system_timestamp
BEFORE UPDATE ON systems
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

-- ------------------------------------------------------------
-- Requirement verification and assessment validation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_requirement_coverage(
    p_system_id BIGINT
)
RETURNS TABLE (
    category requirement_type,
    requirement_count BIGINT
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        types.category,
        COUNT(requirements.requirement_id) AS requirement_count
    FROM unnest(enum_range(NULL::requirement_type))
        AS types(category)
    LEFT JOIN requirements
        ON requirements.category = types.category
        AND requirements.system_id = p_system_id
    GROUP BY types.category
    ORDER BY types.category;
$$;

CREATE OR REPLACE FUNCTION validate_system_assessment(
    p_system_id BIGINT
)
RETURNS TABLE (
    valid BOOLEAN,
    message TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    total_requirements BIGINT;
    missing_categories BIGINT;
    unverified_mandatory BIGINT;
    mandatory_constraints BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO total_requirements
    FROM requirements
    WHERE system_id = p_system_id;

    SELECT COUNT(*)
    INTO missing_categories
    FROM validate_requirement_coverage(p_system_id)
    WHERE requirement_count = 0;

    SELECT COUNT(*)
    INTO unverified_mandatory
    FROM requirements
    WHERE system_id = p_system_id
      AND priority = 'must'
      AND verified = FALSE;

    SELECT COUNT(*)
    INTO mandatory_constraints
    FROM system_constraints
    WHERE system_id = p_system_id
      AND mandatory = TRUE;

    IF total_requirements = 0 THEN
        RETURN QUERY SELECT FALSE, 'No requirements registered';
        RETURN;
    END IF;

    IF missing_categories > 0 THEN
        RETURN QUERY SELECT FALSE,
            'One or more requirement categories are missing';
        RETURN;
    END IF;

    IF unverified_mandatory > 0 THEN
        RETURN QUERY SELECT FALSE,
            'Mandatory requirements remain unverified';
        RETURN;
    END IF;

    IF mandatory_constraints = 0 THEN
        RETURN QUERY SELECT FALSE,
            'No mandatory system constraints registered';
        RETURN;
    END IF;

    RETURN QUERY SELECT TRUE, 'Assessment validation passed';
END;
$$;

-- ------------------------------------------------------------
-- Capacity calculation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION calculate_capacity(
    p_workload_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    workload workload_models%ROWTYPE;
    daily_requests NUMERIC;
    average_rps NUMERIC;
    peak_rps NUMERIC;
    annual_storage NUMERIC;
    projected_storage NUMERIC;
    downtime NUMERIC;
    inserted_id BIGINT;
BEGIN
    SELECT *
    INTO workload
    FROM workload_models
    WHERE workload_id = p_workload_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown workload ID: %', p_workload_id;
    END IF;

    daily_requests :=
        workload.daily_active_users::NUMERIC
        * workload.requests_per_user_per_day;

    average_rps := daily_requests / 86400.0;
    peak_rps := average_rps * workload.peak_multiplier;

    annual_storage :=
        workload.daily_active_users::NUMERIC
        * workload.storage_bytes_per_user
        * 365;

    projected_storage := annual_storage * (
        1
        + (1 + workload.annual_growth_rate)
        + power(1 + workload.annual_growth_rate, 2)
    );

    downtime := 43200 * (1 - workload.availability_target);

    INSERT INTO capacity_estimates (
        workload_id,
        daily_requests,
        average_rps,
        peak_rps,
        inbound_bytes_per_second,
        outbound_bytes_per_second,
        annual_storage_bytes,
        three_year_storage_bytes,
        replicated_storage_bytes,
        monthly_downtime_minutes
    )
    VALUES (
        p_workload_id,
        daily_requests,
        average_rps,
        peak_rps,
        peak_rps * workload.average_request_bytes,
        peak_rps * workload.average_response_bytes,
        annual_storage,
        CEIL(projected_storage),
        CEIL(projected_storage * workload.replication_factor),
        downtime
    )
    RETURNING estimate_id INTO inserted_id;

    RETURN inserted_id;
END;
$$;

-- ------------------------------------------------------------
-- Cost calculation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION calculate_monthly_cost(
    p_cost_model_id BIGINT
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    model cost_models%ROWTYPE;
BEGIN
    SELECT *
    INTO model
    FROM cost_models
    WHERE cost_model_id = p_cost_model_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown cost model: %', p_cost_model_id;
    END IF;

    RETURN
        model.compute_hours * model.compute_hourly_rate
        + model.storage_gb * model.storage_rate_per_gb
        + model.network_gb * model.network_rate_per_gb;
END;
$$;

-- ------------------------------------------------------------
-- Project effort estimation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION calculate_project_effort(
    p_system_id BIGINT,
    p_contingency_rate NUMERIC DEFAULT 0.20
)
RETURNS TABLE (
    base_hours NUMERIC,
    contingency_hours NUMERIC,
    total_hours NUMERIC
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    base_estimate NUMERIC;
BEGIN
    IF p_contingency_rate < 0 OR p_contingency_rate > 1 THEN
        RAISE EXCEPTION 'Contingency must be between 0 and 1';
    END IF;

    SELECT COALESCE(SUM(estimated_hours), 0)
    INTO base_estimate
    FROM project_tasks
    WHERE system_id = p_system_id;

    IF base_estimate = 0 THEN
        RAISE EXCEPTION 'No positive project effort registered';
    END IF;

    RETURN QUERY SELECT
        base_estimate,
        base_estimate * p_contingency_rate,
        base_estimate * (1 + p_contingency_rate);
END;
$$;

-- ------------------------------------------------------------
-- Feasibility evaluation
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_feasibility(
    p_assessment_id BIGINT
)
RETURNS feasibility_status
LANGUAGE plpgsql
AS $$
DECLARE
    assessment feasibility_assessments%ROWTYPE;
    decision feasibility_status;
BEGIN
    SELECT *
    INTO assessment
    FROM feasibility_assessments
    WHERE assessment_id = p_assessment_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Assessment not found: %', p_assessment_id;
    END IF;

    IF assessment.measured_peak_rps >
        assessment.maximum_supported_rps
        OR assessment.estimated_monthly_cost >
        assessment.maximum_monthly_cost
        OR assessment.measured_p95_latency_ms >
        assessment.maximum_p95_latency_ms THEN

        decision := 'infeasible';
    ELSE
        decision := 'feasible';
    END IF;

    UPDATE feasibility_assessments
    SET status = decision,
        evaluated_at = CURRENT_TIMESTAMP
    WHERE assessment_id = p_assessment_id;

    RETURN decision;
END;
$$;

-- ------------------------------------------------------------
-- Read-only analytical views
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW requirement_coverage_report AS
SELECT
    s.system_id,
    s.system_name,
    c.category,
    COUNT(r.requirement_id) AS requirement_count,
    COUNT(r.requirement_id) FILTER (
        WHERE r.verified = TRUE
    ) AS verified_count,
    COUNT(r.requirement_id) FILTER (
        WHERE r.priority = 'must'
        AND r.verified = FALSE
    ) AS unverified_mandatory_count
FROM systems s
CROSS JOIN unnest(enum_range(NULL::requirement_type)) AS c(category)
LEFT JOIN requirements r
    ON r.system_id = s.system_id
    AND r.category = c.category
GROUP BY s.system_id, s.system_name, c.category;

CREATE OR REPLACE VIEW capacity_dashboard AS
SELECT
    s.system_name,
    w.scenario_name,
    ce.daily_requests,
    ce.average_rps,
    ce.peak_rps,
    ce.annual_storage_bytes,
    ce.three_year_storage_bytes,
    ce.replicated_storage_bytes,
    ce.monthly_downtime_minutes,
    ce.calculated_at
FROM capacity_estimates ce
JOIN workload_models w
    ON w.workload_id = ce.workload_id
JOIN systems s
    ON s.system_id = w.system_id;

CREATE OR REPLACE VIEW feasibility_dashboard AS
SELECT
    s.system_name,
    fa.assessment_id,
    fa.measured_peak_rps,
    fa.maximum_supported_rps,
    fa.estimated_monthly_cost,
    fa.maximum_monthly_cost,
    fa.measured_p95_latency_ms,
    fa.maximum_p95_latency_ms,
    fa.status,
    fa.evaluated_at
FROM feasibility_assessments fa
JOIN systems s
    ON s.system_id = fa.system_id;

-- ------------------------------------------------------------
-- Seed organization and system
-- ------------------------------------------------------------

INSERT INTO organizations (organization_name)
VALUES ('Enterprise Technology Group');

INSERT INTO systems (
    organization_id,
    system_name,
    system_description
)
SELECT
    organization_id,
    'Enterprise Order Management Platform',
    'A distributed order processing and customer status platform.'
FROM organizations
WHERE organization_name = 'Enterprise Technology Group';

-- ------------------------------------------------------------
-- Seed functional, non-functional, and constraint requirements
-- ------------------------------------------------------------

INSERT INTO requirements (
    system_id,
    requirement_code,
    description,
    category,
    priority,
    measurable_target,
    acceptance_criteria,
    verified
)
SELECT
    system_id,
    records.requirement_code,
    records.description,
    records.category::requirement_type,
    records.priority::requirement_priority,
    records.measurable_target,
    records.acceptance_criteria,
    records.verified
FROM systems
CROSS JOIN (
    VALUES
    (
        'FR-001',
        'Users can submit orders.',
        'functional',
        'must',
        '10,000 orders per day',
        'Every valid order receives a unique identifier.',
        TRUE
    ),
    (
        'FR-002',
        'Users can retrieve order status.',
        'functional',
        'must',
        '5,000 read requests per second',
        'Authorized users can retrieve their orders.',
        TRUE
    ),
    (
        'NFR-001',
        'API response latency remains controlled.',
        'non_functional',
        'must',
        'P95 <= 200 milliseconds',
        'P95 latency stays below the limit under peak load.',
        TRUE
    ),
    (
        'NFR-002',
        'The platform meets availability requirements.',
        'non_functional',
        'must',
        '99.95% monthly availability',
        'Monthly availability meets or exceeds 99.95%.',
        TRUE
    ),
    (
        'CON-001',
        'Production data must remain in approved regions.',
        'constraint',
        'must',
        'Approved regional infrastructure',
        'Deployment passes regional compliance validation.',
        TRUE
    ),
    (
        'CON-002',
        'Customer information must be encrypted.',
        'constraint',
        'must',
        'Encryption at rest and in transit',
        'Security testing verifies encryption controls.',
        TRUE
    )
) AS records(
    requirement_code,
    description,
    category,
    priority,
    measurable_target,
    acceptance_criteria,
    verified
)
WHERE systems.system_name = 'Enterprise Order Management Platform';

INSERT INTO system_constraints (
    system_id,
    constraint_name,
    description,
    mandatory,
    risk,
    mitigation
)
SELECT
    system_id,
    records.constraint_name,
    records.description,
    records.mandatory,
    records.risk::risk_level,
    records.mitigation
FROM systems
CROSS JOIN (
    VALUES
    (
        'REGIONAL_DEPLOYMENT',
        'Production data remains within approved regions.',
        TRUE,
        'high',
        'Use region-specific storage and deployment validation.'
    ),
    (
        'INFRASTRUCTURE_BUDGET',
        'Monthly infrastructure expenditure has a ceiling.',
        TRUE,
        'medium',
        'Monitor monthly resource consumption and usage limits.'
    ),
    (
        'SECURITY_REVIEW',
        'Production changes require security validation.',
        TRUE,
        'high',
        'Apply security reviews and automated checks.'
    )
) AS records(
    constraint_name,
    description,
    mandatory,
    risk,
    mitigation
)
WHERE systems.system_name = 'Enterprise Order Management Platform';

-- ------------------------------------------------------------
-- Workload scenarios: expected and stress cases
-- ------------------------------------------------------------

INSERT INTO workload_models (
    system_id,
    scenario_name,
    daily_active_users,
    requests_per_user_per_day,
    peak_multiplier,
    average_request_bytes,
    average_response_bytes,
    storage_bytes_per_user,
    replication_factor,
    annual_growth_rate,
    availability_target
)
SELECT
    system_id,
    scenario_name,
    daily_active_users,
    requests_per_user,
    peak_multiplier,
    request_bytes,
    response_bytes,
    storage_bytes_per_user,
    replication_factor,
    growth_rate,
    availability_target
FROM systems
CROSS JOIN (
    VALUES
    (
        'EXPECTED',
        100000::BIGINT,
        20,
        4.0::NUMERIC,
        2000::BIGINT,
        8000::BIGINT,
        50000::BIGINT,
        3,
        0.25::NUMERIC,
        0.9995::NUMERIC
    ),
    (
        'STRESS',
        250000::BIGINT,
        30,
        6.0::NUMERIC,
        2500::BIGINT,
        10000::BIGINT,
        75000::BIGINT,
        3,
        0.40::NUMERIC,
        0.9999::NUMERIC
    )
) AS records(
    scenario_name,
    daily_active_users,
    requests_per_user,
    peak_multiplier,
    request_bytes,
    response_bytes,
    storage_bytes_per_user,
    replication_factor,
    growth_rate,
    availability_target
)
WHERE systems.system_name = 'Enterprise Order Management Platform';

-- ------------------------------------------------------------
-- Project tasks and dependencies
-- ------------------------------------------------------------

INSERT INTO project_tasks (
    system_id,
    task_name,
    estimated_hours
)
SELECT system_id, records.task_name, records.hours
FROM systems
CROSS JOIN (
    VALUES
    ('Requirements analysis', 80::NUMERIC),
    ('Architecture design', 120::NUMERIC),
    ('Implementation', 400::NUMERIC),
    ('Integration testing', 140::NUMERIC),
    ('Deployment and validation', 60::NUMERIC)
) AS records(task_name, hours)
WHERE systems.system_name = 'Enterprise Order Management Platform';

INSERT INTO task_dependencies (task_id, prerequisite_task_id)
SELECT current_task.task_id, prerequisite.task_id
FROM project_tasks current_task
JOIN project_tasks prerequisite
    ON prerequisite.system_id = current_task.system_id
WHERE
    (current_task.task_name = 'Architecture design'
        AND prerequisite.task_name = 'Requirements analysis')
    OR
    (current_task.task_name = 'Implementation'
        AND prerequisite.task_name = 'Architecture design')
    OR
    (current_task.task_name = 'Integration testing'
        AND prerequisite.task_name = 'Implementation')
    OR
    (current_task.task_name = 'Deployment and validation'
        AND prerequisite.task_name = 'Integration testing');

-- ------------------------------------------------------------
-- Cost assumptions
-- ------------------------------------------------------------

INSERT INTO cost_models (
    system_id,
    scenario_name,
    compute_hours,
    compute_hourly_rate,
    storage_gb,
    storage_rate_per_gb,
    network_gb,
    network_rate_per_gb,
    monthly_budget
)
SELECT
    system_id,
    'EXPECTED_MONTHLY',
    2000,
    0.12,
    2000,
    0.02,
    5000,
    0.05,
    1000
FROM systems
WHERE system_name = 'Enterprise Order Management Platform';

-- ------------------------------------------------------------
-- Generate capacity estimates
-- ------------------------------------------------------------

SELECT calculate_capacity(workload_id)
FROM workload_models
WHERE scenario_name IN ('EXPECTED', 'STRESS');

-- ------------------------------------------------------------
-- Feasibility scenarios
-- ------------------------------------------------------------

INSERT INTO feasibility_assessments (
    system_id,
    workload_id,
    cost_model_id,
    measured_peak_rps,
    estimated_monthly_cost,
    measured_p95_latency_ms,
    maximum_supported_rps,
    maximum_monthly_cost,
    maximum_p95_latency_ms
)
SELECT
    s.system_id,
    w.workload_id,
    c.cost_model_id,
    CASE
        WHEN w.scenario_name = 'EXPECTED' THEN 925.93
        ELSE 5208.34
    END,
    calculate_monthly_cost(c.cost_model_id),
    CASE
        WHEN w.scenario_name = 'EXPECTED' THEN 180
        ELSE 350
    END,
    2000,
    c.monthly_budget,
    200
FROM systems s
JOIN workload_models w
    ON w.system_id = s.system_id
JOIN cost_models c
    ON c.system_id = s.system_id
WHERE s.system_name = 'Enterprise Order Management Platform'
  AND c.scenario_name = 'EXPECTED_MONTHLY';

-- Evaluate all inserted scenarios.
SELECT
    assessment_id,
    evaluate_feasibility(assessment_id) AS result
FROM feasibility_assessments
ORDER BY assessment_id;

-- ------------------------------------------------------------
-- Transactional validation and approval of requirements
-- ------------------------------------------------------------

DO $$
DECLARE
    target_system_id BIGINT;
    validation_result RECORD;
BEGIN
    SELECT system_id
    INTO target_system_id
    FROM systems
    WHERE system_name = 'Enterprise Order Management Platform';

    SELECT *
    INTO validation_result
    FROM validate_system_assessment(target_system_id);

    IF NOT validation_result.valid THEN
        RAISE EXCEPTION
            'System assessment rejected: %',
            validation_result.message;
    END IF;

    UPDATE systems
    SET assessment_status = 'validated'
    WHERE system_id = target_system_id;
END;
$$;

COMMIT;

-- ============================================================
-- ANALYTICAL AND OPERATIONAL QUERIES
-- ============================================================

-- 1. Retrieve all requirements with traceability information.

SELECT
    s.system_name,
    r.requirement_code,
    r.category,
    r.priority,
    r.description,
    r.measurable_target,
    r.acceptance_criteria,
    r.verified
FROM requirements r
JOIN systems s USING (system_id)
ORDER BY
    s.system_name,
    r.category,
    r.priority,
    r.requirement_code;

-- 2. Identify missing requirement categories.

SELECT *
FROM systems s
CROSS JOIN LATERAL
    validate_requirement_coverage(s.system_id) coverage
WHERE coverage.requirement_count = 0;

-- 3. Requirement coverage and verification aggregation.

SELECT
    system_name,
    category,
    requirement_count,
    verified_count,
    unverified_mandatory_count,
    ROUND(
        100.0 * verified_count /
        NULLIF(requirement_count, 0),
        2
    ) AS verification_percentage
FROM requirement_coverage_report
ORDER BY system_name, category;

-- 4. Retrieve workload and capacity projections.

SELECT
    system_name,
    scenario_name,
    daily_requests,
    ROUND(average_rps, 2) AS average_rps,
    ROUND(peak_rps, 2) AS peak_rps,
    ROUND(annual_storage_bytes / 1073741824, 2)
        AS annual_storage_gib,
    ROUND(three_year_storage_bytes / 1073741824, 2)
        AS three_year_storage_gib,
    ROUND(replicated_storage_bytes / 1073741824, 2)
        AS replicated_storage_gib,
    monthly_downtime_minutes
FROM capacity_dashboard
ORDER BY scenario_name;

-- 5. Cost evaluation.

SELECT
    system_name,
    scenario_name,
    calculate_monthly_cost(cost_model_id) AS monthly_cost,
    monthly_budget,
    calculate_monthly_cost(cost_model_id) <= monthly_budget
        AS within_budget
FROM cost_models
JOIN systems USING (system_id);

-- 6. Project effort aggregation.

SELECT
    s.system_name,
    effort.base_hours,
    effort.contingency_hours,
    effort.total_hours
FROM systems s
CROSS JOIN LATERAL
    calculate_project_effort(s.system_id, 0.20) effort;

-- 7. Detect projects with high-risk mandatory constraints.

SELECT
    s.system_name,
    c.constraint_name,
    c.description,
    c.risk,
    c.mitigation
FROM system_constraints c
JOIN systems s USING (system_id)
WHERE c.mandatory = TRUE
  AND c.risk = 'high'
ORDER BY s.system_name, c.constraint_name;

-- 8. Review feasibility results and failed conditions.

SELECT
    system_name,
    assessment_id,
    measured_peak_rps,
    maximum_supported_rps,
    estimated_monthly_cost,
    maximum_monthly_cost,
    measured_p95_latency_ms,
    maximum_p95_latency_ms,
    status
FROM feasibility_dashboard
ORDER BY evaluated_at DESC;

-- 9. Calculate traffic growth and capacity headroom.

SELECT
    w.scenario_name,
    ce.peak_rps,
    2000::NUMERIC AS supported_rps,
    ROUND(
        100 * (2000 - ce.peak_rps) / 2000,
        2
    ) AS capacity_headroom_percentage
FROM workload_models w
JOIN capacity_estimates ce USING (workload_id)
ORDER BY w.scenario_name;

-- 10. Identify unverified mandatory requirements.

SELECT
    s.system_name,
    r.requirement_code,
    r.description,
    r.acceptance_criteria
FROM requirements r
JOIN systems s USING (system_id)
WHERE r.priority = 'must'
  AND r.verified = FALSE
ORDER BY s.system_name, r.requirement_code;

-- 11. Project execution dependency retrieval.
-- Recursive traversal identifies prerequisite depth.

WITH RECURSIVE dependency_tree AS (
    SELECT
        task_id,
        prerequisite_task_id,
        1 AS dependency_depth,
        ARRAY[task_id, prerequisite_task_id] AS visited
    FROM task_dependencies

    UNION ALL

    SELECT
        tree.task_id,
        dependency.prerequisite_task_id,
        tree.dependency_depth + 1,
        tree.visited || dependency.prerequisite_task_id
    FROM dependency_tree tree
    JOIN task_dependencies dependency
        ON dependency.task_id = tree.prerequisite_task_id
    WHERE NOT dependency.prerequisite_task_id = ANY(tree.visited)
)
SELECT
    current_task.task_name,
    prerequisite.task_name AS prerequisite_task,
    MAX(tree.dependency_depth) AS dependency_depth
FROM dependency_tree tree
JOIN project_tasks current_task
    ON current_task.task_id = tree.task_id
JOIN project_tasks prerequisite
    ON prerequisite.task_id = tree.prerequisite_task_id
GROUP BY current_task.task_name, prerequisite.task_name
ORDER BY current_task.task_name, dependency_depth;

-- 12. Check system assessment readiness.

SELECT
    s.system_name,
    validation.valid,
    validation.message
FROM systems s
CROSS JOIN LATERAL
    validate_system_assessment(s.system_id) validation
ORDER BY s.system_name;
