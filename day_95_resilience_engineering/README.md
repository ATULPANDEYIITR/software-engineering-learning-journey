# Resilience Engineering: Timeouts, Retries, and Circuit Breakers

## 1. Engineering Domain

Resilience engineering is the design of software systems that continue to provide controlled services when individual components experience failures, delays, overload, or temporary unavailability.

Distributed applications depend on databases, payment gateways, authentication systems, message brokers, external APIs, and internal microservices. A failure in one dependency can affect multiple services through dependency chains.

Three mechanisms provide an important foundation for reliable service communication:

| Mechanism | Primary responsibility | Main problem addressed |
|---|---|---|
| Timeout | Limits the duration of an operation | Unbounded waiting |
| Retry | Repeats an eligible failed operation | Temporary failures |
| Circuit breaker | Prevents requests to an unhealthy dependency | Cascading failures |

These mechanisms have different responsibilities. They should be configured together but should not be treated as interchangeable.

The implementations demonstrate the mechanisms through service communication and payment-processing scenarios.

## 2. System Architecture

The domain model follows this execution relationship:

Service Request
    |
    v
Request Validation
    |
    v
Idempotency Check
    |
    v
Circuit Breaker
    |
    +---- OPEN ------> Reject Request
    |
    +---- CLOSED ----> Execute Operation
    |
    +---- HALF_OPEN -> Limited Recovery Probe
    |
    v
Timeout Enforcement
    |
    v
Failure Classification
    |
    +---- Success --------> Close Circuit
    |
    +---- Transient -------> Retry Policy
    |
    +---- Timeout ---------> Retry Policy
    |
    +---- Permanent -------> Return Failure
    |
    v
Result and Reliability Metrics

The request represents a logical business operation. An attempt represents one individual execution of that operation.

A request may therefore contain several attempts without representing several independent business operations.

## 3. Timeouts

### 3.1 Definition

A timeout is a maximum permitted duration for an operation.

If a service does not return a result within the configured time limit, the caller stops waiting and classifies the operation as timed out.

For example:

| Parameter | Value |
|---|---:|
| Payment request timeout | 1,500 ms |
| Inventory request timeout | 1,000 ms |
| Notification request timeout | 2,000 ms |

Timeouts prevent application threads, connections, and other resources from remaining occupied indefinitely.

### 3.2 Timeout Categories

Different timeout configurations protect different parts of a distributed request.

| Timeout | Purpose |
|---|---|
| Connection timeout | Limits connection establishment time |
| Request timeout | Limits the complete operation |
| Read timeout | Limits waiting for response data |
| Write timeout | Limits waiting for request transmission |
| Database query timeout | Limits query execution time |
| Overall deadline | Limits the complete business operation |

A production application should distinguish between individual operation timeouts and an overall request deadline.

For example, a request with a total deadline of five seconds should not perform three independent attempts that each consume five seconds.

### 3.3 Timeout Enforcement

The JavaScript implementation uses `AbortController`, `Promise.race`, and asynchronous execution.

The Java implementation uses `FutureTask` and bounded waiting through `Future.get`.

The Python implementation measures synchronous operation duration and reports timeout violations. Its synchronous execution model does not interrupt a blocked operation. An asynchronous transport or cancellable worker is required for enforceable timeouts.

The C++ implementation uses simulated operation durations to evaluate timeout decisions.

The PostgreSQL implementation stores configured timeout values and records attempt durations. Actual network-level timeout enforcement remains the responsibility of the application transport.

### 3.4 Timeout Limitations

A timeout does not necessarily mean that the remote operation failed.

For example, a payment service might complete a payment while its response is delayed or lost.

The caller may observe a timeout even though the transaction succeeded.

This creates an important distinction between:

- Failure to receive a response.
- Failure of the remote operation.
- Uncertainty about whether the remote operation completed.

Idempotency controls are necessary when retrying operations with possible external side effects.

## 4. Retry Engineering

### 4.1 Definition

A retry is another execution attempt after an eligible failure.

Retries are useful when failures are temporary, such as:

- Temporary network interruptions.
- Service overload.
- Transient gateway errors.
- Temporary connection failures.
- Timeouts caused by short-lived congestion.

Retries should not automatically be applied to every failure.

### 4.2 Failure Classification

The implementations distinguish between three primary categories.

| Failure category | Example | Retry behavior |
|---|---|---|
| Transient | Temporary service unavailability | Usually retry |
| Timeout | Response exceeds deadline | Retry when operation semantics permit |
| Permanent | Invalid payment amount | Do not retry |

A production HTTP client should also distinguish retryable HTTP response codes, connection failures, authentication errors, rate limits, and application-level errors.

For example, a rate-limit response may include a server-provided retry delay. The client should respect that instruction when appropriate.

### 4.3 Exponential Backoff

Exponential backoff increases the waiting period between successive attempts.

The general formula is:

\[
D_n = \min(D_{\max},D_0 \times M^{n-1})
\]

Where:

- \(D_n\) = delay before attempt \(n+1\).
- \(D_0\) = initial delay.
- \(D_{\max}\) = maximum permitted delay.
- \(M\) = exponential multiplier.
- \(n\) = current attempt number.

Example configuration:

| Attempt | Delay |
|---|---:|
| First failure | 100 ms |
| Second failure | 200 ms |
| Third failure | 400 ms |
| Fourth failure | 800 ms |

The delay is bounded to prevent excessive waiting.

### 4.4 Jitter

Jitter introduces controlled randomness into retry delays.

Without jitter, many clients may retry simultaneously after a common outage. This creates synchronized traffic bursts.

A simple jitter calculation is:

\[
D'_n = D_n \times U(1-J,1+J)
\]

Where:

- \(D'_n\) is the adjusted delay.
- \(U\) is a uniformly distributed random value.
- \(J\) is the jitter ratio.

Jitter distributes retries over time and reduces synchronized retry traffic.

### 4.5 Retry Budgets

A retry policy should specify:

- Maximum attempts.
- Initial delay.
- Maximum delay.
- Backoff multiplier.
- Jitter ratio.
- Timeout per attempt.
- Overall request deadline.
- Retryable failure categories.

Retries consume additional network and processing resources.

If several dependent services independently retry the same operation, the total number of downstream calls can increase rapidly.

A retry budget limits this additional traffic.

### 4.6 Idempotency

An idempotent operation produces the same intended business effect when repeated with the same request identity.

Consider a payment request:

| Execution | Request key | Expected result |
|---|---|---|
| First attempt | ORDER-10001 | Payment completed |
| Second attempt | ORDER-10001 | Existing result returned |
| Third attempt | ORDER-10001 | Existing result returned |

An idempotency key associates repeated attempts with one logical operation.

The payment examples implement key-based result storage.

In production, idempotency records should also contain a request hash. Reusing the same key with a different payload must be rejected.

The idempotency record and business transaction should be committed atomically. A simple in-memory map is not sufficient for multi-instance production deployments.

## 5. Circuit Breakers

### 5.1 Definition

A circuit breaker monitors failures in a dependency and controls whether new requests should be permitted.

Its purpose is to prevent repeated calls to an unhealthy service.

A circuit breaker has three primary states.

<diagram>
CLOSED
  |
  | Failure threshold reached
  v
OPEN
  |
  | Recovery interval elapsed
  v
HALF_OPEN
  |
  | Successful probe
  v
CLOSED

HALF_OPEN
  |
  | Failed probe
  v
OPEN
</diagram>

### 5.2 CLOSED State

The dependency is considered available.

Requests are allowed to execute.

Failures are counted according to the configured policy.

When the failure threshold is reached, the circuit opens.

### 5.3 OPEN State

The dependency is considered unhealthy.

Ordinary requests are rejected immediately without contacting the dependency.

This behavior is called fail-fast execution.

The circuit remains open for a configured recovery period.

Fail-fast behavior protects:

- Application worker threads.
- Network connections.
- Downstream services.
- Connection pools.
- System resources.

### 5.4 HALF_OPEN State

After the recovery period, the breaker allows a limited number of recovery probes.

A successful probe closes the circuit.

A failed probe reopens it.

Limiting concurrent probes prevents a recovering service from receiving a sudden burst of traffic.

### 5.5 Circuit Breaker Configuration

| Parameter | Meaning |
|---|---|
| Failure threshold | Number of qualifying failures needed to open the circuit |
| Recovery timeout | Waiting period before recovery testing |
| Half-open maximum calls | Maximum concurrent recovery probes |
| Failure counter | Current qualifying failure count |
| Open timestamp | Time when the circuit entered OPEN |

The implementations provide explicit state transitions and recovery behavior.

## 6. Relationship Between Timeouts, Retries, and Circuit Breakers

These mechanisms form a coordinated reliability strategy.

| Condition | Timeout | Retry | Circuit breaker |
|---|---|---|---|
| Slow dependency | Stops waiting | May repeat operation | Counts qualifying failures |
| Temporary network failure | May detect failure | Repeats eligible request | Tracks failure pattern |
| Persistent outage | Limits individual attempts | Eventually stops | Opens circuit |
| Dependency recovery | Limits probe duration | May retry probe | Controls HALF_OPEN probes |
| Invalid business request | Not necessarily involved | Prohibited | Should not count as transient failure |

A useful execution sequence is:

1. Validate the request.
2. Check the idempotency record.
3. Obtain permission from the circuit breaker.
4. Execute the operation with a bounded timeout.
5. Classify the result.
6. Record the success or failure.
7. Retry eligible failures within configured limits.
8. Return the final result.

A circuit breaker should normally evaluate failures associated with dependency health rather than treating every business validation error as a service outage.

## 7. Python Implementation

### 7.1 Design

The Python implementation models service communication through classes and dataclasses.

| Component | Responsibility |
|---|---|
| `RetryPolicy` | Validates retry parameters |
| `CircuitBreaker` | Manages circuit state |
| `ResilientClient` | Executes requests and retry decisions |
| `PaymentService` | Simulates a downstream payment dependency |
| `ExecutionResult` | Represents the final execution outcome |
| `ResilienceTests` | Tests reliability behavior |

### 7.2 Important Mechanisms

The circuit breaker uses `threading.Lock` to protect shared state during concurrent access.

The retry calculation applies bounded exponential backoff and jitter.

Exceptions distinguish transient failures, permanent failures, and timeouts.

The payment service uses a set of idempotency keys to prevent duplicate processing.

The test suite validates:

- Successful execution after retries.
- Permanent failure handling.
- Circuit opening.
- HALF_OPEN recovery.
- Invalid retry configuration.

The implementation is a synchronous simulation. Its timeout mechanism detects an overlong completed operation but does not interrupt a blocked call.

## 8. JavaScript Implementation

### 8.1 Design

The JavaScript implementation uses an asynchronous, event-driven architecture.

| Component | Responsibility |
|---|---|
| `RetryPolicy` | Immutable retry configuration |
| `CircuitBreaker` | Circuit state and transitions |
| `ResilientClient` | Asynchronous request execution |
| `PaymentService` | Simulated payment dependency |
| `EventEmitter` | Operational state notifications |
| `AbortController` | Cancellation signaling |

### 8.2 Event-Driven Monitoring

The implementation emits events for:

- Attempt started.
- Attempt failed.
- Retry scheduled.
- Circuit state changed.

These events can be connected to monitoring, logging, and metrics systems.

The use of Promises allows request execution and retry delays without blocking the main JavaScript event loop.

The timeout mechanism sends an abort signal. The underlying transport must honor the signal for actual cancellation.

An operation that ignores cancellation may continue running after the caller has received a timeout.

## 9. C++17 Implementation

### 9.1 Design

The C++ program provides a strongly typed reliability engine.

| Component | Responsibility |
|---|---|
| `RetryPolicy` | Configuration and validation |
| `CircuitBreaker` | State transition management |
| `ResilienceEngine` | Request execution decisions |
| `IdempotencyRegistry` | Duplicate operation prevention |
| `OperationResult` | Simulated dependency outcome |
| `RequestResult` | Final execution result |

### 9.2 Engineering Decisions

The implementation uses:

- Enumerations for failure and circuit states.
- Structures for request and operation results.
- `std::map` for deterministic idempotency lookup.
- `std::optional` for missing idempotency results.
- STL algorithms for bounded delay calculation.
- `std::chrono` for elapsed-time measurement.
- `std::mt19937` for randomized jitter.

The dependency responses are supplied as simulated execution results.

The program evaluates timeout conditions and retry eligibility without depending on an external networking library.

Its circuit breaker is intended for a single-threaded simulation. A production concurrent implementation would require synchronization primitives such as `std::mutex` and atomic state management.

## 10. Java 17 Implementation

### 10.1 Enterprise Architecture

The Java implementation uses explicit domain types and service classes.

| Component | Responsibility |
|---|---|
| `RetryPolicy` | Immutable retry configuration |
| `CircuitBreaker` | Synchronized state management |
| `ResilienceExecutor` | Timeout and retry execution |
| `IdempotencyStore` | Duplicate request prevention |
| `PaymentService` | Business operation |
| `ExecutionResult` | Structured execution outcome |
| `CircuitSnapshot` | Circuit monitoring information |

### 10.2 Concurrency and Failure Management

The circuit breaker synchronizes its state transitions.

The executor uses `FutureTask` to bound the time spent waiting for an operation.

Timed-out tasks are cancelled and interrupted. Cancellation is cooperative: an operation that ignores interruption or blocks in an uncancellable external call may continue running.

The idempotency store synchronizes duplicate submissions and stores completed results.

The implementation separates business exceptions into transient, timeout, and permanent categories.

This allows retry decisions to be made according to the type of failure rather than applying retries indiscriminately.

## 11. PostgreSQL Implementation

### 11.1 Relational Model

The PostgreSQL script provides a durable record of resilience configuration and execution history.

| Table | Purpose |
|---|---|
| `services` | Downstream service definitions |
| `resilience_policies` | Timeout, retry, and circuit configurations |
| `circuit_breakers` | Current breaker state |
| `idempotency_records` | Logical request identity |
| `service_requests` | Individual business requests |
| `request_attempts` | Individual execution attempts |
| `circuit_events` | Historical circuit transitions |

The relationships are:

Services
    |
    +---- Resilience Policies
    |          |
    |          +---- Circuit Breakers
    |
    +---- Idempotency Records
    |
    +---- Service Requests
               |
               +---- Request Attempts

Circuit Breakers
    |
    +---- Circuit Events

### 11.2 Database Integrity

The schema uses primary keys, foreign keys, unique constraints, and check constraints.

Examples include:

- Positive timeout values.
- Bounded retry attempts.
- Valid jitter ratios.
- Valid circuit thresholds.
- Unique idempotency keys per service.
- Unique attempt numbers per request.
- Valid request and attempt durations.

### 11.3 Functions and Triggers

The SQL implementation includes:

| Database mechanism | Responsibility |
|---|---|
| `record_circuit_transition` | Records circuit state changes |
| `validate_attempt_completion` | Validates attempt completion |
| `update_request_attempt_count` | Maintains attempt counts |
| `record_breaker_failure` | Updates breaker failure state |
| `record_breaker_success` | Resets breaker state |
| `evaluate_request` | Determines request eligibility |
| `evaluate_circuit_recovery` | Checks recovery eligibility |

### 11.4 Transactions and Concurrent Processing

The workflow-processing query uses:

- Explicit transactions.
- Row-level locking.
- `FOR UPDATE`.
- `SKIP LOCKED`.

These features support multiple workers claiming separate pending requests without claiming the same request through the same processing path.

Circuit breaker updates use row-level locks to avoid conflicting state modifications.

The database records operational history, but it does not itself enforce external network timeouts.

A production application must coordinate database transactions with actual downstream operations and handle process crashes, duplicate submissions, and partially completed business operations.

## 12. Reliability Metrics

Reliable systems require operational measurements rather than relying only on the presence of resilience mechanisms.

Important metrics include:

| Metric | Calculation or interpretation |
|---|---|
| Success rate | Successful requests divided by total requests |
| Failure rate | Failed requests divided by total requests |
| Timeout rate | Timed-out requests divided by total requests |
| Retry rate | Requests requiring additional attempts |
| Average latency | Average request duration |
| P95 latency | Latency below which 95% of requests complete |
| P99 latency | Latency below which 99% of requests complete |
| Circuit open duration | Time spent in OPEN state |
| Recovery success rate | Successful recovery probes divided by total probes |

For example:

\[
SuccessRate =
\frac{SuccessfulRequests}{TotalRequests}
\times 100
\]

A high success rate alone does not demonstrate good resilience. Excessive retries may increase latency, infrastructure costs, and dependency load.

Operational monitoring should therefore examine latency distributions, retry volume, and circuit transitions together.

## 13. Failure Scenarios and Edge Cases

| Scenario | Potential consequence | Appropriate control |
|---|---|---|
| Dependency unavailable | Repeated failed calls | Circuit breaker |
| Dependency responds slowly | Resource exhaustion | Timeout |
| Temporary network interruption | Unnecessary request failure | Bounded retry |
| Permanent validation error | Wasted repeated execution | Failure classification |
| Duplicate payment submission | Duplicate transaction | Idempotency |
| Synchronized retry traffic | Traffic spikes | Jitter |
| Recovery service overload | Immediate repeated failure | Limited HALF_OPEN probes |
| Worker interruption | Incomplete operation | Cancellation and recovery |
| Incorrect timeout configuration | Premature failures | Policy validation |
| Excessive retry count | Cascading load | Retry budget |
| Repeated state transitions | Operational instability | Circuit event history |
| Unbounded background execution | Resource leakage | Transport cancellation |

## 14. Security and Production Considerations

### Request Security

- Validate request identifiers and idempotency keys.
- Avoid exposing internal exception details to external clients.
- Apply authentication and authorization before executing operations.
- Validate payload sizes and data types.
- Protect sensitive request and response data.

### Resource Protection

- Limit concurrent operations.
- Use bounded worker pools.
- Configure connection and read timeouts.
- Apply backpressure when downstream services are overloaded.
- Limit retry attempts and total execution deadlines.
- Avoid unbounded retry queues.

### Distributed Execution

A circuit breaker maintained independently by several application instances may produce different decisions across instances.

This is not necessarily incorrect. Local circuit breakers provide fast, isolated protection, while centralized coordination provides more consistent state at the cost of additional dependencies and latency.

The choice depends on the service architecture.

### Observability

Production implementations should record:

- Correlation identifiers.
- Request and attempt numbers.
- Dependency names.
- Timeout values.
- Failure categories.
- Retry delays.
- Circuit transitions.
- Final execution status.

Sensitive payloads, credentials, authentication tokens, and payment information should not be written into ordinary application logs.

### Operational Limitations

The five implementations are educational reliability models, not interchangeable production networking libraries.

Their execution environments have different timeout and concurrency guarantees.

The database provides persistent configuration and reporting. The application runtime remains responsible for enforcing deadlines, cancellation, transport behavior, and business transaction consistency.

## 15. Implementation Comparison

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Retry policy | Yes | Yes | Yes | Yes | Configuration |
| Exponential backoff | Yes | Yes | Yes | Yes | Configuration |
| Jitter | Yes | Yes | Yes | Yes | Configuration |
| Timeout evaluation | Measured | Async timeout | Simulated | Future timeout | Recorded |
| Circuit states | Yes | Yes | Yes | Yes | Yes |
| HALF_OPEN probes | Yes | Yes | Yes | Yes | Yes |
| Idempotency | Set | Map | Map | Concurrent store | Relational table |
| Event monitoring | Snapshot | EventEmitter | Console | Metrics | Event history |
| Failure classification | Exceptions | Exceptions | Enum | Typed exceptions | Enum |
| Persistent history | No | No | No | No | Yes |

## 16. Computational Considerations

The core circuit breaker state transition requires constant time:

\[
O(1)
\]

Retry delay calculation requires constant time per attempt:

\[
O(1)
\]

For a maximum of \(A\) attempts, the request-level decision process requires:

\[
O(A)
\]

Idempotency lookup depends on the selected data structure.

- Hash-based lookup generally provides average \(O(1)\) lookup.
- Ordered map lookup provides \(O(\log n)\) lookup.
- Database lookup performance depends on indexes, transaction contention, and query execution plans.

Circuit state operations should remain inexpensive because they are evaluated frequently.

Metrics aggregation and historical reporting should generally be performed separately from latency-sensitive request execution.

## 17. Technical Learning Outcomes

The implementations demonstrate the following engineering distinctions:

- A timeout limits waiting time; it does not prove that a remote business operation failed.
- A retry repeats an eligible operation; it does not automatically guarantee successful execution.
- Exponential backoff controls repeated request timing.
- Jitter reduces synchronized retry behavior.
- Idempotency protects business operations against duplicate execution.
- A circuit breaker prevents repeated communication with an unhealthy dependency.
- HALF_OPEN probes test whether a dependency has recovered.
- Failure classification determines which errors should influence reliability decisions.
- Observability makes resilience behavior measurable.
- Database transactions and application-level cancellation solve different problems.

Together, these mechanisms provide a structured approach to preventing temporary dependency failures from becoming larger application-wide failures.
