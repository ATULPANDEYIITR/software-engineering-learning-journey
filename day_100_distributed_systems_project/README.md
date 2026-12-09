# Distributed Systems Project: Multi-Service Application

## 1. Project Overview

This project implements a distributed order-processing application using five independent technical implementations:

1. Python: Repository-independent distributed application simulation.
2. JavaScript: Asynchronous, event-driven service architecture.
3. C++17: Domain-oriented transaction and governance engine.
4. Java 17: Enterprise service architecture with explicit domain types.
5. PostgreSQL: Relational persistence and distributed workflow management.

The application models an online commerce platform in which customers place orders, inventory is reserved, payments are processed, and orders are confirmed or cancelled.

The central engineering problem is coordinating multiple services without relying on a single transaction that spans every service.

### Business scenario

A customer requests two laptops.

- The API Gateway validates the request.
- The Order Service creates an order.
- The Inventory Service reserves two laptops.
- The Payment Service charges the customer.
- The Order Service confirms the order.
- The messaging infrastructure distributes the resulting events.

If payment fails after inventory reservation, the system must release the reserved inventory.

This is a distributed transaction problem.

## 2. Distributed Systems Architecture

### Logical architecture

    Client Application
          |
          v
      API Gateway
          |
          v
      Order Service
          |
          +--------------------+
          |                    |
          v                    v
    Inventory Service    Payment Service
          |                    |
          +---------+----------+
                    |
                    v
              Event Outbox
                    |
                    v
                Event Bus
                    |
          +---------+----------+
          |                    |
          v                    v
    Notification Service  Analytics Service

### Service responsibilities

| Component | Responsibility |
|---|---|
| API Gateway | Request validation, routing, rate limiting |
| Order Service | Order creation and lifecycle management |
| Inventory Service | Stock management and reservations |
| Payment Service | Charges, payment state and refunds |
| Event Bus | Asynchronous event distribution |
| Outbox | Reliable event publication |
| Inbox | Consumer-side duplicate prevention |
| Saga Coordinator | Multi-service transaction coordination |
| Monitoring | Service health and operational metrics |
| PostgreSQL | Persistent business and workflow records |

Each service owns a defined business responsibility.

A distributed application should avoid allowing unrelated services to modify another service's internal state directly. Communication should take place through clearly defined APIs or messages.

The implementations use shared in-process components to demonstrate service boundaries. A production deployment would run services as separate processes or containers, communicating over a network.

## 3. Core Distributed Systems Concepts

### 3.1 Service decomposition

Service decomposition divides an application into independently manageable business capabilities.

The project separates order management, inventory management, and payment processing.

This provides:

- Independent deployment.
- Independent scaling.
- Separate failure boundaries.
- Clear ownership of business operations.
- Independent service monitoring.

The main tradeoff is increased communication complexity.

A monolithic application can execute many operations inside one process and database transaction. A distributed application must account for network failures, delayed responses, duplicate messages, partial completion, and service outages.

### 3.2 API Gateway

The API Gateway provides a single entry point for client requests.

Its responsibilities include:

- Request validation.
- Client identification.
- Rate limiting.
- Routing.
- Authentication and authorization enforcement.
- Request correlation.
- Response construction.

The implementations validate required customer, product, quantity, and idempotency information.

A production gateway should also enforce request-size limits, TLS, authentication, authorization, structured logging, and distributed tracing.

### 3.3 Synchronous and asynchronous communication

Two communication patterns are relevant.

**Synchronous communication**

A service sends a request and waits for a response.

Example:

    Order Service
          |
          v
    Inventory Service
          |
          v
    Reservation Response

Synchronous communication is appropriate when the caller requires an immediate result.

Its disadvantages include:

- Dependency on service availability.
- Request latency accumulation.
- Timeout management.
- Cascading failures.

**Asynchronous communication**

A service publishes an event without requiring every consumer to respond immediately.

Example:

    Order Service
          |
          v
      OrderCreated
          |
          v
       Event Bus
          |
          +------> Notification Service
          |
          +------> Analytics Service

Asynchronous messaging reduces direct runtime dependencies but introduces eventual consistency and message-processing complexity.

## 4. Event-Driven Architecture

### 4.1 Commands and events

Commands request an operation.

Examples:

- CreateOrder
- ReserveInventory
- ProcessPayment
- RefundPayment

Events describe something that has already happened.

Examples:

- OrderCreated
- InventoryReserved
- PaymentCompleted
- PaymentRefunded
- OrderConfirmed
- OrderCancelled

A command can fail. An event records an established fact.

This distinction is important because events should not be used as unverified requests to perform an operation.

### 4.2 Event structure

The implementations use event information containing:

| Field | Meaning |
|---|---|
| Event ID | Unique event identifier |
| Event type | Business event classification |
| Aggregate ID | Related business entity |
| Payload | Event-specific information |
| Timestamp | Event creation time |

In production, event envelopes should also include schema versions, correlation IDs, causation IDs, producer information, and tenant context where relevant.

### 4.3 Message delivery guarantees

Message delivery can be classified into three broad categories.

| Delivery model | Meaning |
|---|---|
| At-most-once | Messages may be lost but are not intentionally redelivered |
| At-least-once | Messages can be delivered more than once |
| Effectively-once processing | Duplicate delivery is controlled through idempotent processing and durable state |

At-least-once delivery is common in distributed messaging systems.

It does not mean a consumer executes a business operation exactly once.

A message can be delivered again after a consumer processes it but before its acknowledgement reaches the broker.

For this reason, consumers need duplicate detection and idempotent business operations.

## 5. Idempotency

Idempotency means that repeating the same operation does not produce additional unintended business effects.

Consider a customer submitting an order twice because the first HTTP response was lost.

Without idempotency:

    Request 1 -> Order 1001
    Request 2 -> Order 1002

The customer receives two orders.

With idempotency:

    Request 1 -> Order 1001
    Request 2 -> Existing Order 1001

The same idempotency key identifies the logical request.

The Python, JavaScript, C++17, and Java implementations maintain idempotency mappings.

The PostgreSQL implementation uses the `idempotency_keys` table and a unique constraint.

### Important validation rule

An idempotency key must not be reused for a different request.

For example:

| Request | Key | Product | Quantity |
|---|---|---|---:|
| First | REQUEST-001 | LAPTOP | 2 |
| Retry | REQUEST-001 | LAPTOP | 2 |
| Invalid reuse | REQUEST-001 | PHONE | 1 |

The third request must be rejected.

The database stores a request hash to detect changes in request content.

Production systems should calculate this hash from a canonical representation of the complete request, including relevant tenant and customer identifiers.

Idempotency records must be retained for an appropriate period. Expiring them too early can allow delayed retries to create duplicate business operations.

## 6. Transactional Outbox Pattern

### 6.1 Problem

Consider this operation:

1. The Order Service saves an order.
2. The service publishes `OrderCreated`.
3. The process crashes between the two operations.

The order exists, but the event was never published.

The reverse problem is also possible if an event is published before the business transaction commits.

### 6.2 Solution

The transactional outbox pattern stores the business change and its corresponding event in the same database transaction.

    Database Transaction
          |
          +---- Save Order
          |
          +---- Save Outbox Event
          |
          v
        COMMIT
          |
          v
      Outbox Relay
          |
          v
       Message Broker

If the transaction fails, neither the business change nor its outbox event becomes committed.

A separate relay reads unpublished events and sends them to the broker.

### 6.3 Implementation

The PostgreSQL implementation provides:

- `outbox_events`
- Event status.
- Publication attempts.
- Publication timestamps.
- Failure information.
- An index for pending events.
- `publish_pending_events()`.

The Python, JavaScript, and Java implementations provide in-memory outbox simulations.

The C++ implementation uses an event broker abstraction.

### 6.4 Important production limitation

The SQL publication function demonstrates event-state processing. It does not itself connect to Kafka, RabbitMQ, or another broker.

A production relay must:

1. Claim an event.
2. Publish it to the external broker.
3. Wait for broker acknowledgement.
4. Mark it published.
5. Retry failures.
6. Move repeatedly failing events to a dead-letter workflow.

The publication state must not be committed before the external broker acknowledges the event.

A crash after successful broker publication but before database acknowledgement can cause duplicate delivery. Consumer idempotency remains necessary.

## 7. Inbox Pattern and Duplicate Prevention

The inbox pattern maintains a durable record of messages already received by a consumer.

The PostgreSQL table uses:

- Consumer name.
- Event ID.
- Received timestamp.
- Processing timestamp.
- Processing error.

A unique constraint on `(consumer_name, event_id)` prevents the same consumer from registering the same event multiple times.

Different consumers can independently process the same event.

For example:

| Consumer | Event | Processing |
|---|---|---|
| Notification Service | OrderConfirmed | Send confirmation |
| Analytics Service | OrderConfirmed | Update metrics |
| Audit Service | OrderConfirmed | Record audit event |

The consumer's business operation and inbox acknowledgement should be committed atomically when they share the same database.

Otherwise, a crash can create either duplicate effects or lost processing.

## 8. Distributed Transactions and Saga Pattern

### 8.1 Why distributed transactions are difficult

The order workflow involves several independently managed services.

A traditional database transaction cannot automatically guarantee atomicity across independently deployed services and databases.

The Saga pattern handles this by dividing a business transaction into smaller local transactions.

Each completed operation has a corresponding compensating operation where necessary.

### 8.2 Order-processing saga

    START
      |
      v
    Create Order
      |
      v
    Reserve Inventory
      |
      v
    Process Payment
      |
      v
    Confirm Order
      |
      v
    COMPLETE

Failure path:

    Reserve Inventory
          |
          v
     Payment Failure
          |
          v
    Release Inventory
          |
          v
      CANCEL ORDER
          |
          v
    COMPENSATED

### 8.3 Saga steps

| Step | Forward operation | Compensation |
|---|---|---|
| 1 | Create order | Cancel order |
| 2 | Reserve inventory | Release inventory |
| 3 | Charge payment | Refund payment |
| 4 | Confirm order | Apply cancellation policy |

Not every operation has a simple inverse.

For example, a refund is a new financial transaction. It does not erase the original payment.

A compensation can also fail.

If a payment succeeds but a refund request cannot reach the provider, the system must retain the incomplete compensation state and retry or initiate reconciliation.

It must not report a fully compensated transaction when the external refund remains incomplete.

### 8.4 Saga orchestration and choreography

Two common Saga coordination approaches are:

**Orchestration**

A central coordinator determines the next operation and handles compensation.

The order service in this project follows an orchestration-oriented approach.

Advantages:

- Explicit workflow state.
- Easier central monitoring.
- Clear compensation sequence.
- Centralized failure handling.

Disadvantages:

- Coordinator complexity.
- Stronger dependency on workflow implementation.
- Potential central bottleneck.

**Choreography**

Services react to events and publish additional events without a central coordinator.

Advantages:

- Lower direct coupling.
- Independent service behavior.
- Natural event-driven integration.

Disadvantages:

- Distributed workflow visibility.
- More complex debugging.
- Greater difficulty understanding event dependencies.

The PostgreSQL implementation stores saga state and individual saga steps.

## 9. Eventual Consistency

Eventual consistency means that different services can temporarily hold different views of the same business process.

For example:

- The Order Service records a confirmed order.
- The Notification Service has not yet received the confirmation event.
- The Analytics Service still shows the previous order count.

After successful message processing, the relevant service states converge.

Eventual consistency is not the same as data corruption.

It is an expected property of asynchronous distributed workflows.

Applications should distinguish between:

- Pending operations.
- Confirmed operations.
- Failed operations.
- Compensation in progress.
- Fully compensated operations.

User interfaces should not present an unconfirmed operation as a completed business transaction.

## 10. Failure Handling and Resilience

### 10.1 Service failure

A service can become unavailable because of:

- Network interruption.
- Process termination.
- Resource exhaustion.
- Database outage.
- External provider failure.
- Deployment failure.

The application must identify which operations can safely be retried.

### 10.2 Retry mechanisms

Retries are useful for temporary failures.

Exponential backoff increases the delay between repeated attempts.

For example:

| Attempt | Delay |
|---|---:|
| 1 | 100 ms |
| 2 | 200 ms |
| 3 | 400 ms |
| 4 | 800 ms |

Production retry policies should also include jitter to prevent many clients from retrying simultaneously.

Retries should not automatically be applied to permanent failures such as invalid requests or insufficient inventory.

### 10.3 Circuit breaker

The circuit breaker prevents repeated requests to an unhealthy dependency.

It uses three states.

| State | Behavior |
|---|---|
| CLOSED | Requests are allowed |
| OPEN | Requests are rejected temporarily |
| HALF_OPEN | A limited recovery request is permitted |

When the recovery request succeeds, the circuit returns to CLOSED.

When it fails, the circuit returns to OPEN.

The JavaScript and Java implementations include circuit breaker models. The JavaScript implementation also includes exponential retry behavior.

The other implementations demonstrate failure isolation and compensation.

### 10.4 Dead-letter queues

An event can repeatedly fail because of malformed payloads, unavailable dependencies, or consumer defects.

After the configured retry limit, the message can be transferred to a dead-letter queue.

The project maintains dead-letter records with:

- Event identifier.
- Event type.
- Original payload.
- Failure reason.
- Attempt count.
- Failure timestamp.

Dead-letter events require investigation and controlled replay.

Blindly replaying them can reproduce the same failure or duplicate business effects.

### 10.5 Compensation failures

A particularly important edge case occurs when the forward operation fails and its compensation also fails.

Example:

    Inventory Reserved
          |
          v
    Payment Completed
          |
          v
    Order Confirmation Failure
          |
          v
    Payment Refund Failure
          |
          v
    RECONCILIATION REQUIRED

This situation must be monitored separately from a successfully compensated transaction.

The Python, C++17, and Java implementations record compensation failures and surface them to the caller.

The JavaScript implementation reports the compensation error through its domain exception.

The PostgreSQL schema supports saga failure information and refund tracking.

## 11. Database Design

### 11.1 Relational entities

The PostgreSQL implementation models the following relationships:

    Services
       |
       +---- Service Health

    Customers
       |
       +---- Orders
                |
                +---- Order Items
                |
                +---- Payments
                |       |
                |       +---- Refunds
                |
                +---- Inventory Reservations
                |
                +---- Sagas
                |       |
                |       +---- Saga Steps
                |
                +---- Outbox Events

    Products
       |
       +---- Inventory
       |
       +---- Order Items
       |
       +---- Inventory Reservations

    Event Outbox
       |
       +---- Consumer Inbox
       |
       +---- Dead-Letter Events

### 11.2 Integrity controls

The database uses:

- Primary keys for entity identity.
- Foreign keys for relationships.
- Unique constraints for idempotency.
- Check constraints for valid quantities and amounts.
- Partial indexes for pending events.
- Composite indexes for workflow retrieval.
- Triggers for timestamp maintenance.
- Functions for transactional operations.
- Views for operational reporting.

### 11.3 Concurrency control

Inventory reservation is a critical concurrency operation.

Suppose two customers request the last available laptop simultaneously.

Without locking:

    Available Stock = 1

    Customer A reads 1
    Customer B reads 1

    Customer A reserves 1
    Customer B reserves 1

This can create negative or inconsistent inventory.

The `reserve_inventory()` function uses `SELECT ... FOR UPDATE` to lock the relevant inventory row.

The second transaction must wait until the first transaction commits or rolls back.

This prevents both transactions from independently consuming the same stock.

### 11.4 Transaction isolation

PostgreSQL supports several isolation levels.

| Isolation level | Main property |
|---|---|
| READ COMMITTED | Each statement sees committed data at statement execution |
| REPEATABLE READ | Transaction reads a consistent snapshot |
| SERIALIZABLE | Transactions behave as if executed serially |

The correct level depends on the business invariant.

Explicit row locking can be sufficient for inventory reservation without imposing SERIALIZABLE isolation on the entire application.

Deadlocks remain possible when transactions lock multiple records in different orders. Consistent lock ordering and bounded transaction duration reduce this risk.

## 12. Python Implementation

**File:** `distributed_application.py`

### Engineering approach

The Python implementation focuses on simulation and domain behavior.

It uses:

- Dataclasses for domain entities.
- Enums for order, payment, and event states.
- Dictionaries for service-owned state.
- Sets for duplicate detection.
- Deques for event queues.
- Locks for shared in-memory state.
- Exceptions for failure classification.
- A service registry for health reporting.

### Main classes

| Class | Responsibility |
|---|---|
| Event | Immutable event representation |
| EventBroker | Event publication and consumption |
| BaseService | Shared service behavior |
| InventoryService | Inventory reservations |
| PaymentService | Payment and refund management |
| OrderService | Order processing and Saga orchestration |
| APIGateway | Request validation and rate limiting |
| ServiceRegistry | Service health monitoring |
| DistributedApplication | Application composition |

### Execution characteristics

The program executes a successful transaction and a transaction that fails due to insufficient inventory.

The second transaction demonstrates inventory failure and order cancellation.

The broker provides an in-memory at-least-once delivery simulation.

The implementation is useful for understanding service boundaries, workflow state, compensation, and event handling without external infrastructure.

**Limitation:** The services share one process and memory. Their operations are not durable across restarts. The outbox is a simulation, not a database-backed transactional outbox.

## 13. JavaScript Implementation

**File:** `distributed_application.js`

### Engineering approach

The JavaScript implementation focuses on asynchronous processing and event-driven behavior.

It uses:

- Node.js EventEmitter.
- Promises.
- Async and await.
- Maps and Sets.
- Structured cloning.
- Promise-based delays.
- Circuit breakers.
- Exponential retry.
- Asynchronous outbox relaying.

### Main classes and functions

| Component | Responsibility |
|---|---|
| CircuitBreaker | Dependency failure isolation |
| retry | Retry with increasing delay |
| EventBus | Event distribution and deduplication |
| Outbox | Pending event management |
| InventoryService | Stock reservation |
| PaymentService | Asynchronous payment operations |
| OrderService | Saga processing |
| APIGateway | Client request management |
| DistributedApplication | Service composition |

### Concurrency considerations

The inventory service uses a per-product Promise lock.

This allows operations on different products to proceed independently while serializing operations affecting the same product.

For example, a laptop reservation does not need to wait for an unrelated phone reservation.

The lock is held until the operation completes, and its queue is released even when the operation fails.

The implementation is designed for a single Node.js process.

Its in-memory locks do not coordinate multiple application instances.

A production deployment requires shared coordination through a database, broker, or another distributed synchronization mechanism.

## 14. C++17 Implementation

**File:** `distributed_application.cpp`

### Engineering approach

The C++ implementation emphasizes explicit domain modeling, controlled state changes, resource management, and synchronization.

It uses:

- Structures for domain records.
- Classes for service boundaries.
- Enumerations for lifecycle states.
- STL maps and unordered maps.
- Sets for processed-event tracking.
- Mutexes for shared state.
- RAII-based lock management.
- Exceptions for operation failures.
- A deterministic identifier generator.

### Main classes

| Class | Responsibility |
|---|---|
| IdentifierGenerator | Creates identifiers |
| EventBroker | Maintains the event queue |
| InventoryService | Controls stock and reservations |
| PaymentService | Executes payment operations |
| OrderService | Coordinates order workflows |
| DistributedApplication | Composes services |

### Concurrency design

`std::mutex` protects shared data.

`std::lock_guard` ensures locks are released when the corresponding scope exits, including exception paths.

The inventory service protects product stock and reservations as a shared unit.

The event broker separates queue access from event-handler execution.

This reduces the amount of time for which the broker mutex is held.

The program uses standard C++17 facilities and requires no third-party libraries.

**Limitation:** Its event broker and service state are in-memory implementations. It does not provide cross-process communication or durable distributed coordination.

## 15. Java 17 Implementation

**File:** `DistributedApplication.java`

### Engineering approach

The Java implementation emphasizes enterprise domain modeling and explicit state transitions.

It uses:

- Records for immutable domain objects.
- Enums for workflow states.
- Interfaces for event handlers.
- ConcurrentHashMap for concurrent collections.
- ReentrantLock for inventory synchronization.
- Atomic and immutable data patterns.
- Custom exceptions.
- Supplier-based circuit breaker execution.
- Service-level separation.

### Main components

| Component | Responsibility |
|---|---|
| OrderRequest | Validated incoming request |
| Order | Immutable order representation |
| Payment | Immutable payment representation |
| DomainEvent | Immutable event representation |
| TransactionalOutbox | Event persistence abstraction |
| EventBus | Event consumption |
| CircuitBreaker | External dependency protection |
| InventoryService | Inventory operations |
| PaymentService | Financial operations |
| OrderService | Business workflow |
| ApiGateway | Client request entry point |
| Application | System composition |

### State management

Domain objects are immutable records.

When an order changes state, a new record is constructed and stored.

This reduces accidental mutation and makes state transitions explicit.

The Java implementation uses concurrent collections for shared state and per-product locks for inventory updates.

The event handlers are registered by event type.

This separates event production from consumer-specific behavior.

**Limitation:** The concurrent collections and locks operate within a single JVM. Production deployments require durable state and cross-process coordination.

## 16. PostgreSQL Implementation

**File:** `distributed_system.sql`

### Database schema

The SQL implementation creates the `distributed_system` schema.

Its primary tables include:

| Table | Purpose |
|---|---|
| services | Service registry |
| customers | Customer records |
| products | Product catalog |
| inventory | Stock quantities |
| idempotency_keys | Duplicate request prevention |
| orders | Order lifecycle |
| order_items | Order details |
| inventory_reservations | Reserved stock |
| payments | Payment records |
| refunds | Compensation records |
| sagas | Saga execution state |
| saga_steps | Individual workflow steps |
| outbox_events | Pending and published events |
| inbox_events | Consumer duplicate prevention |
| dead_letter_events | Failed messages |
| service_health | Operational monitoring |

### Functions and procedures

| Database object | Purpose |
|---|---|
| `create_order()` | Validates and creates an idempotent order |
| `reserve_inventory()` | Atomically reserves inventory |
| `release_inventory()` | Compensates an inventory reservation |
| `complete_payment()` | Records successful payment |
| `refund_payment()` | Records payment compensation |
| `start_order_saga()` | Initializes saga state |
| `register_event()` | Registers an event for a consumer |
| `publish_pending_events()` | Demonstrates outbox processing |
| `cancel_order()` | Coordinates cancellation and compensation |

### Views

- `order_details`: Combines customer, order, item, and payment information.
- `inventory_position`: Reports available and reserved stock.
- `system_health_report`: Displays service health and recent failures.

### Sample workflow states

The sample data includes:

- A confirmed laptop order.
- A cancelled phone order following a payment failure.
- A confirmed tablet order.
- An order with an intentionally excessive quantity.
- Completed and compensated Saga records.
- Published and pending events.
- A dead-letter notification.

The script demonstrates retrieval, validation, aggregation, eligibility evaluation, and operational reporting.

### Database transaction boundaries

A transaction should own the state changes for one service's local business operation.

For example, inventory reservation should atomically:

1. Lock the inventory record.
2. Validate available stock.
3. Reduce available stock.
4. Increase reserved stock.
5. Insert a reservation record.
6. Insert the corresponding outbox event.

The transaction must either commit all these changes or roll them back.

External payment-provider requests should not be executed while holding long-lived database transactions.

A payment service should use a durable payment state machine and provider idempotency references to handle network timeouts and uncertain payment outcomes.

## 17. Important Design Distinctions

Distributed systems concepts solve different problems and should not be treated as interchangeable.

| Concept | Problem addressed |
|---|---|
| Service decomposition | Business responsibility and deployment boundaries |
| API Gateway | Client entry and request routing |
| Event-driven architecture | Asynchronous communication |
| Idempotency | Duplicate command execution |
| Transactional outbox | Reliable event publication |
| Inbox | Duplicate event consumption |
| Saga | Multi-service transaction coordination |
| Compensation | Recovery from partially completed workflows |
| Eventual consistency | Temporary differences between service states |
| Retry | Temporary failure recovery |
| Circuit breaker | Protection from unhealthy dependencies |
| Dead-letter queue | Isolation of repeatedly failing messages |
| Distributed tracing | Request and event correlation |
| Health monitoring | Service availability and operational visibility |

A successful implementation requires these mechanisms to work together.

For example, an outbox reduces the chance of losing an event, but it does not prevent duplicate delivery. An inbox prevents duplicate event registration, but it does not automatically compensate an incomplete payment. A Saga coordinates business operations, but it does not eliminate network failures.

## 18. Security Architecture

Distributed applications have more security boundaries than single-process applications.

### Authentication

Each externally accessible endpoint must authenticate the caller.

Internal service communication should also use service identity.

### Authorization

Authorization must be enforced independently of request routing.

A valid authenticated client must not automatically gain permission to access every service.

### Transport security

Use TLS for communication between:

- Clients and the API Gateway.
- The API Gateway and application services.
- Services and message brokers.
- Services and databases.

### Secrets management

Do not store passwords, API keys, database credentials, or payment-provider secrets in source files.

Use a managed secrets mechanism and rotate credentials periodically.

### Event security

Event payloads should be validated before processing.

Consumers should verify:

- Event type.
- Schema version.
- Producer identity.
- Required fields.
- Identifier formats.
- Tenant and authorization context.

Sensitive personal and payment information should not be included unnecessarily in event payloads.

### Database security

Use separate database identities for separate services.

Grant only the privileges needed by each service.

Protect sensitive records through access controls, encryption, audit logging, and appropriate retention policies.

## 19. Performance and Scalability

### Horizontal scaling

Stateless service instances can be replicated behind a load balancer.

For example:

    API Gateway
         |
         +------ Order Instance 1
         |
         +------ Order Instance 2
         |
         +------ Order Instance 3

State must be held in shared durable infrastructure rather than only in local memory.

### Database performance

Important techniques include:

- Indexing frequently queried columns.
- Avoiding unnecessary joins.
- Using bounded pagination.
- Keeping transactions short.
- Monitoring lock contention.
- Batching event operations.
- Partitioning large event tables.
- Archiving historical records.

### Event processing performance

Consumers can process independent events concurrently.

Ordering must be preserved where business invariants require it.

For example, inventory reservation and release events for the same order must not be applied in an incorrect sequence.

Partitioning by aggregate ID can help maintain ordering for a given business entity.

### Backpressure

When producers generate events faster than consumers process them, queues grow.

The system should monitor:

- Queue depth.
- Oldest event age.
- Consumer throughput.
- Retry rates.
- Dead-letter volume.
- Processing latency.

Backpressure mechanisms include bounded queues, consumer throttling, load shedding, and controlled producer admission.

## 20. Failure Scenarios and Expected Behavior

| Failure scenario | Expected behavior |
|---|---|
| Invalid customer | Reject the request |
| Unknown product | Reject the request |
| Invalid quantity | Reject the request |
| Duplicate request | Return the existing order |
| Different request with same key | Reject idempotency conflict |
| Insufficient stock | Reject reservation |
| Payment provider unavailable | Cancel or retain a recoverable pending workflow |
| Payment succeeds but response is lost | Query provider using idempotency reference |
| Event delivered twice | Deduplicate processing |
| Event consumer unavailable | Retry delivery |
| Maximum attempts exceeded | Record dead-letter event |
| Refund fails | Keep compensation pending and reconcile |
| Database unavailable | Reject or defer dependent operations |
| Service process restarts | Recover from durable state |
| Consumer falls behind | Monitor lag and apply backpressure |

The in-memory implementations demonstrate selected failure cases. They do not provide complete recovery after process termination.

## 21. Implementation Limitations

The five implementations are educational service models rather than production-ready deployments.

| Capability | Current implementation | Production requirement |
|---|---|---|
| Service separation | Logical classes | Independent processes or containers |
| Network communication | In-process calls | HTTP, gRPC, or messaging |
| Event broker | In-memory queue | Durable broker |
| Outbox | In-memory or database model | Durable relay and acknowledgement |
| Inbox | Event deduplication model | Durable consumer transaction |
| Database | PostgreSQL schema | Managed migrations, backups and replication |
| Distributed locking | Local mutexes or locks | Database or distributed coordination |
| Authentication | Request validation | Identity provider and access policies |
| Monitoring | Basic health reporting | Metrics, logs and distributed traces |
| Recovery | Demonstration compensation | Durable workflow recovery |
| Payment integration | Simulated provider | Actual payment-provider integration |

The distinction between an educational simulation and a production distributed deployment is important.

A collection of service classes in one process demonstrates domain boundaries. It does not, by itself, demonstrate network partitions, independent process failures, replicated databases, or cross-instance coordination.

## 22. Technical Execution

### Python

Runtime: Python 3.10 or newer.

Standard-library implementation.

Entry point: `main()`.

### JavaScript

Runtime: Node.js 18 or newer.

Standard-library implementation.

Entry point: `main()`.

### C++17

Compiler: GCC or Clang supporting C++17.

Compilation standard: `-std=c++17`.

The program uses standard-library containers and synchronization.

### Java

Runtime: Java 17.

Compilation uses the standard Java compiler.

The source file contains the public `DistributedApplication` class.

### PostgreSQL

Database: PostgreSQL 15 or newer.

The SQL script creates its own schema, tables, functions, procedures, triggers, indexes, views, and sample data.

The script should be executed against a database where the executing role has permission to create the required objects.

The intentionally excessive inventory reservation is isolated in a transaction demonstration. Its expected failure should be tested separately because PostgreSQL aborts a transaction after an unhandled statement error.

## 23. Key Technical Terminology

| Term | Definition |
|---|---|
| Aggregate | A consistency boundary for related domain objects |
| Broker | Infrastructure that transports messages |
| Command | A request to perform an operation |
| Consumer | A component that processes events |
| Correlation ID | Identifier connecting related operations |
| Causation ID | Identifier of the event or command that caused another event |
| Dead letter | A message that exceeded its processing retry policy |
| Eventual consistency | Delayed convergence of distributed state |
| Idempotency | Safe repetition of an operation |
| Inbox | Durable record of consumed events |
| Outbox | Durable record of events awaiting publication |
| Saga | Sequence of local transactions with compensating actions |
| Compensation | Business operation that addresses an earlier completed operation |
| Circuit breaker | Mechanism that temporarily blocks calls to an unhealthy dependency |
| Backpressure | Regulation of incoming work when consumers cannot keep up |
| Service discovery | Mechanism for locating service instances |
| Health check | Assessment of service operational condition |
| Distributed tracing | Tracking a request across multiple services |
| Partition | A failure that prevents communication between parts of a distributed system |
| Consistency boundary | Scope within which state changes are coordinated |
| Reconciliation | Process of identifying and correcting incomplete or inconsistent business outcomes |

## 24. Engineering Evaluation

The central design principle demonstrated by this project is that distributed systems cannot rely on the assumptions of a single-process application.

Independent services introduce:

- Independent failure domains.
- Network uncertainty.
- Partial transaction completion.
- Duplicate delivery.
- Temporary data inconsistency.
- Independent scaling requirements.
- Distributed observability requirements.

The implementation addresses these concerns through service decomposition, asynchronous messaging, idempotency, transactional outbox modeling, Saga coordination, compensation, retry policies, circuit breakers, and persistent workflow records.

The most important architectural distinction is between a business operation being requested, a local service operation being committed, an event being published, and the complete distributed business workflow reaching its final state.

These are separate events and must be represented and monitored separately.
