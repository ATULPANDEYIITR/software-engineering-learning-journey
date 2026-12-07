# Load Balancing: Algorithms, Health Checks, and Failover

## 1. System Architecture

Load balancing distributes incoming requests across multiple backend servers. Its primary objectives are efficient resource utilization, service availability, scalability, and controlled failure recovery.

The implementation models a backend pool containing independently managed servers. A request is assigned to an eligible server according to a configured balancing algorithm.

The system also monitors backend health, tracks active connections, detects failures, and redirects eligible requests to alternative servers.

### Architecture

    Client
       |
       v
    Load Balancer
       |
       +---- Request Validation
       |
       +---- Backend Selection Algorithm
       |
       +---- Health Monitoring
       |
       +---- Failover Controller
       |
       v
    Backend Pool
       |
       +---- Backend 1
       |
       +---- Backend 2
       |
       +---- Backend 3
       |
       v
    Response

The five implementations use different engineering approaches:

| Implementation | Primary engineering perspective |
|---|---|
| Python | Repository-independent simulation and algorithm comparison |
| JavaScript | Asynchronous processing and event-driven health monitoring |
| C++17 | Efficient backend selection and state management |
| Java 17 | Enterprise domain modeling and concurrent request processing |
| PostgreSQL | Persistent operational records and transactional connection accounting |

## 2. Fundamental Concepts

### 2.1 Load Balancer

A load balancer acts as an intermediary between clients and backend servers.

It receives a request, selects a suitable backend, forwards the request, and returns the backend response.

A load balancer can operate at different network layers.

| Type | Operation |
|---|---|
| Layer 4 | Distributes TCP or UDP connections using network-level information |
| Layer 7 | Distributes application requests using HTTP information such as paths, headers, and cookies |

Layer 4 balancing generally requires less application-level processing. Layer 7 balancing provides more detailed routing decisions.

### 2.2 Backend Server

A backend server is an application instance capable of processing client requests.

Each backend has:

- A unique identifier.
- An IP address or hostname.
- A listening port.
- A configured weight.
- A maximum connection capacity.
- A health status.
- An active connection count.
- Request and failure statistics.

A backend is eligible for new traffic only when it is enabled, healthy, and below its configured capacity.

### 2.3 Backend Pool

A backend pool is a group of servers providing the same application service.

For example:

| Backend | Weight | Maximum connections |
|---|---:|---:|
| Backend 1 | 5 | 100 |
| Backend 2 | 3 | 100 |
| Backend 3 | 2 | 100 |

The total configured weight is 10.

When weighted distribution operates correctly over a sufficiently large number of requests, the expected traffic proportions are approximately 50%, 30%, and 20%.

Actual distribution can differ because of server failures, connection limits, and traffic patterns.

## 3. Load-Balancing Algorithms

### 3.1 Round Robin

Round Robin distributes requests sequentially across eligible servers.

For three backends:

    Request 1 -> Backend 1
    Request 2 -> Backend 2
    Request 3 -> Backend 3
    Request 4 -> Backend 1
    Request 5 -> Backend 2
    Request 6 -> Backend 3

The selection process uses a rotating index.

**Time complexity:** O(1) per selection when the eligible-server list is maintained.

Advantages:

- Simple implementation.
- Predictable distribution.
- Low selection overhead.
- Suitable for similar backend capacities.

Limitations:

- Does not account for different server capacities.
- Does not consider current processing loads.
- Can distribute requests poorly when response times vary significantly.

### 3.2 Weighted Round Robin

Weighted Round Robin assigns different traffic proportions to backends.

A backend with weight 5 receives approximately five times the traffic of a backend with weight 1 under stable conditions.

The Python, JavaScript, C++17, and Java implementations use a smooth weighted selection mechanism.

For each selection:

1. Add each eligible backend's weight to its current scheduling value.
2. Select the backend with the highest current value.
3. Subtract the total eligible weight from the selected backend's value.
4. Repeat for the next request.

This produces a more evenly interleaved sequence than sending all requests to one backend in large consecutive groups.

**Time complexity:** O(N) per selection for N eligible backends.

Advantages:

- Accounts for different backend capacities.
- Requires no historical response-time calculation.
- Supports heterogeneous infrastructure.

Limitations:

- Configured weights must reflect actual capacity.
- Weight changes affect future traffic distribution.
- It does not automatically detect temporary resource saturation.

### 3.3 Least Connections

Least Connections selects the backend with the smallest number of active connections.

The selection rule is:

    Selected backend = argmin(active connections)

The implementations also consider configured weight when comparing connection utilization.

This is useful when requests have different processing durations.

For example:

| Backend | Active connections | Weight |
|---|---:|---:|
| Backend 1 | 30 | 5 |
| Backend 2 | 12 | 2 |
| Backend 3 | 20 | 4 |

The effective comparison uses:

    Active connections / Weight

This prevents a high-capacity server from being treated identically to a low-capacity server.

**Time complexity:** O(N) for a direct scan.

Advantages:

- Responds to current connection utilization.
- Useful for applications with variable request durations.
- Helps prevent persistent concentration on busy servers.

Limitations:

- Connection counts are not equivalent to CPU utilization.
- A long-running request can occupy a connection without using substantial processing resources.
- Concurrent implementations require atomic or synchronized connection accounting.

### 3.4 Consistent Hashing

Consistent hashing maps client identifiers or request keys to positions on a logical hash ring.

A client is routed to the first backend encountered clockwise from its hash position.

Virtual nodes improve distribution by assigning multiple positions to each backend.

Advantages:

- Supports session affinity.
- Reduces unnecessary reassignment when pool membership changes.
- Useful for distributed caches and partitioned application data.

Limitations:

- Requires careful handling of backend membership changes.
- Uneven key distribution can cause hotspots.
- Hash-based routing does not automatically account for backend load.

The Python implementation provides a consistent-hashing ring using SHA-256 and virtual nodes.

The JavaScript implementation uses SHA-256 and binary search to locate the selected backend.

## 4. Health Checks

Health checks determine whether a backend can safely receive traffic.

A server may remain reachable at the network level while its application is unable to process requests correctly.

For this reason, production systems should distinguish basic connectivity checks from application-level readiness checks.

### 4.1 Active Health Checks

Active health checks are initiated periodically by the monitoring system.

Typical checks include:

- TCP connection establishment.
- HTTP health endpoints.
- Application readiness.
- Database connectivity.
- Dependency availability.
- Response-time limits.

A health-check result contains information about the probe outcome and its response time.

### 4.2 Passive Health Checks

Passive health checks observe actual request failures.

Examples include:

- Connection refusal.
- Connection timeout.
- Invalid upstream responses.
- Application errors.
- Repeated request failures.

Passive checks provide information from real traffic, but they cannot replace active monitoring.

### 4.3 Failure Thresholds

A single failed probe should not necessarily remove a server from service.

Temporary network interruptions can cause isolated failures.

The implementations use consecutive-failure thresholds.

Example:

| Consecutive failures | Result |
|---:|---|
| 0 | Healthy |
| 1 | Remains healthy |
| 2 | Unhealthy |

The failure threshold is configurable.

### 4.4 Recovery Thresholds

A backend should not immediately receive full traffic after one successful probe.

The recovery process requires consecutive successful checks.

The state model is:

    HEALTHY
       |
       | Repeated failures
       v
    UNHEALTHY
       |
       | Successful probe
       v
    RECOVERING
       |
       | Required consecutive successes
       v
    HEALTHY

A disabled backend is excluded from health-driven recovery until an administrator explicitly re-enables it.

### 4.5 Health-Check Intervals

The threshold mechanism is only one part of health monitoring.

A production health-monitoring policy must also define:

- Probe interval.
- Connection timeout.
- Response timeout.
- Recovery interval.
- Expected response status.
- Readiness endpoint.
- Monitoring failure behavior.

Short intervals improve failure detection speed but increase monitoring traffic.

Long intervals reduce monitoring overhead but can delay failure detection.

## 5. Failover

Failover redirects eligible traffic away from a failed backend.

It is a recovery mechanism rather than a load-distribution algorithm.

### 5.1 Failover Workflow

    Incoming Request
           |
           v
    Select Backend
           |
           v
    Attempt Connection
           |
       +---+---+
       |       |
    Success  Failure
       |       |
       v       v
    Response  Record Failure
                   |
                   v
             Check Retry Policy
                   |
              +----+----+
              |         |
            Safe      Unsafe
              |         |
              v         v
         Select New   Return Error
          Backend
              |
              v
         Retry Request
              |
          +---+---+
          |       |
        Success  Failure
          |       |
          v       v
       Response  Continue Until
                 Retry Limit

### 5.2 Retry Safety

Retrying a failed request is not always safe.

Consider a payment request:

1. A client submits a payment.
2. The backend processes the payment.
3. The response connection fails.
4. The load balancer cannot determine whether the payment was completed.

Sending the same request to another backend may process the payment twice.

The implementations therefore restrict automatic retries to:

- GET
- HEAD
- OPTIONS

These methods are treated as retry-safe in the examples.

This is a conservative application policy, not a universal guarantee of HTTP semantics.

A production payment or transaction system should use idempotency keys, durable transaction records, and application-level duplicate detection before retrying state-changing operations.

### 5.3 Failover Limits

Unlimited retries can increase system congestion.

The implementations configure a maximum number of alternative backend attempts.

A request terminates when:

- A backend successfully processes it.
- All eligible alternatives have been attempted.
- The configured attempt limit is reached.
- No healthy backend remains.
- The request is not safe to retry.

### 5.4 Connection Release

Every acquired connection must eventually be released.

The implementations use:

- Python `finally` blocks.
- JavaScript `finally` blocks.
- C++ explicit connection accounting.
- Java `try-finally` resource accounting.
- PostgreSQL connection leases.

Failing to release a connection can cause incorrect utilization calculations and eventually make healthy servers appear saturated.

## 6. Backend State and Failure Management

The system distinguishes four backend states.

| State | Meaning | Receives new requests |
|---|---|---|
| Healthy | Backend passed the required health checks | Yes |
| Unhealthy | Backend exceeded the failure threshold | No |
| Recovering | Backend has started passing recovery checks | No |
| Disabled | Backend administratively disabled | No |

This separation prevents administrative maintenance from being confused with application failure.

An operational system should also maintain a history of state transitions for troubleshooting and auditing.

## 7. Python Implementation

The Python program uses object-oriented domain modeling and standard-library data structures.

### Main components

| Component | Responsibility |
|---|---|
| `Server` | Stores backend configuration and runtime state |
| `Request` | Represents an incoming request |
| `HealthChecker` | Evaluates backend health |
| `ConsistentHashRing` | Performs hash-based selection |
| `LoadBalancer` | Selects backends and executes failover |
| `Metrics` | Stores operational counters |

### Important implementation decisions

- `dataclasses` provide structured backend and request records.
- `Enum` provides controlled state values.
- Dictionaries provide efficient backend lookup.
- Sets prevent repeated attempts against the same backend.
- SHA-256 provides deterministic hashing.
- `bisect` supports efficient hash-ring lookup.
- `time.perf_counter()` measures request latency.
- JSON file handling provides an operational report.

The implementation uses a synchronous request simulator. Its connection counter represents active processing during a simulated request.

It is suitable for algorithm testing and workflow simulation, not as a production HTTP proxy.

## 8. JavaScript Implementation

The JavaScript implementation focuses on asynchronous request processing and event-driven monitoring.

### Main components

| Component | Responsibility |
|---|---|
| `Backend` | Represents an asynchronous backend |
| `HealthMonitor` | Evaluates health and emits state changes |
| `HashRing` | Performs consistent hashing |
| `Metrics` | Aggregates request measurements |
| `LoadBalancer` | Coordinates selection and failover |

### Event-driven operation

The implementation uses Node.js `EventEmitter`.

Important events include:

- `statusChanged`
- `health`
- `backendFailure`
- `requestCompleted`

This allows monitoring components to react to backend failures without tightly coupling monitoring logic to request processing.

### Asynchronous execution

Backend processing uses Promises and `async`/`await`.

The implementation uses `Promise.all()` for concurrent health checks.

`process.hrtime.bigint()` provides high-resolution elapsed-time measurements.

The report is written using Node.js filesystem APIs.

The implementation demonstrates asynchronous backend simulation rather than actual network forwarding. A production implementation would require bounded timeouts, connection pooling, request cancellation, and explicit network error classification.

## 9. C++17 Implementation

The C++ program emphasizes efficient domain modeling and controlled state transitions.

### Main components

| Component | Responsibility |
|---|---|
| `Backend` | Backend configuration and runtime state |
| `Request` | Request representation |
| `Response` | Processing result |
| `HealthChecker` | Failure and recovery evaluation |
| `LoadBalancer` | Backend selection and failover |
| `Metrics` | Operational statistics |

### Data structures

- `std::map` stores backend records.
- `std::unordered_map` stores weighted scheduling state.
- `std::unordered_set` tracks attempted servers.
- `std::vector` stores eligible backends.
- STL algorithms implement backend selection.

### Engineering decisions

The program uses RAII-compatible standard containers and exceptions for failure handling.

Connection acquisition and release are explicitly paired.

The selection methods operate directly on eligible backend collections, avoiding unnecessary copies of backend objects.

The implementation is a single-process simulation. A production multi-threaded load balancer would require synchronization around shared backend state, atomic counters, or appropriately partitioned scheduling state.

## 10. Java 17 Enterprise Implementation

The Java implementation separates enterprise domain types, selection strategies, health monitoring, operational metrics, and request execution.

### Architecture

    Request
       |
       v
    LoadBalancingService
       |
       +---- Repository
       |
       +---- SelectionStrategy
       |
       +---- HealthMonitor
       |
       +---- OperationalMetrics
       |
       v
    Backend

### Important classes

| Class | Responsibility |
|---|---|
| `Backend` | Backend state and connection accounting |
| `Repository` | Backend registration and retrieval |
| `SelectionStrategy` | Backend selection contract |
| `RoundRobinStrategy` | Sequential distribution |
| `WeightedRoundRobinStrategy` | Capacity-based distribution |
| `LeastConnectionsStrategy` | Connection-aware distribution |
| `HealthMonitor` | Health-state transitions |
| `OperationalMetrics` | Concurrent metric aggregation |
| `LoadBalancingService` | Request execution and failover |

### Enterprise design decisions

Java records represent immutable request and response data.

The strategy interface separates algorithms from the request-processing service.

`ConcurrentHashMap` supports concurrent backend registration and retrieval.

`LongAdder` supports concurrent operational metric updates.

Synchronized backend methods protect connection counters and health-state transitions.

`CompletableFuture` provides asynchronous request execution.

`ExecutorService` controls the worker pool.

The service uses explicit shutdown handling to prevent uncontrolled thread retention.

The example does not provide distributed coordination between multiple load-balancer instances. Production deployment requires a consistent shared view of backend state or carefully defined independent monitoring policies.

## 11. PostgreSQL Data Model

The PostgreSQL implementation provides persistent records for backend management and operational monitoring.

### Entity relationships

    Pools
      |
      +---- Backends
      |       |
      |       +---- Health Checks
      |       |
      |       +---- State History
      |       |
      |       +---- Connection Leases
      |
      +---- Requests
              |
              +---- Connection Leases
              |
              +---- Failover Events

### Database tables

| Table | Purpose |
|---|---|
| `pools` | Defines balancing pools and their policies |
| `backends` | Stores backend configuration and operational state |
| `health_checks` | Stores individual probe results |
| `backend_state_history` | Records state transitions |
| `requests` | Tracks incoming requests |
| `failover_events` | Records backend replacement attempts |
| `pool_cursors` | Maintains round-robin selection position |
| `connection_leases` | Tracks acquired and released backend connections |

### Constraints

The database applies:

- Primary keys for record identification.
- Foreign keys for referential integrity.
- Unique constraints for backend and pool identity.
- Check constraints for ports, weights, and connection limits.
- Enumerated types for controlled states.
- Generated columns for request retry classification.

These constraints prevent many invalid records from entering the database.

### Triggers

The `audit_backend_status` trigger records backend status changes.

This creates a persistent history that can be used to investigate service interruptions and recovery behavior.

### Health-check function

`record_health_check()`:

1. Locks the backend record.
2. Retrieves the associated pool policy.
3. Stores the health-check result.
4. Updates consecutive failure or success counters.
5. Applies the failure threshold.
6. Applies the recovery threshold.
7. Updates backend state.

The transaction ensures that health-state updates are performed consistently.

### Backend acquisition

`acquire_backend()` implements transactional backend selection.

It:

- Checks that the pool is enabled.
- Locks the pending request.
- Prevents duplicate connection leases.
- Selects an eligible backend.
- Locks the selected backend row.
- Increments its active connection count.
- Creates a connection lease.
- Updates the request state.
- Updates the pool selection cursor.

`FOR UPDATE SKIP LOCKED` helps concurrent transactions avoid selecting a backend row already being acquired by another transaction.

### Connection release

`complete_request()`:

- Locks the active connection lease.
- Updates the backend connection count.
- Records whether the request succeeded.
- Marks the lease as released.
- Updates the request status and completion time.

All operations execute within the calling transaction.

The database functions require the caller to commit or roll back the transaction. A production service must also handle abandoned leases, process crashes, and lease expiration.

## 12. Performance Analysis

Let:

- N = number of eligible backend servers.
- V = number of virtual nodes per backend.
- R = number of incoming requests.

| Algorithm | Selection complexity | Main consideration |
|---|---|---|
| Round Robin | O(1) | Sequential counter |
| Weighted Round Robin | O(N) | Examines eligible weights |
| Least Connections | O(N) | Examines active connections |
| Consistent Hashing | O(log(N × V)) | Hash-ring lookup after construction |

Health-check processing is O(N) per monitoring cycle.

Consistent-hashing ring reconstruction requires sorting the virtual-node positions. In a production system, the ring should be rebuilt only when backend membership or eligibility changes.

For large backend pools, useful optimizations include:

- Maintaining indexed eligible-server collections.
- Caching backend metadata.
- Reducing unnecessary health-state recalculations.
- Using efficient connection pools.
- Avoiding repeated allocation during request selection.
- Collecting metrics asynchronously.
- Applying bounded monitoring concurrency.

The PostgreSQL implementation uses indexes for common operational queries and partial indexes for active backend and connection-lease records.

## 13. Security and Reliability Considerations

A production load-balancing service must address more than backend selection.

### Network security

- Validate backend addresses.
- Restrict access to management endpoints.
- Use TLS for protected communication.
- Prevent unauthorized backend registration.
- Apply network segmentation.
- Avoid exposing internal addresses in public responses.

### Request security

- Validate request paths and methods.
- Enforce request-size limits.
- Apply connection and response timeouts.
- Limit concurrent requests.
- Prevent unbounded retries.
- Preserve request identifiers for tracing.

### Operational security

- Protect database credentials.
- Restrict access to operational tables.
- Audit administrative changes.
- Secure health-check endpoints.
- Avoid storing sensitive request payloads in diagnostic logs.
- Apply retention policies to historical records.

### Reliability

- Use independent health-monitoring paths where appropriate.
- Detect backend saturation.
- Avoid retry storms.
- Configure connection limits.
- Use circuit breakers when appropriate.
- Track recovery transitions.
- Monitor the load balancer itself.
- Maintain redundancy across load-balancer instances.

A health-check success does not guarantee that every application operation will succeed. Application readiness, downstream dependencies, and real request outcomes must also be monitored.

## 14. Important Failure Scenarios

| Failure scenario | Expected system behavior |
|---|---|
| One backend becomes unavailable | Mark it unhealthy after the configured threshold |
| One health probe fails | Preserve state until the threshold is reached |
| All backends become unhealthy | Reject requests without selecting an invalid backend |
| A recovering backend passes one probe | Keep it in recovering state |
| Recovery threshold is reached | Restore backend eligibility |
| Backend reaches connection limit | Exclude it from new selections |
| A safe request fails | Attempt another eligible backend |
| A non-safe request fails | Avoid automatic retry |
| All failover attempts fail | Return a controlled failure |
| Connection accounting becomes inconsistent | Reject invalid release operations |
| Duplicate backend registration occurs | Reject duplicate identity |
| Health monitoring fails | Preserve existing state until a valid result is available |

## 15. Practical Limitations

The five implementations deliberately focus on load-balancing logic rather than implementing a complete network proxy.

The following capabilities require further production infrastructure:

- Actual TCP and HTTP forwarding.
- TLS termination and certificate management.
- Real connection pooling.
- Distributed load-balancer coordination.
- Distributed health-state synchronization.
- Configurable request and connection timeouts.
- Circuit-breaker integration.
- Graceful backend draining.
- Persistent distributed scheduling state.
- Traffic shaping and rate limiting.
- Multi-region routing.
- Dynamic capacity discovery.

The Python, JavaScript, C++, and Java programs use simulated backends. Their operational counters describe the simulation rather than measurements from real network traffic.

The PostgreSQL implementation persists configuration, health results, assignments, connection leases, and failover records. It does not perform HTTP forwarding or network health probes.

These boundaries distinguish an algorithmic load-balancing model from a complete production traffic-management platform.
