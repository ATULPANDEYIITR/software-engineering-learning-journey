# Microservices Architecture: Decomposition and Ownership

## 1. Architecture Fundamentals

Microservices architecture structures an application as a collection of independently deployable services. Each service is responsible for a defined business capability and maintains control over its implementation, data and operational lifecycle.

The central architectural decision is not how many services an application should contain. It is how business responsibilities should be divided so that teams can develop, deploy, maintain and scale their services with limited coordination.

A microservice should have:

- A clearly defined business responsibility.
- An identifiable bounded context.
- An accountable development and operational team.
- Ownership of its business data.
- Explicit interfaces for external communication.
- A controlled set of dependencies.
- Independent deployment and failure-handling mechanisms.

A system containing multiple independently deployed applications is not necessarily well-designed as a microservices architecture. Meaningful business boundaries, data ownership and operational independence are equally important.

## 2. Decomposition and Ownership

### 2.1 Service decomposition

Service decomposition is the process of identifying business capabilities and assigning them to independently manageable services.

A decomposition should consider:

| Criterion | Architectural question |
|---|---|
| Business capability | What business activity does the service perform? |
| Domain boundary | Which business concepts belong together? |
| Data ownership | Which service controls the associated records? |
| Change frequency | Do the responsibilities change together? |
| Team ownership | Can one team maintain the service? |
| Dependencies | How much coordination does the service require? |
| Scalability | Does the capability have independent resource requirements? |
| Failure isolation | Can the capability operate when another service fails? |
| Security | Does the capability require separate access controls? |

Decomposition should follow business boundaries rather than merely dividing an existing application into technical layers.

For example, creating separate services for database access, business logic and user-interface rendering does not necessarily produce meaningful business ownership.

### 2.2 Business capabilities

A business capability describes an activity that an organisation must perform.

The example architecture identifies these capabilities:

| Capability | Owning service |
|---|---|
| Customer registration | Customer Service |
| Customer profiles | Customer Service |
| Order management | Order Service |
| Inventory reservation | Inventory Service |
| Payment authorization | Payment Service |
| Notification delivery | Notification Service |

A capability should have one authoritative owner.

This does not mean that only one service can use the capability. Other services can consume it through approved interfaces, but ownership of its authoritative implementation and data remains with the designated service.

### 2.3 Bounded contexts

A bounded context is a domain boundary within which business terminology, rules and data models have a consistent meaning.

For example:

- Customer Management owns customer identity and profile concepts.
- Order Management owns order creation and lifecycle concepts.
- Inventory Management owns stock availability and reservation concepts.
- Payment Processing owns payment authorization and refund concepts.
- Customer Communication owns notification delivery.

A customer identifier may appear in multiple services. Its presence does not transfer ownership of the customer record to those services.

Each bounded context should define its own model and expose the information that other contexts require.

## 3. Service Ownership

Service ownership establishes responsibility for a service throughout its lifecycle.

Ownership should cover:

- Business functionality.
- Source code.
- API contracts.
- Data models and migrations.
- Deployment configuration.
- Monitoring and alerting.
- Security controls.
- Incident response.
- Availability and performance.
- Technical documentation.

The example architecture assigns five services to five accountable teams.

| Service | Bounded context | Owner | Database |
|---|---|---|---|
| customer-service | Customer Management | Customer Platform | customer_db |
| order-service | Order Management | Commerce Team | order_db |
| inventory-service | Inventory Management | Supply Chain Team | inventory_db |
| payment-service | Payment Processing | Financial Platform | payment_db |
| notification-service | Customer Communication | Communication Team | notification_db |

A team owning a service should have sufficient authority to change and operate it without obtaining routine permission from every team consuming its functionality.

This is a form of organisational ownership, not merely administrative assignment.

## 4. Database-per-Service Pattern

Database-per-service means that each microservice owns its persistent business data.

The ownership relationship is:

    Customer Service -> customer_db
    Order Service -> order_db
    Inventory Service -> inventory_db
    Payment Service -> payment_db
    Notification Service -> notification_db

The pattern prevents other services from directly modifying another service's authoritative business records.

For example, Order Service must not directly update customer records in customer_db.

Instead, it can:

1. Request customer information through Customer Service.
2. Receive a response through an API.
3. Store an appropriate local reference or snapshot when required.
4. Maintain its own order records independently.

### 4.1 Data ownership versus data access

Data ownership and data access are different concepts.

A service may have permission to retrieve information from another service without owning that information.

| Operation | Interpretation |
|---|---|
| Read through an approved API | Controlled consumption |
| Subscribe to a domain event | Asynchronous data consumption |
| Maintain a local read model | Local representation |
| Directly update another service's tables | Violation of ownership |
| Modify another service's schema | Violation of ownership |

### 4.2 Benefits

- Independent schema evolution.
- Reduced coordination between teams.
- Clear data accountability.
- Better security boundaries.
- Independent scaling.
- Reduced coupling between deployments.

### 4.3 Trade-offs

Database-per-service introduces additional complexity:

- Cross-service queries require aggregation.
- Distributed transactions become difficult.
- Data duplication may occur.
- Eventual consistency must be managed.
- Reporting may require dedicated read models.
- Operational infrastructure becomes more complex.

The pattern does not require a separate physical database server for every service. Separate databases, schemas or database instances can be used according to isolation requirements, provided ownership and access controls are enforced.

Physical isolation is particularly important when security, compliance, performance or operational requirements demand it.

## 5. Service Communication and Dependencies

Microservices communicate through explicitly defined interfaces.

Two principal communication models are used.

### 5.1 Synchronous communication

Synchronous communication requires the consumer to obtain a response before completing the interaction.

HTTP REST APIs and gRPC are common examples.

Example:

    Order Service
         |
         | GET customer information
         v
    Customer Service
         |
         | Customer response
         v
    Order Service

Advantages:

- Immediate responses.
- Straightforward request-response semantics.
- Useful for validation and command operations.
- Explicit API contracts.

Limitations:

- Network latency.
- Runtime dependency on the provider.
- Timeout management.
- Cascading failures.
- Increased coupling when service calls are chained.

Synchronous communication should be used when an immediate response is genuinely necessary.

### 5.2 Asynchronous communication

Asynchronous communication allows services to exchange messages without requiring the consumer to process them immediately.

A message broker distributes events to interested services.

Example:

    Order Service
         |
         | OrderCreated
         v
    Message Broker
         |
         +-----------> Notification Service
         |
         +-----------> Analytics Service

Advantages:

- Reduced runtime coupling.
- Independent consumer processing.
- Better workload buffering.
- Improved resilience to temporary consumer outages.
- Support for event-driven workflows.

Limitations:

- Eventual consistency.
- Duplicate delivery.
- Message ordering challenges.
- Retry management.
- Dead-letter processing.
- More complex debugging.

An event should describe something that has already happened.

For example, `OrderCreated` communicates a completed business event rather than asking another service to create an order.

### 5.3 Dependency management

The example architecture establishes these dependencies:

| Consumer | Provider | Purpose | Communication |
|---|---|---|---|
| Order Service | Customer Service | Validate customer identity | Synchronous |
| Order Service | Inventory Service | Reserve inventory | Synchronous |
| Order Service | Payment Service | Authorize payment | Synchronous |
| Notification Service | Order Service | Receive order lifecycle events | Asynchronous |

A dependency graph helps identify tightly coupled services and circular relationships.

A directed edge from Consumer to Provider means that the consumer relies on the provider.

Circular dependencies should generally be rejected because they create difficult deployment, testing and failure-management conditions.

The implementations use graph traversal and topological sorting to identify dependency cycles and establish a valid dependency ordering.

The graph algorithms operate in O(V + E) time, where V represents the number of services and E represents the number of dependencies.

## 6. API Contracts and Interface Governance

An API contract defines how a consumer interacts with a provider.

It includes:

- Provider identity.
- Consumer identity.
- Endpoint.
- HTTP method.
- API version.
- Communication model.
- Request and response expectations.

The examples register the contract:

`GET /api/v1/customers/{id}`

Customer Service provides the endpoint, while Order Service consumes it.

### 6.1 Contract stability

An API change can affect multiple consumers.

Backward-compatible changes generally include:

- Adding optional response fields.
- Adding new independent endpoints.
- Introducing optional request parameters.

Potentially breaking changes include:

- Removing response fields.
- Changing field types.
- Changing endpoint semantics.
- Making previously optional fields mandatory.
- Changing error-response behavior.

API versioning helps manage compatibility, but version numbers alone do not guarantee compatibility.

Contract testing should verify that providers continue to satisfy consumer expectations.

## 7. Event-Driven Architecture and Transactional Outbox

Event-driven communication allows services to react to business events.

The example uses `OrderCreated`.

Its payload contains:

| Field | Meaning |
|---|---|
| event_id | Unique event identifier |
| event_type | Event classification |
| source | Publishing service |
| order_id | Order reference |
| customer_id | Customer reference |
| amount | Order amount |
| created_at | Event creation timestamp |

### 7.1 Transactional outbox

A major reliability problem occurs when a service commits its business transaction but fails to publish the corresponding event.

For example:

1. Order Service saves an order.
2. The database transaction commits.
3. Message broker communication fails.
4. Notification Service never receives the event.

The transactional outbox pattern addresses this dual-write problem.

The originating service stores the business change and its corresponding event in the same local database transaction.

    BEGIN TRANSACTION

        INSERT order_record

        INSERT outbox_event

    COMMIT

A separate dispatcher reads unpublished outbox records and publishes them to the message broker.

The dispatcher marks an event as published only after successful delivery to the broker.

A production implementation must also consider the failure window between successful broker publication and updating the outbox status. Such a failure can cause duplicate publication.

Consequently, consumers must support idempotent processing.

### 7.2 Idempotent consumption

An idempotent consumer produces the same effective result when an event is processed more than once.

The example implementations maintain a processed-event identifier.

The PostgreSQL implementation enforces uniqueness through:

`UNIQUE(event_id, consumer_service_id)`

This prevents duplicate consumption records for the same consumer and event.

For business operations, deduplication and the actual business-state change should occur in one database transaction.

A unique event identifier alone does not guarantee exactly-once execution of external side effects.

## 8. Distributed Transactions and Business Workflows

A microservices application cannot generally depend on one traditional database transaction spanning all service databases.

Consider order processing:

    Order Requested
          |
          v
    Customer Validation
          |
          v
    Inventory Reservation
          |
          v
    Payment Authorization
          |
          v
    Order Confirmation
          |
          v
    Notification

A failure at any stage requires a defined recovery mechanism.

The Saga pattern coordinates a sequence of local transactions and compensating actions.

Example:

| Operation | Failure or compensation |
|---|---|
| Create order | Cancel order |
| Reserve inventory | Release reservation |
| Authorize payment | Void or refund payment |
| Confirm order | Execute cancellation workflow when permitted |

Two Saga coordination approaches exist.

**Orchestration:** A coordinator manages the sequence and communicates with participating services.

**Choreography:** Services react to events and independently trigger subsequent operations.

Orchestration provides central workflow visibility. Choreography reduces dependence on a central coordinator but can become difficult to understand when many services participate.

Compensation is a new business operation, not necessarily a reversal of the original operation. A payment refund, for example, creates a new financial transaction.

## 9. Resilience and Failure Management

Independent deployment does not automatically provide fault isolation.

A failing dependency can still affect multiple services.

### 9.1 Circuit breaker

The circuit breaker prevents repeated calls to an unavailable provider.

It has three states:

| State | Behaviour |
|---|---|
| CLOSED | Requests are permitted |
| OPEN | Requests are rejected temporarily |
| HALF_OPEN | Limited recovery testing is permitted |

When the configured failure threshold is reached, the circuit opens.

After a recovery interval, a limited request tests whether the provider has recovered.

A production circuit breaker should also account for request timeouts, concurrent calls and separate failure categories.

### 9.2 Additional resilience mechanisms

| Mechanism | Purpose |
|---|---|
| Timeout | Prevent indefinite waiting |
| Retry | Recover from temporary failures |
| Exponential backoff | Reduce repeated request pressure |
| Jitter | Avoid synchronized retry bursts |
| Bulkhead | Isolate resource consumption |
| Rate limiting | Control incoming request volume |
| Dead-letter queue | Preserve messages that cannot be processed |
| Health checks | Identify service availability |
| Distributed tracing | Follow requests across service boundaries |

Retries should not be applied indiscriminately to non-idempotent operations.

## 10. Python Implementation

The Python implementation models and simulates the architecture through domain classes and registries.

### Main components

| Component | Responsibility |
|---|---|
| `Service` | Represents a microservice |
| `ServiceRegistry` | Maintains service definitions and dependencies |
| `DataOwnershipRegistry` | Enforces table ownership |
| `ContractRegistry` | Validates API contracts |
| `EventBus` | Distributes events |
| `TransactionalOutbox` | Records events before publication |
| `ArchitectureValidator` | Evaluates architecture conditions |

### Important mechanisms

The service registry uses dictionaries for efficient service lookup.

A set stores dependencies and prevents duplicate dependency entries.

Dependency-cycle detection uses depth-first search.

Topological sorting uses a queue and indegree tracking.

The database ownership model rejects unauthorized cross-service table access.

The event bus records successfully processed consumer-event combinations to prevent duplicate execution.

The outbox simulation tracks pending, published and failed events.

The script also demonstrates architecture validation, invalid ownership requests and circular dependency rejection.

### Execution

Save as `microservices_architecture.py`.

Run:

`python microservices_architecture.py`

The script requires Python 3.10 or later and has no external dependencies.

## 11. JavaScript Implementation

The JavaScript implementation focuses on event-driven execution and runtime policy enforcement.

### Main components

| Component | Responsibility |
|---|---|
| `Microservice` | Models service metadata |
| `ArchitectureGraph` | Maintains service dependencies |
| `DataOwnershipPolicy` | Controls database ownership |
| `ContractManager` | Registers API contracts |
| `MessageBroker` | Distributes events |
| `EventConsumer` | Processes events asynchronously |
| `Outbox` | Manages pending event publication |
| `CircuitBreaker` | Controls requests to failing dependencies |
| `ArchitecturePolicyEngine` | Evaluates architecture rules |

The implementation uses:

- `Map` for service and contract registries.
- `Set` for dependencies and idempotency.
- Private class fields for encapsulation.
- `EventEmitter` for event distribution.
- Promises and asynchronous handlers for event processing.
- `structuredClone` for event payload isolation.
- Assertions for executable validation.

The circuit breaker uses failure thresholds and recovery intervals.

The outbox simulation demonstrates publication state transitions. A production outbox requires durable storage and atomic persistence with the business transaction.

### Execution

Save as `microservices_architecture.js`.

Run:

`node microservices_architecture.js`

The implementation requires Node.js 18 or later.

## 12. C++17 Implementation

The C++ implementation provides a strongly typed architecture model.

### Main components

| Component | Responsibility |
|---|---|
| `Service` | Represents service ownership and capabilities |
| `ServiceRegistry` | Maintains the dependency graph |
| `DatabaseOwnership` | Validates database access |
| `ContractRegistry` | Validates interface contracts |
| `EventConsumer` | Processes and deduplicates events |
| `EventBroker` | Distributes events |
| `Outbox` | Stores pending event records |
| `ArchitecturePolicy` | Evaluates architecture violations |

The implementation uses:

- `struct` for domain records.
- `enum class` for controlled states.
- `map` for deterministic registries.
- `unordered_map` for efficient ownership lookup.
- `set` for unique dependencies.
- `unordered_set` for event deduplication.
- `vector` for ordered collections.
- `queue` for topological sorting.
- `function` for event-handler callbacks.

The dependency registry rejects cyclic relationships before accepting a new dependency.

The event consumer executes its handler before marking the event as processed. This prevents a failed handler from being incorrectly recorded as successful.

### Compilation

Save as `microservices_architecture.cpp`.

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic microservices_architecture.cpp -o microservices_architecture`

Run:

`./microservices_architecture`

The program uses only the C++17 standard library.

## 13. Java 17 Implementation

The Java implementation models an enterprise architecture governance environment.

### Main components

| Component | Responsibility |
|---|---|
| `Microservice` | Service identity, context and ownership |
| `Capability` | Business capability definition |
| `ServiceRegistry` | Dependency management |
| `DataOwnershipPolicy` | Database ownership enforcement |
| `ContractRegistry` | API contract governance |
| `EventEnvelope` | Immutable event representation |
| `EventConsumer` | Idempotent event processing |
| `EventBus` | Event distribution |
| `Outbox` | Event publication state management |
| `CircuitBreaker` | Dependency failure isolation |
| `ArchitecturePolicy` | Architecture rule evaluation |

Java records provide immutable representations for capabilities, API contracts and events.

Collections provide explicit control over service registration and dependency management.

The service registry validates dependencies through graph traversal.

The circuit breaker demonstrates a CLOSED, OPEN and HALF_OPEN state model. Its implementation is intentionally simplified and does not provide concurrent production-grade request coordination.

The enterprise model separates service registration, ownership policies, contract management and event handling into independent components.

### Compilation

Save as `MicroservicesArchitecture.java`.

Compile:

`javac MicroservicesArchitecture.java`

Run:

`java MicroservicesArchitecture`

The implementation requires Java 17 and has no third-party dependencies.

## 14. PostgreSQL Implementation

The PostgreSQL implementation provides a relational control-plane model for architecture governance.

It is designed to track ownership and relationships between services rather than store all microservices business data in one shared database.

### 14.1 Relational entities

| Table | Purpose |
|---|---|
| `teams` | Organisational ownership |
| `business_capabilities` | Business capability definitions |
| `microservices` | Service registry |
| `service_capabilities` | Capability ownership |
| `service_dependencies` | Consumer-provider relationships |
| `database_resources` | Database resource ownership |
| `api_contracts` | API interface definitions |
| `domain_events` | Event publication records |
| `event_consumption` | Consumer idempotency |
| `architecture_policies` | Governance requirements |
| `service_policy_exemptions` | Approved policy exceptions |
| `service_health_checks` | Operational health records |

### 14.2 Referential integrity

Primary keys uniquely identify records.

Foreign keys enforce valid relationships between services, teams, capabilities and events.

Unique constraints prevent:

- Duplicate service names.
- Multiple owners for one business capability.
- Duplicate service dependencies.
- Duplicate resource names within a service.
- Duplicate API contract definitions.
- Duplicate consumption records for the same event and consumer.

Check constraints validate service names, API versions, communication types, event payloads and response times.

### 14.3 Triggers and functions

The dependency-validation trigger uses a recursive CTE to reject circular dependencies.

The API contract trigger verifies that a consumer has declared its provider dependency.

The database ownership trigger verifies that the assigned service exists.

The `consume_domain_event` function uses `ON CONFLICT DO NOTHING` to implement database-level event-consumption idempotency.

The `record_domain_event` function inserts a domain event.

The `mark_event_published` procedure changes the publication state of an event.

### 14.4 Views and reporting

The implementation provides:

- `service_ownership_report`
- `service_dependency_report`
- `architecture_violations`
- `architecture_summary`

These views support service ownership audits, dependency analysis, policy evaluation and operational reporting.

The recursive dependency query examines downstream relationships.

The eligibility function determines whether a service satisfies the defined architecture conditions.

### Execution

Save as `microservices_architecture.sql`.

Execute using PostgreSQL:

`psql -U postgres -d your_database -f microservices_architecture.sql`

The script requires PostgreSQL 15 or later.

It creates an `architecture` schema and uses a transaction for its sample setup.

The failure demonstrations use nested PL/pgSQL exception blocks so that expected validation failures do not invalidate the complete setup transaction.

## 15. Distinguishing Architectural Concepts

Several concepts are closely related but must remain separate.

| Concept | Meaning |
|---|---|
| Decomposition | Dividing a system into business-oriented services |
| Bounded context | Defining the boundary of a domain model |
| Business capability | Describing an organisational business activity |
| Service ownership | Assigning implementation and operational responsibility |
| Data ownership | Establishing authority over business records |
| API contract | Defining an interaction between services |
| Dependency | Expressing reliance on another service |
| Event | Representing a business occurrence |
| Outbox | Persisting events alongside business changes |
| Saga | Coordinating distributed business transactions |
| Circuit breaker | Preventing repeated calls to failing dependencies |
| Architecture governance | Enforcing system-wide architectural rules |

A service can consume another service's data without owning it.

A service can publish an event without knowing every consumer.

A team can own a service while other teams consume its APIs.

A bounded context can contain multiple internal components, and not every component needs to become an independent microservice.

## 16. Architecture Quality and Performance

A microservices architecture should be evaluated by its operational and organisational characteristics, not merely by the number of services.

Important indicators include:

| Indicator | What it measures |
|---|---|
| Service availability | Service operational reliability |
| API latency | Request-response performance |
| Error rate | Frequency of failed requests |
| Dependency count | Direct coupling |
| Event processing lag | Asynchronous processing delay |
| Event failure rate | Message-processing reliability |
| Deployment frequency | Delivery independence |
| Change failure rate | Deployment-related failures |
| Mean time to recovery | Incident recovery performance |
| Ownership coverage | Accountability completeness |

A high dependency count can indicate excessive coupling, but the count alone does not establish architectural quality.

Service boundaries should be reviewed when multiple services repeatedly change together, require frequent coordinated deployments or duplicate the same business rules.

Performance engineering should consider:

- Network communication overhead.
- Database connection pools.
- Message broker throughput.
- Serialization costs.
- API timeouts.
- Event batch sizes.
- Cache consistency.
- Database indexing.
- Concurrent request limits.
- Resource isolation.

The implementations use adjacency collections and hash-based registries to avoid repeatedly scanning unrelated service records.

For large architectures, graph analysis, contract validation and policy evaluation should be automated and executed incrementally where practical.

## 17. Security and Production Considerations

Service decomposition increases the number of interfaces and trust boundaries.

A production architecture should implement:

1. Strong service identity and authentication.
2. Authorization for every protected operation.
3. Separate database credentials for each service.
4. Encryption in transit and at rest.
5. Secure secret management.
6. Input validation at service boundaries.
7. API rate limiting.
8. Audit logging.
9. Sensitive-event payload protection.
10. Network segmentation.
11. Dependency vulnerability management.
12. Distributed tracing with appropriate data protection.

Database ownership should be enforced through actual database permissions, not merely application-level validation.

A service should not receive unrestricted access to another service's database.

Production event processing must also address:

- Durable event persistence.
- Broker acknowledgements.
- Duplicate delivery.
- Retry limits.
- Dead-letter queues.
- Event ordering.
- Schema compatibility.
- Replay procedures.
- Consumer recovery.

The sample implementations model important architectural mechanisms but do not replace production infrastructure such as a durable message broker, distributed tracing platform, container orchestration environment or dedicated identity system.

## 18. Architectural Limitations and Trade-offs

Microservices are not automatically preferable to a modular monolith.

A modular monolith can be more appropriate when:

- Business boundaries are not yet understood.
- The development team is small.
- Deployment independence is unnecessary.
- Cross-module transactions dominate the application.
- Operational infrastructure is limited.
- The application has low scaling requirements.

A distributed architecture introduces network failures, partial failures, asynchronous consistency, operational overhead and more complex testing.

Service decomposition should therefore be justified by genuine business, organisational, scalability or reliability requirements.

The objective is to create independently manageable business capabilities with clear ownership and controlled interaction, rather than to maximise the number of independently deployed applications.
