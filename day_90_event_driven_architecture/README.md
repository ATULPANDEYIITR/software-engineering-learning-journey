# Event-Driven Architecture: Events, Producers, and Consumers

## 1. Domain Overview

Event-Driven Architecture (EDA) is a software architecture in which components communicate through events representing significant occurrences within a business or technical system.

An event records something that has already happened. Producers publish events, and consumers independently receive and process them.

For example, an e-commerce application generates an `order.created` event when an order is successfully registered. Inventory, notification, analytics, and billing services can independently react to that occurrence.

The architecture separates the component responsible for producing an event from the components responsible for responding to it.

### Core architecture

    Order Service
          |
          v
      Event Producer
          |
          v
       Event Broker
          |
          v
       Event Topic
          |
          +-------------------+
          |          |        |
          v          v        v
       Inventory  Notification Analytics
       Consumer   Consumer    Consumer
          |          |        |
          v          v        v
       Database   Messages   Reporting

Each component has a defined responsibility. The producer does not need to know the internal implementation of its consumers.

## 2. Fundamental Concepts

### Events

An event is an immutable representation of an occurrence.

Examples include:

- `order.created`
- `payment.completed`
- `inventory.reserved`
- `order.cancelled`
- `customer.registered`
- `shipment.dispatched`

An event envelope generally contains:

| Attribute | Purpose |
|---|---|
| Event ID | Unique event identification |
| Event type | Describes the occurrence |
| Producer | Identifies the originating service |
| Aggregate ID | Identifies the affected business entity |
| Payload | Contains event-specific information |
| Occurred time | Records when the event happened |
| Correlation ID | Connects related events |
| Version | Identifies the event schema version |
| Sequence | Supports ordering within an aggregate |

An event should describe a completed occurrence rather than request that another component perform an action.

For example, `order.created` represents an occurrence. `create.order` is better understood as a command.

### Producers

A producer creates and publishes events.

Examples:

- Order management service
- Payment processing service
- Inventory management service
- Customer management service
- IoT device gateway

The producer owns the business operation that generates the event.

A producer should validate business data before publishing an event. Invalid business operations should not generate misleading success events.

### Consumers

A consumer receives an event and performs a specific operation.

Examples:

| Consumer | Responsibility |
|---|---|
| Inventory consumer | Reserve stock |
| Notification consumer | Send customer notifications |
| Analytics consumer | Update business metrics |
| Billing consumer | Perform billing-related operations |
| Audit consumer | Record business activity |

Multiple consumers can independently subscribe to the same event.

A consumer should not assume that another consumer has completed its work merely because both received the same event.

### Event broker

An event broker manages event distribution between producers and consumers.

Its responsibilities may include:

- Topic-based routing
- Message persistence
- Subscription management
- Consumer delivery
- Acknowledgements
- Retry handling
- Partition management
- Consumer offsets
- Dead-letter handling

The implementations in this repository use an in-memory broker for executable demonstrations. The PostgreSQL implementation provides persistent event and delivery records.

## 3. Events, Commands, and Messages

These concepts have different meanings.

| Concept | Meaning | Example |
|---|---|---|
| Event | Something happened | `order.created` |
| Command | A request to perform an operation | `reserve.inventory` |
| Message | A communication unit | Event or command envelope |
| Notification | Information that an occurrence took place | `payment.completed` |
| Query | A request to retrieve information | `get.order.status` |

An event is normally a statement of fact. A command expresses an intention.

This distinction helps prevent confusion between business requests and business outcomes.

## 4. Event Communication Models

### Publish-subscribe

In publish-subscribe messaging, a producer publishes an event to a topic. Every eligible independent subscriber receives a delivery.

Example:

    order.created
          |
          v
       Broker
          |
          +----------+
          |          |
          v          v
       Inventory  Analytics
          |
          v
       Notification

Each subscriber performs its own operation.

This model is appropriate when multiple independent services need to react to the same business occurrence.

### Point-to-point messaging

Point-to-point messaging distributes work through a queue to one eligible worker.

For example, several notification workers can process messages from the same queue. A particular message is assigned to one worker rather than independently delivered to every worker.

### Consumer groups

A consumer group represents a set of workers sharing a processing responsibility.

The main distinction is:

- Independent subscriptions provide separate deliveries to multiple consumers.
- A consumer group distributes processing work among its members.

The Python implementation demonstrates independent subscriptions. The JavaScript and Java implementations include round-robin consumer-group models.

Production brokers may use partition assignment, leases, offsets, or coordination protocols instead of simple round-robin selection.

## 5. Event Lifecycle

A typical event follows this sequence:

    Business Operation
          |
          v
    Event Creation
          |
          v
    Event Validation
          |
          v
    Event Publication
          |
          v
    Broker Persistence
          |
          v
    Topic Routing
          |
          v
    Consumer Delivery
          |
          v
    Business Processing
          |
          v
    Acknowledgement
          |
          v
    Processing Complete

A failed delivery may follow another path:

    Consumer Failure
          |
          v
    Retry Policy
          |
          +------ Successful
          |          |
          |          v
          |      Acknowledgement
          |
          +------ Retry Limit Exceeded
                     |
                     v
               Dead-Letter Queue
                     |
                     v
               Investigation
                     |
                     v
               Controlled Replay

The event lifecycle is not necessarily a single synchronous transaction. Producers and consumers can operate independently.

## 6. Event Delivery Guarantees

Delivery guarantees describe the relationship between publication and consumer processing.

### At-most-once delivery

A message is delivered zero or one time.

Messages may be lost when failures occur. This approach is suitable only when occasional loss is acceptable.

### At-least-once delivery

A message is delivered one or more times until processing is acknowledged or delivery is abandoned.

This provides stronger delivery reliability but allows duplicate processing.

### Exactly-once processing

Exactly-once behavior is more complicated than preventing duplicate message delivery.

It requires coordinated treatment of:

- Event publication
- Message delivery
- Consumer state changes
- Database transactions
- External side effects
- Offset or acknowledgement persistence

A broker-level guarantee alone does not guarantee that an external payment, email, or database operation occurs exactly once.

A practical design normally combines at-least-once delivery with idempotent business operations.

## 7. Idempotency and Duplicate Handling

Idempotency means that repeating an operation produces the same intended business outcome as performing it once.

Consider an inventory reservation.

If the same `order.created` event is delivered twice, inventory must not be reserved twice.

A consumer can maintain a processed-event identifier or use an idempotency table with a unique constraint.

The general process is:

1. Receive the event.
2. Check whether its event ID has already been processed.
3. If it has, acknowledge the duplicate without repeating the business operation.
4. Otherwise, perform the business operation.
5. Persist the operation and processed-event identifier atomically.
6. Acknowledge the event.

An in-memory set is sufficient for a demonstration but is not sufficient for reliable production processing. The identifier must survive process restarts.

## 8. Event Ordering

Events may be delivered in an order different from their publication order.

For example:

    order.created
    payment.completed
    inventory.reserved

A consumer receiving `inventory.reserved` before `payment.completed` may encounter an invalid business state.

Ordering can be managed through:

- Aggregate identifiers
- Sequence numbers
- Broker partitions
- Partition keys
- Consumer offsets
- State-transition validation
- Out-of-order event buffering

Ordering is generally guaranteed only within a defined scope, such as one partition or aggregate, rather than globally across all events.

The implementations use event sequence identifiers and aggregate identifiers to demonstrate ordering metadata.

The Java implementation also includes an order state machine to reject invalid transitions.

## 9. Event Schema and Versioning

An event schema defines the structure and meaning of an event payload.

For example, version 1 of `order.created` may contain:

| Field | Type |
|---|---|
| order_id | String |
| customer_id | String |
| amount | Decimal |
| currency | String |

A later version may introduce additional fields.

Schema evolution should consider:

- Backward compatibility
- Forward compatibility
- Field naming
- Optional attributes
- Data type changes
- Deprecated fields
- Consumer migration
- Event replay compatibility

Adding an optional field is usually less disruptive than changing an existing field's meaning or type.

The Java and PostgreSQL implementations explicitly represent schema versions.

## 10. Error Handling and Dead-Letter Queues

Not every event can be processed successfully.

Common failures include:

- Temporary database unavailability
- Network timeouts
- Invalid payloads
- Missing business entities
- External API failures
- Consumer software defects
- Business-rule violations

A retry policy handles failures that may be temporary.

### Exponential backoff

An exponential retry policy increases the delay between attempts.

    Delay = Initial Delay × 2^(Attempt - 1)

For example:

| Attempt | Approximate delay |
|---|---:|
| 1 | 100 ms |
| 2 | 200 ms |
| 3 | 400 ms |
| 4 | 800 ms |

A maximum delay should be enforced to prevent unbounded waiting.

Retries should be limited. Permanent business failures should not be retried indefinitely.

### Dead-letter queues

A dead-letter queue stores messages that cannot be processed within the configured retry policy.

A useful dead-letter record contains:

- Original event
- Consumer identity
- Attempt count
- Failure reason
- Failure timestamp
- Resolution status

Dead-letter processing should support investigation, controlled correction, and replay.

Replaying a message must preserve its original event identity when the objective is to retry the same business occurrence.

## 11. Implementation 1: Python

The Python implementation models an asynchronous event-processing application using `asyncio`.

### Main components

| Component | Implementation |
|---|---|
| Event envelope | Frozen dataclass |
| Event classification | Enum |
| Producer | `OrderProducer` |
| Broker | `EventBroker` |
| Consumer | `Consumer` |
| Inventory processing | `InventoryService` |
| Notification processing | `NotificationService` |
| Analytics | `AnalyticsService` |
| Failure storage | `DeadLetter` |
| Metrics | `BrokerMetrics` |

### Important mechanisms

**Immutable event envelope**

The `Event` dataclass provides a consistent event structure. Payloads are validated through JSON serialization before publication.

**Asynchronous processing**

The broker uses `asyncio.gather` to execute independent consumer handlers concurrently.

**Duplicate detection**

Each consumer maintains a set of processed event identifiers.

**Retry processing**

Failed handlers are retried using bounded exponential backoff.

**Dead-letter handling**

Events exceeding the configured retry count are added to a dead-letter queue.

**Serialization**

Events can be serialized to JSON and reconstructed using the deserialization method.

### Demonstration scenario

Three orders are generated.

The inventory, notification, and analytics consumers receive each event independently.

A high-value order exceeds the inventory reservation limit. Inventory processing fails and enters the dead-letter queue after retries.

The notification and analytics consumers can still process the same event.

### Limitations

The broker is in-memory. Events and idempotency records are lost when the application exits.

The implementation does not provide durable transactions, cross-process coordination, distributed locking, or persistent consumer offsets.

## 12. Implementation 2: JavaScript

The JavaScript implementation uses Node.js asynchronous programming and event-driven execution.

### Main components

| Component | Implementation |
|---|---|
| Event envelope | `DomainEvent` |
| Event broker | `EventBroker` |
| Event notification | `EventEmitter` |
| Producer | `OrderProducer` |
| Consumer | `Consumer` |
| Consumer group | `ConsumerGroup` |
| Inventory | `InventoryService` |
| Notification | `NotificationService` |
| Analytics | `AnalyticsService` |

### Important mechanisms

**EventEmitter**

The broker emits lifecycle notifications such as:

- `event.published`
- `event.acknowledged`
- `event.failed`
- `subscription.created`

These notifications are separate from business event delivery.

**Promises**

Consumers process events asynchronously. `Promise.allSettled` ensures that a failed subscriber does not prevent other independent subscribers from completing.

**Maps and Sets**

Maps maintain topic subscriptions and inventory reservations. Sets support idempotency tracking.

**Consumer filtering**

A consumer can inspect an event before executing its business handler.

**Consumer groups**

Round-robin selection distributes eligible events among group members.

**Replay**

The broker includes a dead-letter replay operation that attempts to deliver failed events again.

### Important distinction

An event notification emitted by `EventEmitter` is not equivalent to a durable broker message.

`EventEmitter` is a process-local mechanism. It does not independently provide persistent storage, delivery guarantees, or cross-process communication.

The implementation uses it for operational notifications while the broker manages its own event delivery.

## 13. Implementation 3: C++17

The C++ implementation focuses on explicit domain modeling and a repository-independent event-processing engine.

### Main components

| Component | Implementation |
|---|---|
| Event model | `Event` structure |
| Payload | `EventPayload` |
| Event creation | `EventFactory` |
| Consumer interface | `IConsumer` |
| Inventory | `InventoryConsumer` |
| Notification | `NotificationConsumer` |
| Analytics | `AnalyticsConsumer` |
| Broker | `EventBroker` |
| Producer | `OrderProducer` |

### Important mechanisms

**Abstract consumer interface**

`IConsumer` defines the operations required by every consumer.

Concrete implementations can provide different business behavior without changing the broker.

**Polymorphism**

The broker stores shared pointers to the consumer interface and invokes consumer implementations through virtual methods.

**STL containers**

- `std::map` maintains topic subscriptions.
- `std::unordered_set` tracks duplicate identifiers.
- `std::unordered_map` stores reservations.
- `std::vector` maintains event history and dead letters.

**Exception handling**

Invalid event information and business failures use standard C++ exceptions.

**Domain separation**

The broker controls distribution. The consumers control business processing.

### Complexity considerations

For a topic with N subscribers, publishing an event requires O(N) delivery operations.

Hash-based duplicate lookup has average O(1) complexity.

The event log requires O(E) storage for E retained events.

This implementation is synchronous and single-process. It does not implement distributed message delivery or multithreaded broker execution.

## 14. Implementation 4: Java 17

The Java implementation provides an enterprise-oriented domain model.

### Main components

| Component | Implementation |
|---|---|
| Event envelope | `DomainEvent` record |
| Event factory | `EventFactory` |
| Consumer contract | `EventConsumer` |
| Consumer group | `ConsumerGroup` |
| Broker | `EventBroker` |
| Producer interface | `EventProducer` |
| Order producer | `OrderProducer` |
| State machine | `OrderAggregate` |
| Inventory | `InventoryService` |
| Notifications | `NotificationService` |
| Analytics | `AnalyticsService` |

### Important mechanisms

**Records**

The event envelope uses a Java record to define a compact immutable data structure.

**Interfaces**

The producer and consumer interfaces separate contracts from concrete service implementations.

**ExecutorService**

The broker uses a fixed-size thread pool to execute consumer tasks asynchronously.

**CompletableFuture**

The publication method returns a future representing completion of independent consumer deliveries.

**Concurrent collections**

Thread-safe sets and atomic counters support concurrent processing and metrics.

**Explicit state transitions**

The order aggregate restricts business transitions.

For example:

    CREATED
       |
       v
      PAID
       |
       v
    RESERVED

Invalid transitions raise an exception.

### Enterprise considerations

In production, a consumer should commit its business changes and idempotency record in the same database transaction.

The example uses in-memory tracking to explain the processing model. Its state is not durable across application restarts.

The fixed thread pool limits concurrent task execution, but production implementations also need bounded queues, backpressure, shutdown management, monitoring, and failure isolation.

## 15. Implementation 5: PostgreSQL

The PostgreSQL implementation models persistent event storage and delivery tracking.

It separates event creation from consumer processing.

### Database entities

| Table | Responsibility |
|---|---|
| `producers` | Registered event producers |
| `topics` | Event channels |
| `producer_topic_permissions` | Producer publication permissions |
| `consumers` | Registered consumers |
| `consumer_groups` | Consumer group definitions |
| `consumer_group_members` | Group membership |
| `subscriptions` | Topic subscription configuration |
| `events` | Persistent event records |
| `event_deliveries` | Per-consumer delivery state |
| `dead_letters` | Permanently failed deliveries |
| `processing_audit` | Delivery state changes |

### Relationship model

    Producers
        |
        v
    Producer Permissions
        |
        v
      Topics
        |
        v
       Events
        |
        v
    Subscriptions
        |
        v
    Event Deliveries
        |
        +----------+
        |          |
        v          v
    Consumers  Consumer Groups
        |
        v
    Processing
        |
        +----------+
        |          |
        v          v
    Acknowledged  Failed
                   |
                   v
              Dead Letters

### Data integrity

Primary keys uniquely identify records.

Foreign keys maintain relationships between producers, topics, subscriptions, events, and deliveries.

Check constraints validate:

- Topic naming
- Payload structure
- Event version
- Aggregate sequence
- Retry count
- Retry delay
- Subscription targets

Unique constraints prevent duplicate event identifiers, duplicate aggregate sequence numbers, and duplicate event-consumer delivery records.

### Producer authorization

The `validate_event_publication()` trigger checks whether a producer is active and has permission to publish to the selected topic.

This prevents unauthorized producers from inserting events through the modeled publication workflow.

Database permissions must still be configured separately to control who can directly modify the underlying tables.

### Automatic delivery creation

The `create_event_deliveries()` trigger creates delivery records for active direct subscribers and eligible members of consumer groups whenever an event is inserted.

The unique delivery constraint prevents the same event from being inserted twice for the same consumer.

### Concurrent delivery claiming

The `claim_next_deliveries()` function uses:

- Row-level locking
- `FOR UPDATE`
- `SKIP LOCKED`
- Batch processing

These mechanisms allow multiple workers to claim separate delivery records without waiting for workers that have already locked other records.

The function returns claimed delivery records and moves them into the processing state.

### Retry processing

The `fail_delivery()` function applies the consumer's retry configuration.

It calculates the next attempt time using exponential backoff.

When the configured retry limit is exceeded, the delivery is moved into the dead-letter state and a corresponding dead-letter record is created.

### Acknowledgement

The `acknowledge_delivery()` function only permits acknowledgement of deliveries currently in the processing state.

This prevents arbitrary state changes through the normal acknowledgement function.

### Audit trail

The `audit_delivery_status()` trigger records delivery state transitions in `processing_audit`.

This supports operational investigation and historical reporting.

### Reporting

The script includes:

- Event history retrieval
- Delivery status inspection
- Producer authorization checks
- Consumer performance reports
- Event volume aggregation
- Delivery success rates
- Dead-letter investigation
- Correlation-based event analysis
- Query execution plans

## 16. Event Processing Reliability

Production event-driven systems must address failures across multiple boundaries.

### Transactional outbox

A transactional outbox solves the dual-write problem.

Consider an order service that:

1. Saves an order in its database.
2. Publishes an `order.created` event to a broker.

If the database transaction succeeds but publication fails, the order exists without its event.

The opposite situation can also occur if an event is published before the database transaction commits.

A transactional outbox stores the business change and outgoing event in the same database transaction.

A separate publisher reads committed outbox records and publishes them to the broker.

The outbox record is marked as published only after successful publication. Duplicate publication remains possible, so consumers still require idempotency.

### Backpressure

Backpressure controls the rate at which producers or brokers deliver events to consumers.

Without it, a fast producer can overwhelm a slow consumer.

Common controls include:

- Bounded queues
- Maximum in-flight messages
- Consumer concurrency limits
- Batch-size limits
- Rate limits
- Admission control

### Event replay

Replay allows historical events to be processed again.

It is useful for:

- Rebuilding analytics projections
- Recovering from consumer defects
- Reconstructing application state
- Testing new consumer versions

Replay must account for duplicate processing and changed business rules.

## 17. Security Considerations

Event systems exchange business information across service boundaries.

Important controls include:

- Authenticate producers and consumers.
- Authorize publication and subscription separately.
- Encrypt network communication.
- Encrypt persistent event data where required.
- Validate event schemas.
- Limit payload size.
- Avoid publishing passwords, tokens, or unnecessary personal information.
- Protect broker administration interfaces.
- Audit sensitive event access.
- Restrict dead-letter queue access.
- Apply retention and deletion policies.
- Protect against event injection and replay attacks.

Correlation identifiers and event identifiers are useful for tracing but should not be treated as authentication credentials.

## 18. Observability

An event-driven application needs visibility into both publication and processing.

Useful operational metrics include:

| Metric | Meaning |
|---|---|
| Published events | Total accepted publications |
| Delivered events | Consumer delivery attempts |
| Acknowledgements | Successfully completed deliveries |
| Processing failures | Failed handler executions |
| Retry count | Additional processing attempts |
| Dead-letter count | Permanently failed deliveries |
| Consumer lag | Difference between available and processed events |
| Processing latency | Time between receipt and completion |
| Event age | Time since event creation |
| Queue depth | Number of pending messages |

Correlation IDs help trace multiple events belonging to the same business transaction.

A useful trace might connect:

    order.created
          |
          v
    payment.completed
          |
          v
    inventory.reserved
          |
          v
    notification.sent

Distributed tracing should preserve correlation and trace context across service boundaries.

## 19. Event-Driven Architecture and Other Architectures

| Architecture | Communication | Main characteristic |
|---|---|---|
| Request-response | Direct request and response | Immediate interaction |
| Event-driven | Event publication and subscription | Decoupled reaction |
| Message-driven | Message queues and delivery | Asynchronous communication |
| Service-oriented | Service interfaces | Reusable service capabilities |
| Microservices | Independent services | Separate deployment and ownership |

These architectures are not mutually exclusive.

A microservices application can use event-driven communication for business workflows and synchronous APIs for operations requiring immediate responses.

## 20. Implementation Comparison

| Feature | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Event creation | Yes | Yes | Yes | Yes | Persistent records |
| Producers | Yes | Yes | Yes | Yes | Registered producers |
| Consumers | Yes | Yes | Yes | Yes | Registered consumers |
| Publish-subscribe | Yes | Yes | Yes | Yes | Subscription records |
| Async execution | asyncio | Promises | No | CompletableFuture | Worker claiming |
| Consumer groups | No | Yes | No | Yes | Group membership |
| Idempotency | Yes | Yes | Yes | Yes | Unique delivery constraint |
| Retries | Yes | Yes | Yes | Yes | Retry function |
| Dead letters | Yes | Yes | Yes | Yes | Dead-letter table |
| Persistence | No | No | No | No | Yes |
| Audit | Logging | Event notifications | Logging | Logging | Audit trigger |

The implementations are independent educational models rather than a shared distributed application.

## 21. Limitations and Production Boundaries

The five implementations demonstrate core architecture concepts, but they do not collectively provide a production-ready distributed messaging platform.

Important limitations include:

- The four application implementations use in-memory event storage.
- Consumer idempotency state is not durable.
- The JavaScript consumer group uses round-robin selection rather than distributed partition assignment.
- The Java broker uses a local executor rather than a distributed worker system.
- The C++ implementation processes deliveries synchronously.
- The PostgreSQL implementation models database-backed delivery but does not implement a network transport protocol.
- The PostgreSQL group subscription creates delivery records for group members; it does not implement exclusive partition assignment or load balancing.
- The database workflow does not automatically execute consumer business logic.
- The PostgreSQL acknowledgement and retry functions require an external worker to call them.
- Event schema compatibility is represented through version metadata rather than a complete schema registry.
- Cross-service transactional consistency requires additional mechanisms such as an outbox and idempotent consumers.

The PostgreSQL event table, delivery records, retry functions, and audit records provide a foundation for a durable event-processing workflow. They do not replace the broker coordination and operational facilities required by a distributed messaging platform.

## 22. Practical Application Scenarios

### E-commerce

An order creation event can trigger inventory reservation, payment processing, customer notification, and analytics updates.

### Banking

A transaction event can trigger fraud evaluation, ledger processing, notifications, and compliance monitoring.

### Healthcare

A patient registration event can trigger appointment workflows, notification services, and authorized reporting systems.

### Industrial IoT

A sensor event can trigger threshold evaluation, equipment monitoring, maintenance notifications, and operational analytics.

### Cloud infrastructure

A deployment event can trigger monitoring configuration, security checks, audit recording, and infrastructure reporting.

These applications benefit from separating event generation from independent downstream processing.
