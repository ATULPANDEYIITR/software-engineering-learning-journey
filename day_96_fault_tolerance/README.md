# Fault Tolerance, Redundancy and Graceful Degradation

## 1. Technical Scope

Fault tolerance is the ability of a system to continue delivering an acceptable level of service when one or more components fail.

A fault-tolerant architecture identifies potential failures, limits their effects, provides alternative execution paths and restores normal operation when failed components recover.

Three related concepts form the foundation of this implementation:

| Concept | Meaning | Operational purpose |
|---|---|---|
| Fault tolerance | Continued operation despite component failures | Preserve service availability |
| Redundancy | Multiple components or resources provide overlapping capabilities | Remove single points of failure |
| Graceful degradation | Reduced functionality when full functionality cannot be maintained | Preserve essential operations |

The implementations use a distributed inventory service with a primary API, secondary replicas, a reporting component and cached responses.

The architecture separates component health, failure detection, execution decisions and recovery mechanisms.

## 2. Faults, Errors and Failures

These terms describe different stages of a reliability problem.

- Fault: An underlying defect or abnormal condition.
- Error: An incorrect internal state resulting from a fault.
- Failure: The inability of a component or system to provide its required service.

For example, a network interface failure is a fault. A failed connection attempt is an error. The inability of the inventory API to return a response is a service failure.

A failure can affect an individual component without causing an overall system failure.

The implementations distinguish component-level availability from service-level availability.

## 3. Redundancy Models

Redundancy provides alternative resources when the primary resource becomes unavailable.

### 3.1 Active redundancy

Multiple replicas operate simultaneously and can accept requests.

A load balancer distributes requests across available components. This model can increase throughput and availability.

The implementations use component selection and replica failover to demonstrate this behavior.

### 3.2 Passive redundancy

A secondary component remains available for activation when the primary component fails.

A health-monitoring mechanism identifies the failure and redirects subsequent requests to the standby component.

This arrangement can reduce infrastructure costs but introduces recovery and synchronization considerations.

### 3.3 N+1 redundancy

An architecture contains enough capacity to operate normally while retaining one additional component.

For example, three active components with one additional standby component can tolerate the loss of one component without necessarily reducing service capacity.

The actual tolerance depends on workload distribution and the capacity of the remaining components.

### 3.4 Geographic redundancy

Replicas operate in different geographic regions or availability zones.

Geographic separation reduces exposure to localized infrastructure failures.

It does not automatically protect against common software defects, shared credentials, configuration mistakes or failures in centralized dependencies.

## 4. Graceful Degradation

Graceful degradation means preserving essential operations when some system capabilities become unavailable.

An inventory service may provide the following functionality:

| Operational condition | Service behavior |
|---|---|
| All components healthy | Complete inventory operations |
| Primary component failed | Redirect requests to a replica |
| Reporting service failed | Continue inventory operations without reporting |
| Database temporarily unavailable | Return eligible cached information |
| All execution components failed | Return a controlled unavailable response |

Graceful degradation requires explicit decisions about which capabilities are essential and which can be temporarily disabled.

A fallback response must not be presented as current authoritative information when its data is stale.

The implementations distinguish normal, degraded, fallback and unavailable execution modes.

## 5. Fault Detection and Health Monitoring

Health monitoring determines whether components can perform their assigned responsibilities.

A component may be evaluated through:

- Availability probes.
- Application-level health endpoints.
- Dependency connectivity.
- Response latency.
- Error rates.
- Resource utilization.
- Request queue length.
- Capacity availability.

A successful process-level health check does not necessarily demonstrate that a component can serve real requests.

Application-level checks should verify important dependencies without creating excessive monitoring traffic.

### Component state model

The implementations use four component states.

| State | Meaning | Request handling |
|---|---|---|
| HEALTHY | Operating normally | Full functionality |
| DEGRADED | Operating with reduced capability | Restricted functionality |
| FAILED | Unable to provide service | Excluded from normal selection |
| RECOVERING | Restoration is in progress | Excluded until verified |

The state model makes failure and recovery transitions explicit.

A component should not be returned to normal traffic simply because its process has restarted. It should first pass appropriate health checks.

## 6. Retry Mechanisms

A retry repeats an operation after a potentially temporary failure.

Retries are useful for transient network errors, temporary overload and short dependency interruptions.

An exponential backoff strategy increases the delay between attempts.

The delay can be represented as:

\[
D_n = \min(D_{\max},D_0 \times 2^n)
\]

Where:

- \(D_n\) is the delay before attempt \(n\).
- \(D_0\) is the initial delay.
- \(D_{\max}\) is the maximum permitted delay.

Random jitter can prevent many clients from retrying simultaneously.

Retries introduce additional load. Uncontrolled retries can amplify an existing failure and create a retry storm.

A production retry policy should include:

- Maximum attempt count.
- Maximum elapsed execution time.
- Exponential backoff.
- Random jitter.
- Request cancellation.
- Error classification.
- Idempotency protection.

Operations that create financial transactions or modify persistent records require particular attention to idempotency.

## 7. Circuit Breakers

A circuit breaker prevents repeated calls to a dependency that is experiencing failures.

It protects both the calling service and the failing dependency.

The three principal states are:

| State | Behavior |
|---|---|
| CLOSED | Requests are permitted |
| OPEN | Requests are rejected or redirected |
| HALF_OPEN | A limited recovery test is permitted |

### State transitions

CLOSED → OPEN

Repeated failures reach the configured threshold.

OPEN → HALF_OPEN

The configured recovery interval expires.

HALF_OPEN → CLOSED

A recovery request succeeds.

HALF_OPEN → OPEN

A recovery request fails.

The Python, JavaScript, C++ and Java implementations model these transitions.

The JavaScript implementation uses an event-driven controller to report execution failures and circuit changes.

A production implementation should also limit concurrent half-open probes. Otherwise, several simultaneous recovery requests may overload a dependency that has only just become available.

## 8. Failover and Load Distribution

Failover transfers execution from an unavailable component to an available alternative.

The component-selection algorithm examines available components and selects an eligible candidate.

The implementations use priority-based or rotating component selection.

The general workflow is:

    Incoming Request
          |
          v
    Validate Request
          |
          v
    Check Circuit Breaker
          |
          v
    Select Available Component
          |
          v
    Execute Request
          |
          +------ Success ------> Return Response
          |
          v
    Record Failure
          |
          v
    Select Alternative Replica
          |
          +------ Success ------> Return Response
          |
          v
    Activate Fallback
          |
          v
    Return Degraded or Unavailable Response

Failover does not guarantee that the alternative component contains the latest data.

Replication consistency, transaction ordering and synchronization must be addressed separately.

## 9. Fallback Strategies

Fallback mechanisms provide alternative responses or reduced functionality when normal execution is impossible.

The implementations include a cached-response strategy.

Examples include:

- Returning a previously verified inventory snapshot.
- Disabling nonessential reporting.
- Serving static reference information.
- Using a read-only replica.
- Returning a controlled service-unavailable response.

Fallback data requires an expiration policy and a freshness assessment.

The JavaScript implementation stores fallback information in a `Map`.

The Java implementation defines a `RecoveryStrategy` interface and implements `CacheRecoveryStrategy`.

This separates the decision to recover from the specific recovery mechanism.

A production service should identify whether each operation is safe to execute using stale information.

## 10. Python Implementation

The Python program provides a repository-independent simulation of fault-tolerant service execution.

### Main classes

| Class | Responsibility |
|---|---|
| `Component` | Models component health, capacity and execution |
| `CircuitBreaker` | Controls dependency access |
| `RetryPolicy` | Determines retry attempts and delays |
| `FaultTolerantService` | Coordinates replicas and fallback behavior |
| `ServiceResponse` | Represents the execution result |

### Implementation mechanisms

The component model uses dataclasses and enumerations to maintain explicit operational state.

The service uses a list of components and selects an available replica.

The circuit breaker records failures and prevents further execution after its threshold is reached.

The fallback mechanism returns a controlled response when no component can process a request.

The reporting method exposes request counts, failovers, component states and execution failures.

The included unit tests validate:

- Normal processing.
- Replica failover.
- Degraded operation.
- Component recovery.
- Invalid request handling.
- Capacity restrictions.

The simulation uses deterministic state changes rather than actual distributed network calls.

Its retry delay is calculated but not slept, keeping the demonstration fast.

## 11. JavaScript Implementation

The JavaScript implementation uses asynchronous execution and event-driven monitoring.

### Main classes

| Class | Responsibility |
|---|---|
| `Component` | Represents an independently executing service |
| `CircuitBreaker` | Controls dependency execution |
| `RetryPolicy` | Defines retry delays |
| `FaultToleranceController` | Coordinates execution and recovery |

### Event-driven architecture

The controller extends Node.js `EventEmitter`.

It emits events for:

- `failover`
- `request:success`
- `request:failure`
- `degraded:response`
- `system:recovered`

This approach separates operational monitoring from request execution.

Other modules can subscribe to these events for logging, metrics collection or alert generation.

The implementation uses:

- `Map` for fallback storage.
- `Set` for validating unique component names.
- Promises for asynchronous execution.
- `structuredClone` to isolate cached response objects.
- `crypto.randomUUID()` for request identification.

The example uses asynchronous control flow without third-party packages.

A production implementation would use bounded request queues, network timeouts, cancellation signals and distributed tracing.

## 12. C++17 Implementation

The C++ program provides a domain-oriented merge-free governance engine for component reliability.

Its primary purpose is to evaluate component availability and determine an execution path.

### Main domain structures

| Structure or class | Responsibility |
|---|---|
| `Component` | Maintains capacity, health and failure state |
| `CircuitBreaker` | Evaluates dependency access |
| `ProtectionPolicy` | Defines availability requirements |
| `Metrics` | Stores operational counters |
| `Request` | Represents a service request |
| `GovernanceEngine` | Coordinates execution and fallback |

The implementation uses:

- `std::vector` for component collections.
- `std::map` for cached fallback data.
- `std::optional`-compatible result modeling through explicit result structures.
- `enum class` for strongly typed states.
- `std::chrono` for recovery intervals.
- Exceptions for execution failures.

Component selection is linear in the number of replicas.

For \(n\) components, selecting an available component requires \(O(n)\) time.

The implementation favors straightforward state transitions and explicit ownership.

A production version would need synchronization around shared state when multiple threads execute requests concurrently.

## 13. Java 17 Implementation

The Java program demonstrates enterprise-oriented service governance.

It uses explicit domain types and separates execution policy from recovery behavior.

### Enterprise components

| Type | Responsibility |
|---|---|
| `ServiceRequest` | Immutable request information |
| `ServiceResult` | Structured execution outcome |
| `ServiceComponent` | Component state and request execution |
| `RetryConfiguration` | Retry constraints |
| `CircuitBreaker` | Dependency protection |
| `GovernancePolicy` | Minimum health and redundancy rules |
| `RecoveryStrategy` | Recovery abstraction |
| `CacheRecoveryStrategy` | Cached-response implementation |
| `ServiceGovernance` | Central execution coordinator |

Java records represent immutable request and result data.

The `RecoveryStrategy` interface allows different fallback strategies without changing the central service coordinator.

The governance policy checks whether the minimum number of healthy components is available and whether redundancy requirements are satisfied.

The service also rejects duplicate request identifiers within its in-memory execution history.

The synchronized methods protect selected state transitions and request processing within the example.

A distributed deployment requires database-backed idempotency and cross-instance coordination rather than relying on in-memory synchronization.

## 14. PostgreSQL Data Model

The SQL implementation provides persistent operational records for service reliability.

### Entity relationships

    Services
       |
       +---- Components
       |        |
       |        +---- Component Health History
       |        |
       |        +---- Failure Events
       |        |
       |        +---- Recovery Events
       |        |
       |        +---- Circuit Breakers
       |
       +---- Fallback Responses
       |
       +---- Service Requests
       |        |
       |        +---- Request Attempts
       |
       +---- Operational Metrics

### Database objects

| Object | Purpose |
|---|---|
| `services` | Defines protected services |
| `components` | Stores replicas and operational state |
| `component_health_history` | Records state transitions |
| `failure_events` | Tracks detected failures |
| `recovery_events` | Records recovery operations |
| `circuit_breakers` | Maintains dependency protection state |
| `fallback_responses` | Stores alternative responses |
| `service_requests` | Records request execution |
| `request_attempts` | Stores individual execution attempts |
| `operational_metrics` | Stores aggregate reliability metrics |

### Integrity controls

Primary keys uniquely identify records.

Foreign keys preserve relationships between services, components, failures and requests.

Check constraints validate capacity, latency, severity and counter values.

Unique constraints prevent duplicate component names within a service and duplicate external request identifiers.

Partial indexes support frequent queries involving failed components and unresolved failures.

The component-state trigger automatically records operational state transitions.

### Stored functions and procedures

`evaluate_service_health` calculates component availability and redundancy status.

`select_available_component` selects an available component while using row locking to reduce concurrent selection conflicts.

`evaluate_circuit_breaker` checks whether an open circuit can transition to half-open.

`record_circuit_success` resets the circuit after successful execution.

`record_circuit_failure` records failures and opens the circuit when the configured threshold is reached.

`process_service_request` records request execution and determines whether normal processing, fallback or an unavailable response should be returned.

The script also includes operational reporting, failure history, validation and aggregation queries.

### Transaction considerations

Request processing should be performed inside a transaction.

Database transactions protect the consistency of request records, component counters and execution attempts.

The `FOR UPDATE SKIP LOCKED` selection mechanism supports concurrent workers by allowing them to skip rows already locked by another transaction.

The example uses a single database transaction for demonstration.

A production system should avoid keeping database locks open during slow network operations. Component selection, external execution and result recording should be designed around short transactions and explicit concurrency controls.

## 15. Reliability Measurements

Fault tolerance requires measurable operational objectives.

### Availability

Availability measures the proportion of time a service remains operational.

\[
A=\frac{T_{\text{available}}}
{T_{\text{total}}}
\]

For example, 99.9% availability corresponds to approximately 43.8 minutes of downtime in a 30.4-day month.

### Mean Time Between Failures

MTBF measures the average operating time between failures.

\[
MTBF=\frac{\text{Total Operating Time}}
{\text{Number of Failures}}
\]

### Mean Time To Repair

MTTR measures the average time required to restore service.

\[
MTTR=\frac{\text{Total Repair Time}}
{\text{Number of Repairs}}
\]

### Reliability

For a repairable system, MTBF and MTTR provide a simplified availability estimate:

\[
A=\frac{MTBF}{MTBF+MTTR}
\]

This estimate assumes a suitable repairable-system model and does not replace actual service-level measurements.

### Recovery objectives

Two additional measures are important for persistent systems.

- Recovery Time Objective (RTO): Maximum acceptable time to restore a service.
- Recovery Point Objective (RPO): Maximum acceptable amount of data loss measured in time.

RTO concerns service restoration. RPO concerns data recovery.

## 16. Failure Scenarios and Controls

| Failure scenario | Risk | Control |
|---|---|---|
| Primary API failure | Service interruption | Replica failover |
| Replica failure | Reduced redundancy | Health monitoring |
| Network interruption | Dependency errors | Bounded retries |
| Repeated dependency failures | Resource exhaustion | Circuit breaker |
| Traffic overload | Capacity exhaustion | Load shedding |
| Cache expiration | Invalid fallback data | Expiration validation |
| Database outage | Persistent operations unavailable | Database redundancy |
| Stale replica | Inconsistent reads | Replication consistency checks |
| Simultaneous replica failure | Complete service interruption | Graceful degradation |
| Recovery overload | Repeated recovery failures | Controlled half-open probes |
| Shared infrastructure failure | Multiple replicas fail together | Failure-domain separation |
| Duplicate requests | Repeated operations | Idempotency controls |

## 17. Security and Operational Considerations

Reliability mechanisms must not weaken security.

Important controls include:

- Authenticate health-check endpoints.
- Restrict administrative recovery operations.
- Validate all request identifiers and resource keys.
- Protect cached data according to its original access permissions.
- Encrypt sensitive information in transit and at rest.
- Avoid exposing internal component errors to external clients.
- Apply access controls to recovery and configuration records.
- Audit state transitions and administrative actions.
- Prevent unauthorized fallback-data modification.
- Protect monitoring endpoints against excessive requests.

Cached responses require particular care.

A response that was authorized for one user must not become accessible to another user through an incorrectly scoped cache key.

Fallback behavior should preserve authorization and data-isolation rules.

## 18. Performance and Scalability

The implementations demonstrate simple selection and recovery algorithms.

Their complexity depends primarily on the number of components and the cost of health and state operations.

| Operation | Example implementation complexity |
|---|---|
| Component selection | O(n) |
| Component recovery | O(n) |
| Component-name uniqueness validation | O(n) average |
| Fallback lookup in JavaScript | O(1) average |
| Fallback lookup in Python dictionary | O(1) average |
| Fallback lookup in C++ map | O(log n) |
| Database indexed component lookup | Depends on index and query plan |

Production systems may use health registries, distributed caches and load-balancing infrastructure to avoid scanning every component for each request.

Important scaling controls include:

- Bounded queues.
- Connection pooling.
- Request deadlines.
- Load shedding.
- Backpressure.
- Rate limiting.
- Replica capacity monitoring.
- Asynchronous health monitoring.
- Distributed tracing.
- Centralized metrics.

Redundancy should not create uncontrolled resource consumption.

The number of replicas must be evaluated against workload, recovery capacity and infrastructure costs.

## 19. Implementation Limitations

The five implementations demonstrate reliability concepts using local simulations and database operations.

They do not constitute a complete production distributed system.

| Area | Demonstration limitation |
|---|---|
| Networking | No real network communication |
| Replication | No distributed data synchronization |
| Monitoring | No continuous external health probes |
| Recovery | Simulated component state transitions |
| Circuit breakers | Local in-memory state |
| Concurrency | Limited coordination outside PostgreSQL |
| Persistence | Python, JavaScript, C++ and Java use in-memory state |
| Caching | Demonstration cache without distributed invalidation |
| Security | No production identity or authorization infrastructure |

The PostgreSQL implementation models persistent operational state, but it does not independently guarantee distributed service availability.

A complete deployment must also address database replication, backup recovery, network isolation, infrastructure redundancy, deployment orchestration and failure-domain separation.

## 20. Technical Relationship Between the Mechanisms

The mechanisms operate together but have distinct responsibilities.

| Mechanism | Primary responsibility |
|---|---|
| Health monitoring | Detect component conditions |
| Redundancy | Provide alternative execution capacity |
| Failover | Redirect work to another component |
| Retry | Repeat eligible operations |
| Circuit breaker | Prevent repeated calls to failing dependencies |
| Graceful degradation | Preserve essential functionality |
| Fallback | Provide an alternative response |
| Recovery | Restore normal component operation |
| Observability | Measure and explain system behavior |

The combined execution model is:

    Detect Failure
          |
          v
    Update Component Health
          |
          v
    Evaluate Circuit Breaker
          |
          v
    Attempt Alternative Replica
          |
          v
    Apply Retry Policy
          |
          v
    Return Normal or Degraded Result
          |
          v
    Record Metrics and Failure Events
          |
          v
    Verify Recovery
          |
          v
    Restore Normal Operation

The effectiveness of a fault-tolerant architecture depends on the correct combination of detection, isolation, redundancy, controlled degradation and recovery.
