# Microservices: Service Boundaries and Communication

## 1. Architecture and Domain Model

Microservices is an architectural approach in which an application is divided into independently deployable services. Each service owns a specific business capability, exposes a defined interface, and communicates with other services through explicit contracts.

The architecture separates business responsibilities rather than simply dividing an application into multiple executable processes.

A microservice should have:

- A clearly defined business responsibility.
- An identifiable bounded context.
- An independently managed codebase or deployment unit.
- Ownership of its business rules and data.
- A documented communication contract.
- Independent operational monitoring.
- Defined failure and recovery behavior.

### Example: E-commerce architecture

The implementations model an e-commerce application with four business services.

| Microservice | Bounded context | Responsibility |
|---|---|---|
| Order Service | Order Management | Order creation and lifecycle |
| Payment Service | Payment Processing | Payment authorization and refunds |
| Inventory Service | Inventory Management | Stock availability and reservations |
| Notification Service | Customer Communication | Processing business events and notifications |

The architectural relationship is:

API Gateway
    |
    +---- Order Service
    |         |
    |         +---- Payment Service
    |         |
    |         +---- Inventory Service
    |
    +---- Event Broker
              |
              +---- Notification Service

The Order Service coordinates a business workflow. Payment and Inventory independently own their respective operations. Notification consumes business events without becoming part of the synchronous order-processing dependency chain.

## 2. Service Boundaries

### 2.1 Bounded contexts

A bounded context defines the boundary within which a particular domain model and its terminology are valid.

For example, the term `payment` has a specific meaning in the Payment Service. It represents authorization, transaction references, and refunds.

The Inventory Service uses a different domain model involving:

- Products
- Available quantities
- Reservations
- Stock adjustments
- Reservation releases

These models should not be combined into a single shared business object simply because the services participate in the same order workflow.

### 2.2 Business capability ownership

Each service should own the decisions associated with its business capability.

| Concern | Owning service |
|---|---|
| Order status | Order |
| Payment authorization | Payment |
| Refund execution | Payment |
| Product availability | Inventory |
| Stock reservation | Inventory |
| Customer notification | Notification |

The Order Service requests payment authorization but should not independently manipulate payment records.

Likewise, it requests inventory reservations rather than directly modifying inventory quantities.

This prevents one service from depending on another service's internal implementation.

### 2.3 Service independence

Independent deployment means that one service can be built, released, scaled, and monitored without requiring every other service to be released simultaneously.

Independence does not mean that services have no dependencies.

The Order Service depends on Payment and Inventory for its main business workflow. These dependencies must be explicitly modeled and managed.

Important design considerations include:

- Stable API contracts.
- Backward-compatible changes.
- Independent deployment pipelines.
- Versioned interfaces.
- Limited shared libraries.
- Explicit service ownership.
- Independent database ownership.
- Controlled dependency changes.

### 2.4 Database ownership

Database ownership is an important boundary-enforcement mechanism.

The preferred relationship is:

Order Service ------ Order Database

Payment Service ---- Payment Database

Inventory Service -- Inventory Database

Notification Service -- Notification Database

The services should not directly modify each other's tables.

The PostgreSQL implementation uses one schema to demonstrate the complete relational architecture. It represents logical service ownership through service identifiers and separate domain tables.

A production deployment would normally separate service databases or enforce equivalent access restrictions.

## 3. Service Communication

Microservices primarily communicate through two broad patterns:

1. Synchronous request-response communication.
2. Asynchronous message-based communication.

These patterns serve different purposes and should not be treated as interchangeable.

### 3.1 Synchronous communication

Synchronous communication occurs when one service sends a request to another service and requires a response before continuing its current operation.

Typical mechanisms include:

- HTTP REST APIs.
- gRPC.
- Request-response messaging.
- Internal RPC mechanisms.

Example:

Order Service
    |
    | POST /api/v1/payments
    v
Payment Service
    |
    | Authorization response
    v
Order Service

The Order Service waits for the Payment Service to return an authorization result.

The response may contain:

- Transaction identifier.
- Authorization status.
- Error information.
- Correlation identifier.

**Advantages**

- Simple request-response model.
- Immediate feedback.
- Convenient for operations requiring a direct decision.
- Straightforward API contract validation.

**Limitations**

- Increased runtime dependency.
- Request latency includes remote processing.
- Network failures affect the caller.
- Service outages can propagate.
- Long dependency chains increase response times.

For example, if the Order Service requires Payment and Inventory sequentially, total processing time includes both remote operations and their communication overhead.

### 3.2 Asynchronous communication

Asynchronous communication allows one service to publish an event without requiring every consumer to respond immediately.

Example:

Order Service
    |
    | Publish order.completed
    v
Message Broker
    |
    +---- Notification Service
    |
    +---- Analytics Service
    |
    +---- Audit Service

The publishing service does not need to wait for every consumer to complete its work.

An event describes something that has already happened.

Examples:

| Event | Meaning |
|---|---|
| `order.created` | An order was created |
| `payment.authorized` | Payment was authorized |
| `inventory.reserved` | Stock was reserved |
| `order.completed` | Order processing completed |
| `order.failed` | Order processing failed |

**Advantages**

- Reduced direct coupling.
- Independent consumer processing.
- Better support for event-driven workflows.
- Natural integration with multiple consumers.
- Improved tolerance of temporary consumer outages.

**Limitations**

- Eventual consistency.
- Duplicate message delivery.
- Event ordering challenges.
- More complicated debugging.
- Dead-letter handling requirements.
- Additional infrastructure and operational complexity.

### 3.3 Communication comparison

| Characteristic | Synchronous | Asynchronous |
|---|---|---|
| Response | Immediate | Deferred |
| Coupling | Higher runtime coupling | Lower runtime coupling |
| Latency | Caller waits | Caller can continue |
| Failure handling | Timeouts and retries | Redelivery and dead letters |
| Consistency | Often immediate | Often eventual |
| Typical use | Payment authorization | Notifications |
| Infrastructure | API gateway or RPC | Message broker |

An architecture can use both patterns within the same business workflow.

The examples use synchronous communication for payment authorization and inventory reservation, followed by asynchronous events for downstream notifications.

## 4. API Contracts and Service Discovery

### 4.1 API contracts

An API contract defines how a service communicates with external consumers.

A contract specifies:

- Service name.
- API version.
- Endpoint.
- HTTP method.
- Request structure.
- Response structure.
- Timeout.
- Ownership.

Example:

| Property | Value |
|---|---|
| Service | Payment |
| Version | v1 |
| Endpoint | `/api/v1/payments` |
| Method | POST |
| Timeout | 1500 ms |
| Request | Order identifier and amount |
| Response | Authorization result and transaction reference |

The Python, JavaScript, C++17, and Java implementations validate contract metadata.

The SQL implementation stores contracts in `api_contracts`, with JSONB request and response schemas.

A contract is not merely documentation. It is an interface boundary between independently implemented services.

### 4.2 API versioning

Versioning allows an interface to evolve without immediately breaking existing consumers.

For example:

- `/api/v1/payments`
- `/api/v2/payments`

A new version may introduce additional request attributes or different response semantics.

Backward-compatible changes should be preferred where practical.

Examples include adding optional response fields or introducing optional request properties.

Removing required fields, changing field meanings, or altering response types can break existing consumers.

### 4.3 Service discovery

Service discovery identifies available service instances at runtime.

A registry can maintain:

- Logical service name.
- Network address.
- Port.
- API version.
- Instance health.
- Registration time.

Example:

| Service | Host | Port | Status |
|---|---|---:|---|
| Order | 127.0.0.1 | 8001 | Healthy |
| Payment | 127.0.0.1 | 8002 | Healthy |
| Inventory | 127.0.0.1 | 8003 | Healthy |
| Notification | 127.0.0.1 | 8004 | Healthy |

A logical service name should remain independent of a particular machine or container address.

Production service discovery may be provided through DNS, orchestration platforms, service registries, or service meshes.

The implementations use in-memory registries for executable simulations.

## 5. Reliability and Failure Management

Network communication introduces failure conditions that are less common in a single-process application.

A remote service can become unavailable, respond slowly, return an error, or become overloaded.

Reliability mechanisms reduce the impact of these conditions.

### 5.1 Timeouts

A timeout establishes the maximum period a caller waits for a remote operation.

For example, a Payment Service request might have a timeout of 1500 milliseconds.

Without a timeout, an unresponsive dependency can occupy application resources for an excessive period.

Timeouts should be selected according to:

- Expected processing latency.
- Service-level objectives.
- Network conditions.
- Downstream dependencies.
- End-to-end request deadlines.

Timeouts should propagate through a request chain rather than allowing every downstream operation to consume an independent unrestricted period.

### 5.2 Retries

A retry attempts an operation again after a recoverable failure.

Exponential backoff increases the delay between successive attempts.

The basic calculation is:

\[
D_n = D_0 \times b^n
\]

Where:

- \(D_n\) is the delay before retry \(n\).
- \(D_0\) is the initial delay.
- \(b\) is the backoff multiplier.

Example:

| Attempt | Delay |
|---|---:|
| Initial request | 0 ms |
| Retry 1 | 50 ms |
| Retry 2 | 100 ms |
| Retry 3 | 200 ms |

Retries should not automatically be applied to every failure.

A permanent validation error should not be retried as if it were a temporary network failure.

Randomized jitter can also reduce synchronized retry spikes.

A further requirement is idempotency. Retrying a payment request must not create multiple charges for the same logical transaction.

### 5.3 Circuit breaker

A circuit breaker prevents repeated requests to a dependency that is experiencing failures.

It has three principal states.

| State | Behavior |
|---|---|
| CLOSED | Requests are permitted |
| OPEN | Requests are rejected |
| HALF_OPEN | A limited recovery request is permitted |

State transitions:

CLOSED
   |
   | Failure threshold reached
   v
OPEN
   |
   | Recovery interval expires
   v
HALF_OPEN
   |
   +---- Success ----> CLOSED
   |
   +---- Failure ----> OPEN

The circuit breaker protects callers from repeatedly waiting for an unhealthy dependency.

It is different from a retry mechanism.

Retries attempt to recover an individual operation. A circuit breaker prevents repeated calls when the dependency appears persistently unhealthy.

### 5.4 Bulkhead isolation

A bulkhead limits the resources allocated to a particular dependency.

For example, a service client may allow a maximum of five concurrent requests to Inventory.

If Inventory becomes slow, requests beyond this limit can be rejected rather than consuming all available application capacity.

Separate resource pools for separate dependencies reduce the possibility that one failure will affect unrelated operations.

The JavaScript implementation includes a concurrency limiter. The Java implementation uses a bounded executor.

### 5.5 Idempotency

An operation is idempotent when repeating the same logical operation does not produce additional unintended effects.

For example:

- The first inventory reservation deducts two laptops.
- A duplicate request for the same order does not deduct another two.
- The existing reservation is returned.

An idempotency key identifies the logical operation.

The SQL implementation enforces uniqueness through:

- `service_requests`.
- `event_deliveries`.
- `processed_events`.
- `inventory_reservations`.

In a distributed system, idempotency must be enforced at the actual operation boundary. Merely checking whether an event was received is insufficient if concurrent consumers can process the same event simultaneously.

### 5.6 Dead-letter queues

A dead-letter queue stores messages that cannot be processed successfully after the configured retry policy.

It provides a separate location for:

- Failed event processing.
- Error investigation.
- Controlled replay.
- Permanent message rejection.
- Operational auditing.

A dead-letter message should preserve its original event identifier, payload, error, consumer identity, and retry history.

## 6. Distributed Transactions and the Saga Pattern

A distributed transaction involves operations across multiple independently managed services.

Consider an order requiring:

1. Payment authorization.
2. Inventory reservation.
3. Order completion.

A traditional database transaction cannot normally provide one atomic transaction across independent service databases.

The Saga pattern addresses this problem through a sequence of local transactions and compensating operations.

### 6.1 Order-processing workflow

Order Service
    |
    v
Create Order
    |
    v
Authorize Payment
    |
    v
Reserve Inventory
    |
    v
Complete Order

If inventory reservation fails after payment authorization, the workflow must compensate for the earlier payment operation.

### 6.2 Compensation

The reverse workflow is:

Payment Authorized
    |
    v
Inventory Reservation Fails
    |
    v
Refund Payment
    |
    v
Mark Order Failed

A compensating transaction does not necessarily reverse the original operation at the database level.

It executes a new business operation intended to restore an acceptable business state.

For example, a payment refund is a separate financial transaction, not deletion of the original payment authorization.

### 6.3 Saga orchestration

The Order Service acts as the orchestrator.

It maintains workflow progress and invokes each participating service.

| Step | Service | Action | Compensation |
|---|---|---|---|
| 1 | Payment | Authorize payment | Refund payment |
| 2 | Inventory | Reserve stock | Release stock |
| 3 | Order | Complete order | Failure state and recovery |

The Python, JavaScript, C++17, and Java implementations model this orchestration.

The PostgreSQL implementation represents the workflow through `sagas` and `saga_steps`.

### 6.4 Saga limitations

Saga workflows require careful handling of:

- Duplicate commands.
- Repeated compensations.
- Partial failures.
- Service outages during compensation.
- Concurrent order updates.
- Eventual consistency.
- Long-running transactions.

Compensation itself can fail. Therefore, production implementations need durable workflow state, retryable compensation operations, and operational intervention procedures.

## 7. Event-Driven Architecture and Transactional Outbox

An event-driven architecture separates event producers from event consumers.

The producer publishes an event after a business operation. Consumers independently process the event.

A common reliability problem occurs when a service commits a database transaction but fails before publishing the corresponding event.

The Transactional Outbox pattern addresses this problem.

The service writes:

1. The business state change.
2. The corresponding event record.

Both writes occur in the same local database transaction.

A separate publisher reads the outbox and sends events to the broker.

Business Transaction
        |
        +---- Update Business Record
        |
        +---- Insert Outbox Event
                    |
                    v
              Commit Transaction
                    |
                    v
              Event Publisher
                    |
                    v
               Message Broker
                    |
                    v
                Consumers

The PostgreSQL implementation uses `domain_events` as the outbox table.

The event claiming function uses `FOR UPDATE SKIP LOCKED` to allow multiple workers to claim different records without blocking one another.

The database transaction should remain short. Actual broker communication should happen through an application-level publisher.

The outbox does not automatically provide exactly-once delivery. Consumers must still handle duplicate delivery.

## 8. Distributed Tracing and Observability

A request may travel through several services before reaching its final destination.

Traditional application logs are insufficient when individual services generate independent log streams.

Distributed tracing connects operations through trace identifiers and span relationships.

### 8.1 Trace structure

Trace
 |
 +---- Order Service: create_order
          |
          +---- Payment Service: authorize_payment
          |
          +---- Inventory Service: reserve_inventory

A trace contains multiple spans.

| Field | Purpose |
|---|---|
| Trace ID | Identifies the complete distributed request |
| Span ID | Identifies an individual operation |
| Parent Span ID | Connects an operation to its caller |
| Service | Identifies the executing service |
| Operation | Describes the operation |
| Start time | Records operation start |
| End time | Records operation completion |
| Status | Records success or failure |

Correlation identifiers connect application logs, messages, and business transactions.

### 8.2 Metrics

Useful service metrics include:

- Request count.
- Successful request count.
- Failure count.
- Rejected request count.
- Average latency.
- Timeout count.
- Retry count.
- Circuit-breaker state.
- Queue depth.
- Dead-letter count.

The implementations maintain basic in-memory metrics, while PostgreSQL stores historical measurements in `service_metrics`.

For production monitoring, average latency should be supplemented with latency percentiles such as p50, p95, and p99.

## 9. Implementation Architecture

The five source files demonstrate the same domain using different engineering approaches.

| File | Main engineering perspective |
|---|---|
| Python | Repository-independent simulation and domain modeling |
| JavaScript | Event-driven execution, asynchronous communication and concurrency control |
| C++17 | Explicit service interfaces, typed domain models and resource management |
| Java 17 | Enterprise-oriented contracts, immutable records, executors and state transitions |
| PostgreSQL | Durable relational state, transactional integrity and reporting |

### 9.1 Python implementation

The Python program uses:

- `dataclass` for service contracts, orders, events, and trace spans.
- `Enum` for lifecycle and circuit states.
- Dictionaries for registries and domain storage.
- `deque` for event queues.
- Sets for duplicate-event detection.
- Exceptions for communication and validation failures.
- Classes for independent service boundaries.

The `ServiceRegistry` performs service discovery.

`ServiceClient` provides synchronous communication with retries and circuit-breaker support.

`EventBus` demonstrates event publication, subscription, and dead-letter recording.

`OrderService` coordinates the Saga workflow.

The program includes executable assertions for successful processing, failure compensation, duplicate event handling, and circuit-breaker transitions.

The implementation is an in-memory simulation. Its event queue and business state are not durable across process restarts.

### 9.2 JavaScript implementation

The JavaScript program uses Node.js capabilities to emphasize asynchronous execution.

Important mechanisms include:

- Private class fields for registry encapsulation.
- `Map` for service and domain storage.
- `Set` for processed-event tracking.
- `EventEmitter` for event subscriptions.
- `async` and `await` for asynchronous service communication.
- `Promise.race` for timeout handling.
- `AbortController` for cancellation signaling.
- `Bulkhead` for concurrency limits.

The event broker awaits its subscribers so consumer failures can be detected.

The retry mechanism is intentionally separated from circuit-breaker evaluation.

The program uses Node.js standard-library functionality without third-party packages.

The in-memory event broker is not a replacement for a durable distributed messaging system.

### 9.3 C++17 implementation

The C++ program uses explicit interfaces and typed domain structures.

Important components include:

- `IService` for service abstraction.
- `BaseService` for shared operational behavior.
- `ServiceContract` for interface metadata.
- `ServiceRegistry` for runtime discovery.
- `CircuitBreaker` for failure isolation.
- `ServiceClient` for synchronous calls.
- `EventBus` for event delivery.
- `OrderService` for Saga orchestration.

STL containers support different domain requirements:

| Container | Usage |
|---|---|
| `unordered_map` | Service lookup and business records |
| `map` | Event subscriber organization |
| `set` | Duplicate-event detection |
| `vector` | Event queues and subscribers |

The implementation uses `shared_ptr` to represent shared service instances managed by the application registry.

Its in-memory services execute in a single process. It models communication boundaries but does not implement real network transport.

### 9.4 Java 17 implementation

The Java implementation uses enterprise-oriented domain modeling.

Important features include:

- Records for immutable request and response structures.
- Interfaces for service contracts.
- Abstract classes for common service behavior.
- Enums for lifecycle states.
- `ExecutorService` for asynchronous execution.
- `Future.get` for timeout-controlled waiting.
- `Concurrent`-aware synchronization for shared service state.
- Custom exceptions for domain and infrastructure failures.

The `Order` aggregate controls valid lifecycle transitions.

For example, an order cannot move directly from `PENDING` to `COMPLETED`.

The `ServiceClient` separates service discovery, timeout management, retries, and circuit-breaker handling.

The executor is explicitly shut down after the application finishes.

The implementation uses a fixed-size thread pool. Production systems would also need bounded request queues, carefully configured bulkheads, and end-to-end deadline propagation.

### 9.5 PostgreSQL implementation

The SQL file models the architecture using relational structures.

Principal relationships include:

| Table | Purpose |
|---|---|
| `teams` | Service ownership |
| `services` | Service registry |
| `api_contracts` | API interface definitions |
| `service_dependencies` | Communication relationships |
| `service_instances` | Registered instances |
| `service_requests` | Request history |
| `domain_events` | Transactional outbox |
| `event_subscriptions` | Consumer subscriptions |
| `event_deliveries` | Delivery tracking |
| `processed_events` | Idempotency records |
| `orders` | Order aggregates |
| `payments` | Payment transactions |
| `inventory` | Product stock |
| `inventory_reservations` | Reservation history |
| `sagas` | Distributed workflow state |
| `saga_steps` | Saga operation history |
| `circuit_breakers` | Dependency failure state |
| `trace_spans` | Distributed tracing |
| `service_metrics` | Historical operational metrics |

Foreign keys preserve referential integrity.

Unique constraints prevent duplicate logical records.

Check constraints validate values such as payment amounts, inventory quantities, API timeouts, and retry counts.

Partial indexes improve access to pending events and deliveries.

The `reserve_inventory` function uses row-level locking to prevent concurrent transactions from reserving the same available stock.

The `record_event_processing` function uses a composite primary key to enforce consumer-level idempotency.

The order transition trigger rejects invalid lifecycle changes.

## 10. Relational Workflow and Data Integrity

### 10.1 Service relationships

The database establishes the following relationship:

Teams
  |
  v
Services
  |
  +---- API Contracts
  |
  +---- Service Instances
  |
  +---- Service Dependencies
  |
  +---- Service Requests
  |
  +---- Domain Events
  |
  +---- Service Metrics

Service ownership is represented through `owner_team_id`.

Service dependencies use separate consumer and provider foreign keys, making the direction of communication explicit.

### 10.2 Order relationships

Orders
  |
  +---- Payments
  |
  +---- Inventory Reservations
  |
  +---- Sagas
  |
  +---- Domain Events
  |
  +---- Distributed Traces

The order identifier connects the business workflow across participating service domains.

The correlation identifier connects operations that belong to the same distributed execution.

These identifiers serve different purposes:

- Order ID identifies the business aggregate.
- Event ID identifies a particular event.
- Request ID identifies a communication attempt.
- Correlation ID connects related operations.
- Trace ID identifies an observability trace.
- Span ID identifies an individual operation.

They should not be treated as interchangeable identifiers.

## 11. Performance and Scalability

Microservices introduce additional network, serialization, scheduling, and operational overhead.

Splitting an application into more services does not automatically improve performance.

### 11.1 Communication overhead

A local function call generally has less overhead than a remote network request.

Remote communication introduces:

- Network latency.
- Serialization.
- Deserialization.
- Authentication.
- Connection management.
- Scheduling.
- Remote failure handling.

Therefore, excessive service-to-service calls can create a distributed monolith.

A distributed monolith has multiple deployable services but retains strong runtime coupling.

### 11.2 Service scaling

Independent services can scale according to their workloads.

For example:

| Service | Possible scaling driver |
|---|---|
| Order | Incoming order volume |
| Payment | Transaction volume |
| Inventory | Reservation and stock-query volume |
| Notification | Event queue depth |

Independent scaling is most effective when service boundaries reflect genuinely separate workload characteristics.

### 11.3 Database performance

Important database design choices include:

- Indexing frequently queried foreign keys.
- Using partial indexes for pending records.
- Keeping event-processing transactions short.
- Avoiding unnecessarily large JSONB documents.
- Applying pagination to historical queries.
- Archiving old request and trace records.
- Monitoring lock contention.
- Preventing unbounded event-table growth.

The inventory reservation function locks the relevant stock row to protect correctness under concurrent updates.

This can reduce contention for popular products, so high-volume inventory systems may require more advanced reservation strategies.

### 11.4 Event throughput

An asynchronous architecture can process events independently of the producer.

Practical throughput depends on:

- Broker partitioning.
- Consumer concurrency.
- Event size.
- Processing duration.
- Database write capacity.
- Retry frequency.
- Ordering requirements.

Partitioning by aggregate identifier can help preserve per-aggregate event ordering while allowing unrelated aggregates to be processed concurrently.

## 12. Security Considerations

Service boundaries must also enforce security boundaries.

### 12.1 Authentication and authorization

Every externally accessible service endpoint should authenticate callers and authorize individual operations.

Relevant mechanisms include:

- OAuth 2.0.
- OpenID Connect.
- Mutual TLS.
- Service identities.
- Short-lived access tokens.
- Role-based access control.
- Attribute-based access control.

A trusted internal network does not eliminate the need for service authentication.

### 12.2 Transport security

Service-to-service traffic should use encrypted transport.

TLS protects communication against interception and unauthorized modification.

Mutual TLS can additionally authenticate both communication endpoints.

### 12.3 Database isolation

A production deployment should use separate service-specific database credentials.

The Payment Service should not receive unrestricted permission to modify Inventory records.

The Notification Service should not be able to alter order financial information.

Least-privilege access reduces the impact of compromised credentials.

### 12.4 Sensitive information

Payment credentials and personal information should not be included unnecessarily in event payloads or distributed logs.

Operational records should use appropriate retention, masking, encryption, and access controls.

The example implementations use synthetic business data and do not implement real payment processing.

## 13. Failure Scenarios

| Failure | Expected handling |
|---|---|
| Payment unavailable | Retry within policy, then fail safely |
| Inventory timeout | Apply timeout and retry policy |
| Inventory stock insufficient | Compensate authorized payment |
| Duplicate payment request | Return existing authorization |
| Duplicate inventory request | Return existing reservation |
| Duplicate event | Skip already processed event |
| Consumer processing failure | Retry or record dead letter |
| Service overload | Apply concurrency limits |
| Persistent dependency failure | Open circuit breaker |
| Compensation failure | Preserve workflow state for recovery |
| Invalid API request | Reject through validation |
| Missing service registration | Report discovery failure |

A reliable architecture distinguishes between business failures and infrastructure failures.

For example:

- Insufficient stock is a business failure.
- A network timeout is an infrastructure failure.
- Invalid payment information is a validation failure.
- An unavailable dependency is an operational failure.

Each category requires different handling.

## 14. Important Architectural Distinctions

| Concept | Meaning |
|---|---|
| Microservice | Independently deployable business service |
| Bounded context | Boundary of a domain model |
| Service contract | Defined communication interface |
| Service discovery | Identification of available instances |
| Synchronous communication | Request-response interaction |
| Asynchronous communication | Deferred event or message processing |
| Event | Record of a business occurrence |
| Command | Request for an operation to be performed |
| Idempotency | Repeated execution without duplicate effects |
| Circuit breaker | Protection from persistently failing dependencies |
| Bulkhead | Resource isolation between operations |
| Saga | Coordination of distributed business transactions |
| Compensation | Business operation that counteracts an earlier operation |
| Transactional outbox | Durable event recording alongside business changes |
| Eventual consistency | State convergence through asynchronous processing |
| Distributed tracing | Tracking operations across service boundaries |

A command and an event have different meanings.

`AuthorizePayment` is a command requesting an action.

`PaymentAuthorized` is an event describing a completed business action.

This distinction is important when designing APIs and message schemas.

## 15. Execution and Verification

### Python

Run with Python 3.10 or later:

`python microservices.py`

The program demonstrates service registration, order processing, failure compensation, event processing, idempotency, circuit breakers, and trace generation.

### JavaScript

Run with Node.js 18 or later:

`node microservices.js`

The program demonstrates asynchronous service communication, event subscriptions, concurrency limits, retries, and circuit-breaker transitions.

### C++17

Compile:

`g++ -std=c++17 -O2 microservices.cpp -o microservices`

Execute:

`./microservices`

The program demonstrates typed service interfaces, service discovery, event delivery, inventory reservations, and Saga compensation.

### Java 17

Compile:

`javac MicroservicesApplication.java`

Execute:

`java MicroservicesApplication`

The program demonstrates enterprise service contracts, domain records, state transitions, executor-based communication, and service metrics.

### PostgreSQL

Execute:

`psql -U postgres -d postgres -f microservices.sql`

The SQL script creates the schema, tables, constraints, indexes, triggers, functions, views, and representative records.

It also executes successful and unsuccessful order workflows, compensation, event processing, idempotency checks, and reporting queries.

The script requires permission to create schema objects and the `pgcrypto` extension functionality used by `gen_random_uuid()`.

## 16. Limitations of the Demonstrations

The five implementations are architectural simulations rather than complete production microservices deployments.

They intentionally use in-memory registries, service instances, and event queues to make communication and failure-handling mechanisms executable without requiring external infrastructure.

The following production concerns remain outside the implemented runtime:

- Actual HTTP or gRPC network transport.
- Distributed service discovery.
- Persistent message-broker infrastructure.
- Cross-service authentication and authorization.
- Production-grade distributed tracing exporters.
- Durable retry scheduling.
- Multi-instance leader election.
- Database-per-service deployment.
- Distributed locking and recovery coordination.
- Automated schema compatibility testing.
- Deployment orchestration.
- Real payment gateway integration.

The SQL implementation provides a shared relational model for learning and auditing. It does not establish a distributed transaction across independently deployed databases.

The Python, JavaScript, C++17, and Java implementations also differ in their treatment of concurrency, timeout cancellation, and event persistence. Their shared business scenario does not imply identical runtime guarantees.

The most important architectural property demonstrated throughout the project is the separation of business ownership, communication contracts, failure boundaries, and distributed workflow coordination.```
