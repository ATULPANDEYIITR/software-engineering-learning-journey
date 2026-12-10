# System Design Fundamentals

## 1. System Design as an Engineering Discipline

System design is the process of defining a system's expected behavior, measurable quality attributes, operating limits, architecture, and implementation conditions.

It connects business objectives to technical decisions. A design must satisfy user needs while remaining within resource, security, operational, regulatory, and financial constraints.

The implementations in this project model an Enterprise Order Management Platform. The system accepts customer orders, retrieves order information, stores customer data, and provides reliable services under changing workloads.

The engineering process follows this sequence:

Business objectives
    |
    v
Requirements identification
    |
    v
Requirements classification
    |
    v
Constraints and assumptions
    |
    v
Workload estimation
    |
    v
Capacity and cost estimation
    |
    v
Architecture evaluation
    |
    v
Feasibility assessment
    |
    v
Validation and reporting

A system design is not merely a diagram of servers and databases. It is a set of explicit engineering decisions supported by requirements, assumptions, calculations, and validation evidence.

## 2. Requirements Engineering

A requirement describes something that a system must provide or satisfy.

Requirements establish the expected behavior and measurable characteristics of a system. They also provide the basis for testing and acceptance.

### 2.1 Functional Requirements

Functional requirements describe what a system does.

They specify system capabilities, operations, and expected responses to user or external-system actions.

Examples in the order management platform:

| ID | Requirement | Acceptance condition |
|---|---|---|
| FR-001 | Submit customer orders | Every accepted order receives a unique identifier |
| FR-002 | Retrieve order status | Authorized customers can retrieve their orders |

Functional requirements can be expressed through:

- User actions.
- System operations.
- Input and output definitions.
- Business rules.
- Data processing requirements.
- External integration requirements.

A functional requirement should be specific enough to support implementation and testing.

### 2.2 Non-Functional Requirements

Non-functional requirements describe the quality, performance, and operational characteristics of a system.

They answer questions about how well a system must operate.

| ID | Attribute | Target |
|---|---|---|
| NFR-001 | Response latency | P95 at or below 200 ms |
| NFR-002 | Availability | 99.95% monthly availability |
| NFR-003 | Scalability | Support increasing request volumes |
| NFR-004 | Security | Protect customer information |

Important non-functional attributes include:

- Performance.
- Availability.
- Reliability.
- Scalability.
- Security.
- Maintainability.
- Observability.
- Fault tolerance.
- Recoverability.
- Data consistency.

Non-functional requirements must be measurable wherever possible.

For example, "the application must be fast" is insufficient. A measurable requirement specifies a latency threshold, workload, measurement period, and test conditions.

### 2.3 Constraints

Constraints restrict the available design or implementation choices.

Unlike functional requirements, they do not necessarily describe a capability that the system provides.

They establish boundaries that the architecture must respect.

Examples include:

| Constraint | Engineering implication |
|---|---|
| Regional data residency | Data storage and processing must use approved regions |
| Fixed infrastructure budget | Architecture must remain within financial limits |
| Encryption requirements | Data protection controls must be incorporated |
| Approved technology environment | Deployment choices are restricted |
| Regulatory obligations | Retention, access, and audit controls are required |

A mandatory constraint cannot be ignored merely because an alternative architecture is less expensive or easier to implement.

### 2.4 Requirements Classification

The three principal categories are distinct.

| Category | Main question | Example |
|---|---|---|
| Functional | What must the system do? | Submit an order |
| Non-functional | How well must it operate? | P95 latency below 200 ms |
| Constraint | What boundaries must the design respect? | Deploy only in approved regions |

A single business objective may produce requirements in all three categories.

For example, secure order processing can require:

- A functional requirement for user authentication.
- A non-functional requirement for authentication response time.
- A constraint requiring approved encryption mechanisms.

### 2.5 Requirement Prioritization

The implementations use three priority levels.

| Priority | Meaning |
|---|---|
| Must | Essential for acceptance |
| Should | Important but not an absolute acceptance condition |
| Could | Desirable when resources permit |

Prioritization helps manage competing requirements.

It must not be used to silently downgrade regulatory or security obligations. Mandatory constraints remain mandatory regardless of ordinary feature priorities.

### 2.6 Requirement Traceability

Traceability connects requirements to their implementation and verification evidence.

A traceability relationship can be represented as:

Requirement
    |
    v
Design component
    |
    v
Implementation
    |
    v
Test case
    |
    v
Verification result

The Python and JavaScript implementations maintain requirement registries and reject duplicate identifiers.

The C++ implementation uses an ordered map to maintain unique requirement identifiers.

The Java implementation uses immutable requirement records and a registry service.

The PostgreSQL implementation uses a relational requirements table with a unique constraint on the combination of system and requirement code.

This makes it possible to determine:

- Which requirements exist.
- Which categories are represented.
- Which requirements remain unverified.
- Which mandatory requirements block assessment approval.

## 3. Requirements Quality and Acceptance Criteria

A requirement should be:

- Specific.
- Measurable.
- Achievable.
- Relevant.
- Testable.
- Unambiguous.
- Traceable.

Acceptance criteria define the conditions under which a requirement is considered satisfied.

Consider:

Requirement: The order retrieval service must provide low latency.

Improved measurable definition:

- The P95 response latency must not exceed 200 milliseconds.
- Testing must use a defined representative workload.
- Measurements must include the relevant application and service boundaries.
- The result must be recorded with its test conditions.

Acceptance criteria prevent different stakeholders from interpreting the same requirement differently.

### 3.1 Functional Acceptance

A functional acceptance test verifies expected behavior.

For order submission:

1. Receive a valid customer request.
2. Validate the required fields.
3. Create an order.
4. Assign a unique identifier.
5. Return the order identifier.
6. Reject invalid input without creating an order.

### 3.2 Non-Functional Acceptance

Non-functional acceptance requires measurements.

Examples:

| Attribute | Measurement |
|---|---|
| Latency | P50, P95, and P99 response times |
| Throughput | Successful requests per second |
| Availability | Available service time divided by total measured time |
| Storage | Consumed capacity and projected growth |
| Reliability | Failure rate and recovery behavior |

A non-functional requirement is not verified merely because the application starts successfully.

## 4. System Design Constraints and Assumptions

A constraint is an enforced boundary. An assumption is an accepted input used during design or estimation that has not necessarily been verified.

These concepts must not be confused.

### 4.1 Constraints

The example platform uses:

- Approved regional deployment.
- Monthly infrastructure expenditure limits.
- Encryption at rest and in transit.
- Mandatory security validation.

Constraints affect architecture selection, technology choices, deployment planning, and operating procedures.

### 4.2 Assumptions

The example workload assumes:

| Input | Assumed value |
|---|---:|
| Daily active users | 100,000 |
| Requests per user per day | 20 |
| Peak multiplier | 4 |
| Average request size | 2,000 bytes |
| Average response size | 8,000 bytes |
| Storage per user | 50,000 bytes |
| Replication factor | 3 |
| Annual growth | 25% |
| Availability target | 99.95% |

These are illustrative engineering inputs rather than measured production statistics.

Assumptions should be documented with their source, owner, confidence, and validation status in a production assessment.

### 4.3 Constraint Conflicts

Constraints may conflict.

For example:

- Higher availability may require additional infrastructure.
- Regional restrictions may limit deployment options.
- Encryption and auditing may introduce processing overhead.
- A fixed budget may restrict the number of redundant resources.

A design assessment should identify these conflicts explicitly rather than treating each constraint independently.

## 5. Workload Estimation

Workload estimation converts expected user activity into measurable system demand.

It is a foundation for determining:

- Application capacity.
- Database throughput.
- Network bandwidth.
- Storage requirements.
- Caching requirements.
- Infrastructure expenditure.

### 5.1 Daily Request Volume

Daily request volume is:

\[
R_d = U_d \times R_u
\]

Where:

- \(R_d\) = daily requests.
- \(U_d\) = daily active users.
- \(R_u\) = requests per user per day.

For the example platform:

\[
R_d = 100,000 \times 20
\]

\[
R_d = 2,000,000
\]

The platform receives an estimated two million requests per day.

### 5.2 Average Requests Per Second

Average requests per second:

\[
RPS_{avg} = \frac{R_d}{86,400}
\]

Therefore:

\[
RPS_{avg} =
\frac{2,000,000}{86,400}
\]

\[
RPS_{avg} \approx 23.15
\]

This is an average across a 24-hour period.

It does not describe the instantaneous peak.

### 5.3 Peak Requests Per Second

Traffic is rarely distributed uniformly.

The implementations use a peak multiplier:

\[
RPS_{peak} = RPS_{avg} \times P
\]

Where \(P\) represents the assumed peak multiplier.

For a multiplier of four:

\[
RPS_{peak} = 23.15 \times 4
\]

\[
RPS_{peak} \approx 92.59
\]

Peak traffic estimation helps identify capacity requirements for periods of concentrated demand.

A production model should use measured traffic distributions, burst duration, concurrency, and workload-specific behavior.

### 5.4 Request and Response Bandwidth

Inbound bandwidth:

\[
B_{in} = RPS_{peak} \times S_{request}
\]

Outbound bandwidth:

\[
B_{out} = RPS_{peak} \times S_{response}
\]

For the example:

\[
B_{in} = 92.59 \times 2,000
\]

\[
B_{out} = 92.59 \times 8,000
\]

These values represent application payload estimates.

They exclude protocol overhead, connection management, retransmissions, encryption overhead, and other network traffic.

## 6. Storage Estimation

Storage estimation determines the amount of data the system must retain.

### 6.1 Annual Storage

The simplified annual storage calculation is:

\[
S_{annual} = U_d \times S_u \times 365
\]

Where:

- \(U_d\) = daily active users.
- \(S_u\) = assumed storage per user per day.
- \(S_{annual}\) = annual storage.

For 100,000 users and 50,000 bytes per user:

\[
S_{annual} =
100,000 \times 50,000 \times 365
\]

\[
S_{annual} = 1,825,000,000,000
\]

This is approximately 1.825 TB in decimal units.

The calculation assumes that the specified storage amount is generated or retained for each active user per day.

It is a simplified planning model, not a complete database-size calculation.

### 6.2 Growth Projection

If storage grows at a constant annual rate \(g\), the three-year projection is:

\[
S_3 =
S_1 \left(1 + (1+g) + (1+g)^2\right)
\]

For 25% annual growth:

\[
S_3 =
S_1(1 + 1.25 + 1.5625)
\]

The resulting estimate represents three years of accumulated storage under the model's assumptions.

### 6.3 Replication

Replication maintains additional copies of data.

A simplified storage estimate is:

\[
S_{replicated} = S_3 \times N
\]

Where \(N\) is the replication factor.

Replication improves redundancy and can support availability and recovery objectives.

It does not automatically provide:

- Backup protection.
- Protection against accidental deletion.
- Point-in-time recovery.
- Protection against application-level corruption.

Replication and backup solve different operational problems.

### 6.4 Storage Overhead

A production storage estimate should account for:

- Database indexes.
- Transaction logs.
- Backups.
- Temporary files.
- Historical records.
- Data retention.
- Compression.
- Replication.
- Recovery reserves.

The implementations distinguish basic projected storage from replicated projected storage. They do not claim to model every storage overhead.

## 7. Availability and Reliability Estimation

Availability represents the proportion of measured time during which a service is available.

\[
Availability =
\frac{Available\ Time}{Total\ Time}
\]

A service with 99.95% availability has an unavailability proportion of:

\[
1 - 0.9995 = 0.0005
\]

For a simplified 30-day month:

\[
Downtime =
43,200 \times 0.0005
\]

\[
Downtime = 21.6\ minutes
\]

### 7.1 Availability Targets

| Availability | Approximate monthly downtime |
|---|---:|
| 99% | 432 minutes |
| 99.9% | 43.2 minutes |
| 99.95% | 21.6 minutes |
| 99.99% | 4.32 minutes |

These figures use a 30-day month and do not define an actual service-level agreement.

An SLA must specify:

- Measurement period.
- Service boundaries.
- Excluded maintenance.
- Failure definitions.
- Monitoring methodology.
- Remedies or service credits.

### 7.2 Reliability Versus Availability

Reliability concerns the probability of operating without failure over a specified period.

Availability considers the proportion of time a system remains operational.

A system may experience frequent failures but recover rapidly, producing relatively high availability.

A system with fewer failures but very long recovery periods may have lower availability.

### 7.3 Redundancy and Failure Domains

Availability-oriented architecture may use:

- Multiple application instances.
- Replicated data stores.
- Independent failure domains.
- Health checks.
- Automated recovery.
- Load balancing.
- Disaster recovery procedures.

Redundancy must be designed around correlated failures.

Two instances in the same failure domain may fail together and therefore provide less protection than their count suggests.

## 8. Performance Requirements and Percentiles

Latency measures the time required to complete an operation.

Common latency percentiles include:

| Metric | Interpretation |
|---|---|
| P50 | Median response time |
| P90 | 90% of observations are at or below this value |
| P95 | 95% of observations are at or below this value |
| P99 | 99% of observations are at or below this value |

Averages can hide slow requests.

For example, a small proportion of extremely slow requests may have limited influence on the average but significantly affect P99 latency.

The five implementations include nearest-rank percentile calculations or corresponding latency evaluation models.

A complete production latency assessment should record:

- Workload characteristics.
- Number of observations.
- Measurement interval.
- Warm-up behavior.
- Network conditions.
- Error rates.
- Application and dependency boundaries.

## 9. Project Effort Estimation

Effort estimation predicts the work required to complete a system or project.

The example divides work into:

| Activity | Estimated hours |
|---|---:|
| Requirements analysis | 80 |
| Architecture design | 120 |
| Implementation | 400 |
| Testing | 140 |
| Deployment | 60 |
| Total | 800 |

### 9.1 Contingency

A contingency allowance accounts for uncertainty.

\[
E_{total} = E_{base}(1+c)
\]

Where:

- \(E_{base}\) = estimated base effort.
- \(c\) = contingency rate.

For 20% contingency:

\[
E_{total} = 800 \times 1.20
\]

\[
E_{total} = 960\ hours
\]

Contingency is not a substitute for identifying risks or estimating individual tasks.

### 9.2 Effort Versus Duration

Effort and duration are different measurements.

Effort is the total amount of work.

Duration is the elapsed time required to complete that work.

A 100-hour task does not necessarily take 100 calendar hours.

Duration depends on:

- Team size.
- Task dependencies.
- Availability of specialists.
- Parallel execution.
- Review requirements.
- External dependencies.
- Integration constraints.

The JavaScript, C++, and Java implementations use dependency graphs to establish a valid execution order.

### 9.3 Dependency Management

A project dependency graph represents relationships between tasks.

Example:

Requirements
    |
    v
Architecture
    |
    v
Implementation
    |
    v
Testing
    |
    v
Deployment

A directed acyclic graph allows tasks to be ordered without violating prerequisites.

A circular dependency indicates an invalid project plan.

The implementations detect cycles rather than silently generating an execution sequence.

A topological ordering establishes a valid order, but it does not calculate the actual critical path or account for resource constraints.

## 10. Financial Estimation

Financial estimation connects resource consumption to expected expenditure.

The example uses three cost categories:

- Compute.
- Storage.
- Network transfer.

The monthly estimate is:

\[
C =
(H_c \times R_c)
+
(G_s \times R_s)
+
(G_n \times R_n)
\]

Where:

- \(H_c\) = compute hours.
- \(R_c\) = compute hourly rate.
- \(G_s\) = storage quantity in GB.
- \(R_s\) = storage price per GB.
- \(G_n\) = network transfer in GB.
- \(R_n\) = network price per GB.

Using the sample inputs:

| Category | Calculation | Monthly cost |
|---|---|---:|
| Compute | 2,000 × $0.12 | $240 |
| Storage | 2,000 × $0.02 | $40 |
| Network | 5,000 × $0.05 | $250 |
| Total | Sum of categories | $530 |

The values are illustrative.

A production cost model may also require:

- Database licensing.
- Managed services.
- Observability.
- Backup storage.
- Support.
- Security services.
- Data transfer between regions.
- Reserved capacity.
- Taxes.
- Operational staffing.

The cost estimate is separate from the feasibility decision. A design may meet performance requirements while exceeding its financial limit.

## 11. Feasibility Assessment

Feasibility evaluation determines whether a proposed design satisfies its mandatory measurable conditions.

The implementations evaluate three example dimensions:

1. Peak throughput.
2. Monthly expenditure.
3. P95 latency.

A design is feasible under the model when all three conditions are satisfied.

\[
PeakRPS \leq CapacityLimit
\]

\[
MonthlyCost \leq BudgetLimit
\]

\[
P95Latency \leq LatencyLimit
\]

The combined decision is:

\[
Feasible =
CapacityOK \land BudgetOK \land LatencyOK
\]

### 11.1 Failure Classification

| Failure | Possible engineering response |
|---|---|
| Peak traffic exceeds capacity | Increase capacity or optimize processing |
| Monthly cost exceeds budget | Revisit resource allocation and usage |
| Latency exceeds target | Investigate application and dependency bottlenecks |

The example feasibility engines return individual violations.

This is more useful than returning only a generic failure because each violated condition requires a different engineering response.

### 11.2 Feasibility Is Not Production Certification

Passing the example checks does not establish that a real system is production-ready.

A complete assessment must also consider:

- Security testing.
- Data integrity.
- Recovery objectives.
- Failure injection.
- Compliance obligations.
- Monitoring.
- Operational readiness.
- Dependency availability.
- Actual load-test evidence.

The assessment is only as reliable as its assumptions and measurements.

## 12. Architecture Implications of Requirements and Estimates

Requirements and estimates influence architecture decisions.

For example:

| Engineering input | Potential architecture implication |
|---|---|
| High read volume | Read optimization, caching, or read replicas |
| High write volume | Write-path optimization and database capacity planning |
| Low latency target | Efficient queries and reduced network round trips |
| High availability | Redundancy and automated recovery |
| Data residency | Region-specific storage and processing |
| Large storage growth | Partitioning, retention, and archival strategies |
| Strict budget | Resource utilization and workload optimization |

These are design considerations rather than automatic architecture decisions.

A caching layer, for example, introduces invalidation and consistency questions.

A read replica introduces replication lag.

A distributed architecture introduces network failures and coordination overhead.

Each proposed component should address a documented requirement or constraint.

## 13. Implementation Architecture

The five source files provide different engineering perspectives on the same domain.

| File | Primary responsibility |
|---|---|
| Python | Repository-independent assessment model, calculations, reporting, and assertions |
| JavaScript | Event-driven requirement registry, asynchronous reporting, dependency graph, and policy evaluation |
| C++17 | Typed workload model, capacity calculations, project planning, and feasibility engine |
| Java 17 | Enterprise domain records, registry services, immutable results, and feasibility evaluation |
| PostgreSQL | Relational storage, integrity enforcement, calculation functions, and analytical views |

### 13.1 Python Implementation

The Python implementation uses:

- Dataclasses for domain records.
- Enums for controlled categories.
- Immutable requirement and workload objects.
- Dictionaries for report generation.
- Lists for requirements and constraints.
- Validation methods.
- Exception handling.
- Standard-library JSON and file operations.
- Assertions for automated checks.

The assessment is generated as `system_design_assessment.json`.

The report includes:

- Requirement traceability.
- Requirement category coverage.
- Workload assumptions.
- Capacity calculations.
- Storage projections.
- Project effort.
- Illustrative cost.
- SLA evaluation.

The report is written through a temporary file followed by atomic replacement.

### 13.2 JavaScript Implementation

The JavaScript implementation emphasizes state management and event-driven engineering.

Its main structures include:

- `Map` for unique requirement registration.
- `Set` for dependency relationships.
- Classes for domain and service behavior.
- Frozen objects for immutable data.
- Explicit error codes.
- Asynchronous file operations using Promises.
- Scenario evaluation.
- Dependency-cycle detection.

The `RequirementRegistry` rejects duplicate identifiers.

The `WorkloadModel` validates input before performing calculations.

The `DependencyGraph` uses depth-first traversal and detects circular dependencies.

The asynchronous report writer protects against partially written output and uses restricted file permissions.

### 13.3 C++17 Implementation

The C++ implementation emphasizes typed domain modeling and computational control.

It uses:

- Structures for requirements and estimates.
- Enumerations for requirement types and priorities.
- `map` for deterministic requirement registration.
- `set` for dependency tracking.
- STL algorithms for searching and sorting.
- Exceptions for invalid inputs.
- `long double` for large storage calculations.
- Overflow checks for request-volume multiplication.

The `FeasibilityEngine` separates system measurements from feasibility limits.

This separation allows multiple scenarios to be evaluated against the same policy.

The dependency graph uses depth-first traversal to detect invalid task relationships.

### 13.4 Java 17 Implementation

The Java implementation models an enterprise assessment domain.

Its main design features include:

- Records for immutable domain data.
- Enums for controlled state.
- Dedicated registry and service classes.
- Defensive copying of collections.
- Validation at record construction.
- Custom exceptions.
- Streams for requirement coverage.
- Separate capacity, effort, and feasibility services.

`RequirementRegistry` maintains requirement uniqueness.

`CapacityEstimator` calculates workload projections.

`EffortEstimator` calculates task effort and contingency.

`FeasibilityService` evaluates measurements against predefined limits.

`ProjectPlan` maintains task prerequisites and rejects circular dependencies.

### 13.5 PostgreSQL Implementation

The SQL implementation models the assessment as a relational workflow.

Its principal relationships are:

Organizations
    |
    v
Systems
    |
    +---- Requirements
    |
    +---- System Constraints
    |
    +---- Workload Models
    |         |
    |         v
    |     Capacity Estimates
    |
    +---- Project Tasks
    |         |
    |         v
    |     Task Dependencies
    |
    +---- Cost Models
    |
    +---- Feasibility Assessments

The database provides:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Partial indexes.
- Analytical views.
- PL/pgSQL functions.
- Triggers.
- Recursive CTEs.
- Transactions.

Database constraints reject invalid data independently of application-level validation.

The capacity function calculates and stores a new estimate.

The cost function calculates monthly expenditure.

The effort function aggregates project tasks.

The feasibility function updates the assessment state using explicit capacity, cost, and latency limits.

## 14. Database Integrity and Performance

### 14.1 Primary Keys

Primary keys provide stable identifiers for relational records.

For example:

- `system_id`
- `requirement_id`
- `workload_id`
- `estimate_id`
- `assessment_id`

They allow records to be referenced without relying on mutable descriptive text.

### 14.2 Foreign Keys

Foreign keys enforce valid relationships.

A requirement must reference an existing system.

A capacity estimate must reference an existing workload model.

A feasibility assessment must reference valid workload and cost records.

This prevents orphaned records.

### 14.3 Unique Constraints

Unique constraints prevent duplicate business identifiers.

Examples include:

- System name and version within an organization.
- Requirement code within a system.
- Workload scenario name within a system.
- Project task name within a system.

### 14.4 Check Constraints

Check constraints enforce row-level conditions.

Examples include:

- Positive user counts.
- Valid replication factors.
- Non-negative cost inputs.
- Availability values between zero and one.
- Non-negative estimated hours.

Cross-row validation is handled by database functions rather than ordinary row-level check constraints.

### 14.5 Indexing

The SQL implementation includes indexes for common access patterns.

| Index | Purpose |
|---|---|
| Organization and system name | System discovery |
| System, category, and priority | Requirement filtering |
| Unverified requirements | Acceptance readiness |
| System and risk | Constraint analysis |
| Workload and calculation date | Latest capacity result |
| System and feasibility status | Assessment reporting |
| Prerequisite task | Dependency traversal |

Indexes improve retrieval but add storage and write overhead.

Their usefulness should be validated with actual query plans and representative data volumes.

### 14.6 Views

Views provide reusable reporting structures.

The implementation defines:

- `requirement_coverage_report`
- `capacity_dashboard`
- `feasibility_dashboard`

These views keep reporting queries consistent without duplicating the underlying calculations.

### 14.7 Recursive CTEs

The project dependency report uses a recursive common table expression.

It traverses prerequisite relationships and records dependency depth.

A visited-node array prevents revisiting the same node along a traversal path.

The application implementations perform explicit cycle detection. The SQL dependency table prevents self-dependencies, but a production database would require an additional transactional validation mechanism to prevent multi-row dependency cycles.

## 15. Validation, Error Handling, and Security

Validation should occur at multiple boundaries.

### 15.1 Input Validation

The source implementations reject:

- Empty requirement identifiers.
- Missing descriptions.
- Duplicate requirement codes.
- Invalid requirement categories.
- Negative cost inputs.
- Zero user counts.
- Invalid availability targets.
- Invalid growth rates.
- Empty percentile datasets.
- Circular project dependencies.
- Invalid task estimates.

### 15.2 Numeric Safety

Capacity calculations can involve very large values.

The implementations use different techniques:

| Language | Numeric protection |
|---|---|
| Python | Arbitrary-precision integers and finite floating-point checks |
| JavaScript | Safe-integer validation and finite-number checks |
| C++17 | Overflow checks and extended floating-point calculations |
| Java 17 | Exact integer multiplication and finite-number validation |
| PostgreSQL | Explicit numeric precision and check constraints |

Floating-point calculations are suitable for illustrative engineering estimates, but financial calculations in production systems should use explicit decimal precision.

### 15.3 Security Considerations

A real implementation should enforce:

- Authentication.
- Role-based authorization.
- Least-privilege database permissions.
- Encryption at rest.
- Encryption in transit.
- Audit logging.
- Sensitive-data minimization.
- Secret management.
- Secure backup handling.
- Input validation.
- Restricted report-file access.

The example applications do not implement authentication or a network-facing API.

The PostgreSQL schema defines relational integrity but does not establish production authorization policies.

These controls must be implemented in the deployment environment.

## 16. Limitations and Engineering Trade-offs

The calculations are deliberately transparent and use simplified models.

Important limitations include:

| Area | Limitation |
|---|---|
| Traffic | Assumes a simplified average-to-peak multiplier |
| Storage | Does not model complete database overhead |
| Replication | Multiplies storage by a configured factor |
| Availability | Uses a simplified 30-day monthly period |
| Cost | Uses illustrative resource prices |
| Effort | Does not calculate team-dependent scheduling |
| Dependencies | Produces a valid order, not a full critical-path schedule |
| Feasibility | Evaluates a limited set of measurable conditions |
| Performance | Does not replace load testing |
| Security | Does not perform a security audit |

Estimates should be updated when measured information becomes available.

A useful engineering practice is to maintain three workload scenarios:

- Expected: normal projected operating conditions.
- Stress: elevated demand and resource consumption.
- Failure: degraded operation under selected component failures.

The PostgreSQL implementation includes expected and stress workload records. Its feasibility examples demonstrate that a system can satisfy one scenario and fail another.

## 17. Execution and Verification

### Python

Requirements: Python 3.10 or later.

Run:

`python system_design_fundamentals.py`

The script performs assertions and creates `system_design_assessment.json` in the current working directory.

### JavaScript

Requirements: Node.js 18 or later.

Run:

`node system_design_fundamentals.js`

The program executes its validation tests and asynchronously writes `system_design_assessment.json`.

### C++17

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic system_design_fundamentals.cpp -o system_design_fundamentals`

Run:

`./system_design_fundamentals`

On Windows PowerShell:

`.\system_design_fundamentals.exe`

### Java 17

Compile:

`javac SystemDesignFundamentals.java`

Run:

`java SystemDesignFundamentals`

### PostgreSQL

Execute the complete SQL script using a PostgreSQL 15 or later database.

The script creates the `system_design` schema, tables, functions, views, indexes, sample data, and demonstration queries.

It must be executed with permission to create schemas, types, tables, functions, and triggers.

The SQL uses a transaction for schema initialization and sample-data insertion. Reporting queries execute after the transaction commits.

## 18. Engineering Interpretation

The central relationship between the implemented concepts is:

Requirements define expected system behavior.

Constraints define permissible design boundaries.

Assumptions establish the inputs used for engineering calculations.

Estimation converts those inputs into expected resource and effort requirements.

Capacity analysis evaluates whether the system can handle the projected workload.

Cost analysis evaluates the financial consequences.

Feasibility assessment determines whether the design satisfies its defined limits.

Verification provides evidence that the implemented system meets its requirements.

A credible system design therefore depends on traceable requirements, explicit assumptions, measurable targets, validated calculations, and documented engineering trade-offs.
