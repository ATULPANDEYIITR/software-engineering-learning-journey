# System Design Process: Functional and Non-Functional Requirements

## 1. System Design Fundamentals

System design is the structured process of translating business needs into a technical solution that satisfies defined functional capabilities and quality expectations.

It connects business analysis, requirements engineering, architecture, implementation planning, verification, and operational readiness.

The system design process addresses two fundamental questions:

1. What must the system do?
2. How well must the system perform those responsibilities?

The first question concerns functional requirements. The second concerns non-functional requirements.

A complete design must address both categories before implementation decisions are finalized.

## 2. Functional Requirements

Functional requirements describe the capabilities, operations, and business rules that a system must implement.

They define observable system behavior in response to users, external systems, and internal events.

Examples include:

- User registration and authentication.
- Order creation and cancellation.
- Payment processing.
- Transaction history retrieval.
- Data validation.
- Role-based access control.
- Report generation.
- Notification delivery.

### 2.1 Requirement structure

A functional requirement should identify:

| Element | Purpose |
|---|---|
| Identifier | Unique requirement reference |
| Title | Short description |
| Description | Required system behavior |
| Stakeholder | Originating business or technical stakeholder |
| Priority | Relative implementation importance |
| Dependencies | Other requirements needed first |
| Acceptance criteria | Conditions for successful verification |
| Status | Current lifecycle state |
| Estimated effort | Expected implementation effort |

### 2.2 Acceptance criteria

Acceptance criteria define the conditions that demonstrate whether a requirement has been implemented correctly.

For example:

**Requirement:** FR-002, Order Processing.

Acceptance criteria:

- Valid orders must be persisted.
- Invalid orders must be rejected.
- Duplicate idempotency keys must not create duplicate orders.
- Unauthorized users must not submit orders for another customer.

Acceptance criteria should be testable and sufficiently precise to prevent different interpretations between business stakeholders and developers.

## 3. Non-Functional Requirements

Non-functional requirements describe the quality attributes, operating constraints, and measurable service expectations of a system.

They influence architecture, infrastructure, database selection, security controls, deployment strategies, and operational procedures.

Unlike functional requirements, they generally describe measurable characteristics of system behavior rather than individual business operations.

### 3.1 Important quality attributes

| Attribute | Meaning | Example |
|---|---|---|
| Performance | Response speed and processing efficiency | p95 API latency <= 200 ms |
| Availability | Proportion of time a service is usable | Monthly availability >= 99.95% |
| Scalability | Ability to handle increasing workload | Three times baseline traffic |
| Security | Protection against unauthorized access and attacks | TLS and access controls |
| Reliability | Ability to operate correctly over time | Consistent transaction processing |
| Maintainability | Ease of modifying and supporting software | Modular architecture |
| Usability | Ease of successful user interaction | Clear transaction workflow |
| Observability | Ability to understand internal system behavior | Logs, metrics and traces |
| Portability | Ability to operate across supported environments | Deployment across compatible environments |

### 3.2 Measurable requirements

A non-functional requirement should avoid vague descriptions.

For example:

| Weak statement | Measurable statement |
|---|---|
| The system must be fast. | p95 response latency must not exceed 200 ms under the specified workload. |
| The system must be available. | Monthly availability must be at least 99.95%. |
| The system must scale. | The application must support three times baseline traffic. |
| The system must be secure. | External communication must use TLS 1.2 or higher. |
| The system must be reliable. | Recovery procedures and transaction integrity must be tested against defined failure scenarios. |

A measurable requirement identifies the metric, target, measurement conditions, and verification method.

A target without a defined measurement environment can lead to misleading acceptance results.

## 4. Functional Versus Non-Functional Requirements

The two categories are related but should not be treated as interchangeable.

| Dimension | Functional | Non-functional |
|---|---|---|
| Primary concern | System behavior | System quality |
| Main question | What does the system do? | How well does it do it? |
| Typical unit | Operation or capability | Metric or quality attribute |
| Verification | Functional and acceptance tests | Performance, security and reliability tests |
| Example | Submit an order | Process 1,000 requests per second |
| Architectural influence | Business operations and application behavior | Infrastructure and architectural characteristics |

Consider an order management application.

The ability to submit an order is functional.

The ability to process orders within a defined response time is non-functional.

The first requirement establishes the business capability. The second constrains the implementation of that capability.

A system can satisfy its functional requirements and still be unacceptable because of poor availability, weak security, or inadequate performance.

Likewise, a highly available application is not useful if it cannot perform its required business operations.

## 5. System Design Process

The implementations use a structured workflow connecting business requirements with architecture and verification.

### 5.1 Design lifecycle

Business problem identification  
↓  
Stakeholder identification  
↓  
Requirements elicitation  
↓  
Functional and non-functional classification  
↓  
Requirement prioritization  
↓  
Dependency identification  
↓  
Acceptance criteria definition  
↓  
Architecture design  
↓  
Architecture decision documentation  
↓  
Capacity and risk assessment  
↓  
Quality verification  
↓  
Design readiness assessment

### 5.2 Requirements elicitation

Requirements elicitation identifies what different stakeholders expect from the system.

Typical stakeholder categories include:

- Product owners.
- Business analysts.
- End users.
- Software engineers.
- Solution architects.
- Security engineers.
- Database administrators.
- Operations teams.
- Compliance and governance teams.

Stakeholders may have conflicting expectations.

For example, a business stakeholder may prioritize rapid feature delivery while the security team requires additional authorization controls.

The design process must record these constraints and make trade-offs explicit.

### 5.3 Requirement classification

Every requirement is assigned one of two categories:

- `functional`
- `non_functional`

Non-functional requirements also receive a quality attribute classification.

The implementations reject inconsistent classification, such as a functional requirement containing a non-functional quality target.

### 5.4 MoSCoW prioritization

The implementations use four priority levels.

| Priority | Meaning |
|---|---|
| Must | Essential for the required system outcome |
| Should | Important but not immediately essential |
| Could | Useful when resources permit |
| Won't | Explicitly excluded from the current scope |

Prioritization supports scope control and resource allocation.

Priority does not indicate implementation status. A mandatory requirement can remain proposed or rejected until its lifecycle is updated.

### 5.5 Dependency analysis

Some requirements depend on other requirements.

For example:

- Order processing depends on user authentication.
- Order tracking depends on order creation.
- Order history depends on authenticated access.

These relationships form a directed graph.

A dependency graph can be represented as:

`FR-001 Authentication`

↓  

`FR-002 Order Processing`

↓

`FR-003 Order Tracking`

The implementations use graph traversal to detect:

- Missing dependencies.
- Circular dependencies.
- Invalid self-dependencies.
- Requirements that cannot be resolved in the expected order.

Python and Java use recursive depth-first traversal. C++17 uses the same graph principle through STL containers and a three-state visitation model. PostgreSQL uses a recursive common table expression.

For a graph containing \(V\) requirements and \(E\) dependency relationships, dependency validation takes:

\[
O(V+E)
\]

### 5.6 Acceptance and verification

Acceptance criteria establish the expected result of a requirement.

Verification determines whether that result has been achieved.

The distinction is important:

- A requirement may be approved without being implemented.
- An implemented requirement may not yet be verified.
- A verified requirement represents a completed lifecycle state in the implemented model.

Typical verification methods include unit testing, integration testing, load testing, security testing, manual testing, and operational monitoring.

## 6. Architecture Design

Architecture design translates requirements into a technical structure.

It identifies system components, their responsibilities, communication mechanisms, data ownership, infrastructure requirements, and failure-handling strategies.

### 6.1 Architecture decisions

The implementations use Architecture Decision Records (ADRs).

An ADR documents:

| Element | Description |
|---|---|
| Decision ID | Unique reference |
| Title | Architectural subject |
| Context | Problem or constraint |
| Decision | Selected technical approach |
| Consequences | Expected benefits and limitations |
| Alternatives | Other approaches considered |
| Related requirements | Requirements influencing the decision |

Two decisions are implemented in the example system.

**ADR-001: Stateless application services**

Application instances use centralized session management rather than relying on local in-memory session state.

This supports horizontal scaling, while introducing a dependency on the availability of centralized session infrastructure.

**ADR-002: Transactional relational persistence**

PostgreSQL provides transactional persistence for order operations.

Unique idempotency keys help prevent duplicate processing when clients retry requests.

The decision improves transaction integrity but introduces database capacity, connection management, and operational considerations.

### 6.2 Architecture and requirements traceability

Architecture decisions should connect to the requirements they address.

This relationship supports:

- Understanding why a technology was selected.
- Identifying requirements affected by an architectural change.
- Reviewing design trade-offs.
- Evaluating whether a decision remains appropriate.
- Maintaining evidence for technical governance.

## 7. Performance and Capacity Planning

Capacity planning estimates the resources needed to handle expected traffic.

The implementations use daily active users, requests per user, peak multipliers, average response time, and target utilization.

### 7.1 Request-rate calculation

Daily request volume:

\[
R_d = U_d \times R_u
\]

Where:

- \(R_d\) = daily requests.
- \(U_d\) = daily active users.
- \(R_u\) = requests per user.

Average requests per second:

\[
R_{avg} = \frac{R_d}{86400}
\]

Peak request rate:

\[
R_{peak} = R_{avg} \times P
\]

Where \(P\) is the peak multiplier.

### 7.2 Concurrency estimation

The implementations apply Little's Law:

\[
L = \lambda W
\]

Where:

- \(L\) = average number of concurrent requests.
- \(\lambda\) = request arrival rate.
- \(W\) = average response time in seconds.

Estimated concurrency:

\[
C = R_{peak} \times \frac{T_{ms}}{1000}
\]

Recommended concurrency with a utilization target:

\[
C_{recommended} =
\left\lceil
\frac{C}{U}
\right\rceil
\]

Where \(U\) is the target utilization expressed between zero and one.

### 7.3 Example

The example system uses:

| Parameter | Value |
|---|---:|
| Daily active users | 100,000 |
| Requests per user | 20 |
| Peak multiplier | 5 |
| Average response time | 200 ms |
| Target utilization | 70% |

Daily requests:

\[
100000 \times 20 = 2000000
\]

Average request rate:

\[
\frac{2000000}{86400}
\approx 23.15
\]

Peak request rate:

\[
23.15 \times 5 \approx 115.74
\]

Estimated concurrency:

\[
115.74 \times 0.2 \approx 23.15
\]

These values provide an initial planning estimate, not a complete infrastructure sizing decision.

Real capacity planning must also account for database connections, CPU utilization, memory, queue depth, network throughput, cache behavior, request distribution, and downstream dependencies.

## 8. Availability and Service-Level Objectives

Availability measures the proportion of a defined observation period during which a service satisfies its availability criteria.

An availability target is commonly expressed as a percentage.

\[
Availability =
\frac{Total\ Time-Downtime}{Total\ Time}
\times 100
\]

The allowed downtime budget is:

\[
Downtime =
Period \times
\left(1-\frac{Availability}{100}\right)
\]

For a 30-day period:

| Availability | Approximate downtime budget |
|---|---:|
| 99% | 432 minutes |
| 99.9% | 43.2 minutes |
| 99.95% | 21.6 minutes |
| 99.99% | 4.32 minutes |

An availability target must define its observation period and measurement method.

An SLO is a service-level objective. An SLA is a formal service-level agreement that may include contractual commitments and remedies.

The two terms should not be treated as identical.

## 9. Risk Assessment

System design involves uncertainty and potential failure.

The implementations use a probability-impact matrix.

\[
Risk\ Score = Probability \times Impact
\]

Both values range from 1 to 5.

| Score | Risk classification |
|---|---|
| 1–7 | Low |
| 8–14 | Medium |
| 15–19 | High |
| 20–25 | Critical |

The example risks include:

- Database saturation during traffic spikes.
- Unauthorized access to customer information.
- Insufficient operational visibility.

Risk assessment helps identify architectural weaknesses before implementation.

A risk score is a prioritization aid, not a precise statistical probability of system failure.

## 10. Design Readiness

Design readiness evaluates whether the available requirements and architecture decisions provide a sufficiently complete basis for implementation.

The implementations evaluate:

1. Requirement registration.
2. Requirement classification.
3. Dependency integrity.
4. Approval coverage.
5. Acceptance criteria.
6. Measurable quality targets.
7. Architecture decisions.
8. Quality gate results.

The readiness calculation is deliberately stricter than simple requirement approval.

An approved requirement does not establish that the system has been implemented or tested successfully.

Likewise, an acceptable performance measurement does not prove that every production quality objective has been satisfied.

A production readiness assessment would require additional evidence, including security verification, failure recovery, monitoring, deployment validation, and operational ownership.

---

## 11. Python Implementation

The Python program provides a requirements engineering simulator.

### 11.1 Domain structures

The implementation uses:

- `Enum` for requirement categories, priority, status, quality attributes, and risk levels.
- `dataclass` for structured requirement, stakeholder, risk, capacity, and architecture decision objects.
- `dict` for requirement registration and lookup.
- `set` for dependency relationships.
- `list` for acceptance criteria and evaluation results.

### 11.2 Requirement lifecycle

The `Requirement` class implements controlled state transitions.

Supported transitions:

| Current state | Allowed next states |
|---|---|
| Proposed | Approved, Rejected |
| Approved | Implemented, Rejected |
| Implemented | Verified, Approved |
| Verified | None |
| Rejected | Proposed |

Invalid transitions raise exceptions.

### 11.3 Requirement manager

`RequirementManager` handles:

- Requirement registration.
- Duplicate identifier detection.
- Requirement retrieval.
- Status changes.
- Dependency validation.
- Classification-based filtering.
- Priority filtering.
- Traceability reporting.

### 11.4 Quality and capacity services

`QualityEvaluator` evaluates measurable quality targets.

`CapacityModel` calculates request rates and concurrency.

`AvailabilityCalculator` determines downtime budgets and measured availability.

`DesignReadiness` evaluates the completeness of the design model.

### 11.5 Persistence

`DesignRepository` writes the traceability matrix to JSON.

The implementation writes to a temporary file before replacing the destination. This reduces the risk of leaving a partially written design document.

### 11.6 Execution

Run:

`python system_design.py`

The script requires Python 3.10 or later and uses only the standard library.

It prints the requirement register, quality results, capacity estimates, risks, and readiness assessment.

It also creates `system_design_requirements.json` in the current working directory.

---

## 12. JavaScript Implementation

The JavaScript program uses an event-driven approach to requirement management.

### 12.1 Event-driven architecture

`RequirementService` extends Node.js `EventEmitter`.

It emits:

- `requirement:created`
- `requirement:statusChanged`

These events allow other components to react to requirement changes without being tightly coupled to the service.

For example, an audit component can consume status-change events to record lifecycle transitions.

### 12.2 Immutable requirement objects

The implementation uses:

- `Object.freeze()` for immutable requirement records.
- `Map` for requirement lookup.
- `Set` for dependency relationships.
- `EventEmitter` for event notification.
- `Promise` and `async/await` for document persistence.

This design separates state changes from event consumers.

### 12.3 Policy evaluation

`QualityPolicy` represents a quality target and its comparison direction.

Two comparison types are supported:

- Minimum: actual value must be greater than or equal to the target.
- Maximum: actual value must be less than or equal to the target.

This distinction is important because lower latency is desirable, while higher availability is desirable.

### 12.4 Asynchronous persistence

`DesignDocumentStore` writes structured JSON asynchronously.

It uses a unique temporary filename and renames the completed file to its destination.

The implementation also attempts temporary-file cleanup when persistence fails.

### 12.5 Execution

Run:

`node system_design.js`

Requirements:

- Node.js 18 or later.
- No external npm packages.

The program generates `system_design_document.json`.

---

## 13. C++17 Implementation

The C++ implementation focuses on domain modeling, validation, and efficient governance evaluation.

### 13.1 Domain modeling

It uses:

- `struct` for requirement, risk, capacity, and architecture decision data.
- `enum class` for controlled classifications.
- `map` for requirement lookup.
- `set` for dependency relationships.
- `vector` for ordered collections.
- STL algorithms for sorting and evaluation.
- Exceptions for validation and state conflicts.

### 13.2 Dependency graph

`RequirementRegistry` stores requirements in a map.

Its dependency validator uses depth-first search with three visitation states:

- Unvisited.
- Visiting.
- Visited.

A requirement encountered while already being visited indicates a cycle.

This method detects circular dependencies without repeatedly traversing completed subgraphs.

### 13.3 Governance engine

`DesignGovernanceEngine` evaluates:

- Total requirements.
- Functional requirements.
- Non-functional requirements.
- Approved requirements.
- Quality evaluation results.
- Architecture decision references.
- Overall design readiness.

### 13.4 Performance considerations

The implementation uses associative containers for identifier-based lookup and sets for dependency membership checks.

For \(V\) requirements and \(E\) dependencies, graph validation takes \(O(V+E)\).

The use of ordered maps provides predictable ordering for demonstration and reporting. An unordered map could improve average lookup performance for larger registries, at the cost of deterministic iteration order.

### 13.5 Compilation

Compile using:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic system_design.cpp -o system_design`

Run:

`./system_design`

The program uses no external libraries.

---

## 14. Java 17 Implementation

The Java implementation models an enterprise-oriented requirements governance service.

### 14.1 Explicit domain types

The program uses:

- Records for immutable domain objects.
- Enums for controlled states.
- Interfaces through Java's functional `Predicate` type for filtering.
- Collections for requirement and decision registries.
- Streams for filtering, counting, and reporting.
- Custom exceptions for invalid operations.

### 14.2 Immutable records

`Requirement` is implemented as a record.

Its constructor validates inputs and creates immutable copies of acceptance criteria and dependencies.

A status change creates a new requirement record through `withStatus()` rather than modifying an existing record.

This approach makes state transitions easier to audit.

### 14.3 Service layer

The `RequirementService` manages registration, retrieval, filtering, transitions, and audit events.

Synchronized operations provide basic protection against concurrent modifications within the service instance.

A production distributed application would also require persistent transaction boundaries and concurrency control in its database.

### 14.4 Policy objects

`QualityPolicy` represents an explicit quality evaluation rule.

`RequirementStatePolicy` defines permitted state transitions.

`DesignGovernanceService` evaluates the readiness of the system design.

This separation prevents business rules from being scattered across unrelated classes.

### 14.5 Execution

Compile:

`javac --release 17 SystemDesignProcess.java`

Run:

`java SystemDesignProcess`

The implementation requires Java 17 and no third-party dependencies.

---

## 15. PostgreSQL Implementation

The PostgreSQL script models a persistent relational requirements management system.

The schema is named `system_design`.

### 15.1 Relational model

The database contains the following principal entities:

| Table | Responsibility |
|---|---|
| `stakeholders` | Business and technical stakeholders |
| `systems` | Systems under design |
| `requirements` | Functional and non-functional requirements |
| `acceptance_criteria` | Requirement verification conditions |
| `requirement_dependencies` | Dependency relationships |
| `quality_measurements` | Measured quality attributes |
| `architecture_decisions` | Architecture decision records |
| `decision_requirements` | Decision-to-requirement traceability |
| `design_risks` | Risk assessment and mitigation |
| `capacity_scenarios` | Workload and capacity assumptions |
| `availability_targets` | Availability objectives |
| `requirement_audit` | Requirement status history |

### 15.2 Integrity constraints

The schema uses:

- Primary keys for entity identification.
- Foreign keys for relationships.
- Unique constraints for requirement codes.
- Check constraints for valid values.
- Enum types for controlled classifications.
- JSONB for architecture alternatives.
- Indexes for common lookup and reporting operations.

A significant constraint ensures that non-functional requirements have a quality attribute and measurable target, while functional requirements cannot contain those fields.

### 15.3 Triggers

Two triggers maintain requirement metadata and audit status changes.

`trg_requirement_metadata` updates modification timestamps and increments the requirement version when its status changes.

`trg_requirement_status_audit` records the old status, new status, timestamp, database user, and revision.

### 15.4 Stored functions

| Function | Purpose |
|---|---|
| `transition_requirement` | Validates and processes requirement state changes |
| `validate_requirement_dependencies` | Detects dependency cycles |
| `evaluate_quality_measurement` | Evaluates a measured quality target |
| `calculate_capacity` | Estimates request rates and concurrency |
| `calculate_downtime_budget` | Calculates permitted downtime |
| `evaluate_risk_level` | Classifies risk using probability and impact |

### 15.5 Views

The script defines reporting views:

- `requirement_register`
- `requirement_coverage`
- `system_requirement_summary`
- `design_readiness`

These views reduce repeated joins and provide consistent reporting structures.

### 15.6 Transactions

Requirement workflow processing uses explicit transactions.

The state transition function locks the relevant requirement row with `FOR UPDATE` before checking and changing its state.

An invalid transition raises an exception, allowing the transaction to be rolled back.

### 15.7 Execution

Run:

`psql -U postgres -d postgres -f system_design.sql`

The script creates its own schema and sample records.

It intentionally recreates the `system_design` schema, so existing data in that schema will be deleted when the script is rerun.

---

## 16. Performance, Security, and Reliability Considerations

### 16.1 Performance

The design model considers:

- Indexed identifier-based retrieval.
- Efficient dependency graph traversal.
- Aggregated requirement reporting.
- Measurement history indexing.
- Avoidance of repeated full-table scans where indexed lookups are appropriate.
- Capacity estimates based on workload assumptions.

For larger enterprise systems, additional measures may include pagination, partitioning of audit history, cached reporting results, and asynchronous verification workflows.

### 16.2 Security

Requirements management systems may contain confidential business and architectural information.

Important controls include:

- Role-based access control.
- Least-privilege database permissions.
- Authentication and authorization.
- Parameterized database queries.
- Encryption in transit.
- Protection of sensitive stored data.
- Audit logging.
- Controlled access to architecture decision records.
- Secure backup and recovery procedures.

The example implementations model requirements and governance data. They do not constitute a complete production authentication or authorization service.

### 16.3 Reliability

A reliable system design process must account for failures in both application components and infrastructure.

Relevant failure scenarios include:

- Database unavailability.
- Network interruption.
- Duplicate client requests.
- Dependency service failures.
- Unexpected traffic spikes.
- Invalid configuration.
- Incomplete data persistence.
- Failed quality gates.

Each failure scenario should have an appropriate prevention, detection, recovery, or mitigation strategy.

### 16.4 Design trade-offs

| Decision | Benefit | Trade-off |
|---|---|---|
| Stateless services | Horizontal scalability | Requires external state management |
| Relational persistence | Transactional integrity | Requires database capacity management |
| Centralized observability | Operational visibility | Additional infrastructure and storage |
| Strict acceptance criteria | More reliable verification | Higher requirements-definition effort |
| Higher availability targets | Reduced downtime budget | Greater infrastructure and operational cost |
| Immutable domain records | Controlled state changes | Additional object creation |

## 17. Implementation Comparison

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Requirement registration | Yes | Yes | Yes | Yes | Yes |
| Classification | Yes | Yes | Yes | Yes | Yes |
| MoSCoW priority | Yes | Yes | Yes | Yes | Yes |
| Dependency validation | Yes | Yes | Yes | Yes | Yes |
| State transitions | Yes | Yes | Yes | Yes | Yes |
| Quality evaluation | Yes | Yes | Yes | Yes | Yes |
| Capacity calculation | Yes | Yes | Yes | Yes | Yes |
| Availability calculation | Yes | Yes | Yes | Yes | Yes |
| Architecture decisions | Yes | Yes | Yes | Yes | Yes |
| Risk assessment | Yes | No | Yes | Yes | Yes |
| Audit history | No | Event-driven | No | Yes | Yes |
| JSON persistence | Yes | Yes | No | No | JSONB |
| Relational constraints | No | No | No | No | Yes |

The implementations provide complementary perspectives rather than identical application architectures.

Python emphasizes requirements analysis and simulation.

JavaScript emphasizes event-driven processing and asynchronous persistence.

C++17 emphasizes domain modeling, dependency analysis, and governance evaluation.

Java 17 emphasizes enterprise service boundaries, immutable records, policy objects, and audit events.

PostgreSQL provides persistent relational integrity, transactional processing, and reporting.

## 18. Limitations of the Model

The examples implement a focused requirements engineering workflow rather than a complete enterprise architecture management platform.

The following areas require additional implementation in a production environment:

- Authentication and role-based authorization.
- Multi-user collaboration.
- Distributed transaction management.
- Requirement change impact analysis.
- Version comparison and historical snapshots.
- Automated integration with development and testing systems.
- Full production load testing.
- Distributed tracing and monitoring infrastructure.
- Formal security verification.
- Disaster recovery testing.
- Automated architecture compliance checks.
- Governance approval workflows.

Capacity estimates use simplified workload assumptions. Little's Law does not replace load testing or infrastructure benchmarking.

Availability calculations assume a defined observation period and do not automatically account for maintenance exclusions or contractual measurement rules.

The dependency validation examples are appropriate for controlled workflows. Concurrent modifications to a production dependency graph require transaction-level coordination to preserve graph-wide integrity.

The design readiness assessment is a structural gate, not a certification that a system is production-ready.

## 19. Technical Execution Reference

| Deliverable | Filename | Runtime |
|---|---|---|
| Python | `system_design.py` | Python 3.10+ |
| JavaScript | `system_design.js` | Node.js 18+ |
| C++17 | `system_design.cpp` | C++17 compiler |
| Java 17 | `SystemDesignProcess.java` | Java 17 |
| PostgreSQL | `system_design.sql` | PostgreSQL 15+ |

All five implementations use built-in language capabilities or standard database functionality. No third-party application dependencies are required.

The central engineering distinction remains consistent across the implementations: functional requirements define the capabilities a system must provide, while non-functional requirements define the measurable quality and operating constraints under which those capabilities must be delivered.
