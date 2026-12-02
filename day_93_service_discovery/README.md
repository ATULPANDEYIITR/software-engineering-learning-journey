# Dynamic Service Discovery and Registry Management

## 1. Project Overview

This project implements a dynamic service discovery system for distributed applications.

Service discovery enables applications to locate service instances without depending on fixed IP addresses, hardcoded hostnames, or manually maintained endpoint configurations.

In a distributed environment, services are frequently deployed, restarted, scaled, migrated, or replaced. Their network endpoints can change during normal operation.

A service discovery mechanism maintains information about available service instances and provides a method for clients to resolve a logical service name into a usable network endpoint.

The implementations demonstrate registry-based discovery, dynamic registration, heartbeat monitoring, health evaluation, lease expiration, metadata filtering, load distribution, and graceful deregistration.

## 2. Fundamental Concepts

### 2.1 Service

A service is a logical application capability identified by a stable name.

Examples include:

- `payment-service`
- `inventory-service`
- `notification-service`
- `authentication-service`

A logical service name does not identify one particular machine. It represents a capability that can be provided by several running instances.

### 2.2 Service Instance

A service instance is one running deployment of a logical service.

An instance contains:

| Attribute | Purpose |
|---|---|
| Instance ID | Unique instance identifier |
| Service name | Logical service identity |
| Host | Network hostname or IP address |
| Port | Listening network port |
| Version | Deployed service version |
| Status | Current health and availability state |
| TTL | Maximum permitted heartbeat interval |
| Weight | Relative traffic distribution capacity |
| Metadata | Region, environment, and deployment attributes |

For example, two instances can provide the same payment service:

| Instance | Endpoint | Version | Weight |
|---|---|---|---:|
| Payment A | 10.0.0.10:8080 | v1 | 3 |
| Payment B | 10.0.0.11:8080 | v1 | 1 |

The logical service remains unchanged even when its underlying instances change.

### 2.3 Service Registry

A service registry stores the current information required to identify and discover service instances.

It maintains relationships between:

- Logical services
- Service versions
- Running instances
- Network endpoints
- Health states
- Registration leases
- Metadata attributes

The registry acts as a shared source of service location information.

A registry must distinguish between an instance being registered and an instance being eligible for traffic. Registration establishes identity and location. Health and lease evaluation determine availability.

### 2.4 Service Discovery

Service discovery is the process of resolving a logical service name into one or more available endpoints.

For example:

`payment-service` → `10.0.0.10:8080`

A discovery request can include additional restrictions:

- Required service version
- Deployment environment
- Geographic region
- Availability state

The implementations return only instances satisfying the specified conditions.

## 3. Service Discovery Architecture

The project uses a registry-based architecture.

### Components

**Service Provider**

The application or process that provides a network service. It registers its endpoint and periodically sends heartbeats.

**Service Registry**

Stores service identities, versions, endpoint information, health states, and metadata.

**Service Consumer**

Requests endpoint information before communicating with a service provider.

**Health Monitor**

Evaluates whether registered instances remain healthy and continue renewing their leases.

**Load Distribution Mechanism**

Selects an eligible instance from the discovered endpoint collection.

### Architecture Diagram

    +----------------------+
    |   Service Provider   |
    |   Payment Service    |
    +----------+-----------+
               |
               | Register
               | Heartbeat
               v
    +----------------------+
    |    Service Registry  |
    |                      |
    | Service Information  |
    | Instance Information |
    | Health and TTL        |
    | Metadata              |
    +----------+-----------+
               |
               | Discovery Query
               v
    +----------------------+
    |   Service Consumer   |
    |                      |
    | Endpoint Resolution  |
    | Load Distribution    |
    +----------+-----------+
               |
               | Network Request
               v
    +----------------------+
    |  Selected Instance   |
    +----------------------+

## 4. Registration and Dynamic Discovery

Registration makes a service instance discoverable.

The registration workflow is:

1. A service starts.
2. It identifies its logical service name.
3. It supplies its hostname and listening port.
4. It specifies its version and metadata.
5. The registry validates the registration.
6. A unique instance identifier is assigned or verified.
7. The instance is stored.
8. The instance becomes eligible for discovery after its health state permits it.

Dynamic registration is particularly important in environments where application instances are created and destroyed automatically.

Examples include container orchestration, virtual machine deployments, distributed application platforms, and cloud-native systems.

The registry must reject invalid endpoints, duplicate identities, invalid ports, and unacceptable lease configurations.

### Registration Versus Discovery

| Registration | Discovery |
|---|---|
| Publishes an instance | Locates an instance |
| Usually initiated by providers | Usually initiated by consumers |
| Adds or updates registry information | Reads eligible registry information |
| Establishes service identity and location | Resolves service identity into endpoints |

These operations serve different purposes and should not be treated as interchangeable.

## 5. Health Checks and Heartbeats

A registered service can become unavailable without notifying the registry.

Possible causes include:

- Process termination
- Machine failure
- Network partition
- Application deadlock
- Container restart
- Infrastructure failure

A heartbeat is a periodic message indicating that an instance is still operating.

The registry records the time of the most recent heartbeat.

The implementations use the following expiration condition:

`Current Time - Last Heartbeat > TTL`

When the condition becomes true, the instance is considered to have an expired registration lease.

### Health States

| State | Meaning | Discovery eligible |
|---|---|---|
| STARTING | Initial startup | No |
| HEALTHY | Operational and eligible | Yes |
| UNHEALTHY | Failed health evaluation | No |
| DRAINING | Preparing for shutdown | No |
| EXPIRED | Registration lease expired | No |

A heartbeat and a health check are different mechanisms.

A heartbeat indicates that the instance can communicate with the registry. A health check evaluates whether the application should receive traffic.

An application can successfully send heartbeats while being unable to process business requests.

Production systems should use meaningful application-level health checks rather than treating successful heartbeat delivery as proof of complete application health.

## 6. TTL-Based Lease Management

TTL means Time To Live.

A registration lease specifies how long an instance can remain registered without renewing its heartbeat.

For example:

- Heartbeat interval: 10 seconds
- Registration TTL: 30 seconds
- Expiration condition: More than 30 seconds without a heartbeat

The TTL must be longer than the expected heartbeat interval.

A very short TTL can incorrectly remove instances during temporary network delays. An excessively long TTL delays the removal of genuinely unavailable instances.

### Expiration Workflow

    Instance Registered
           |
           v
    Heartbeat Received
           |
           v
    Update Last Heartbeat
           |
           v
    Wait for Next Heartbeat
           |
           v
    Lease Expired?
       /       \
     No         Yes
     |           |
     v           v
   Retain      Remove
   Instance    Instance
     |
     v
   Continue

The Python and JavaScript implementations use monotonic or elapsed-time-safe process clocks for lease comparisons.

The C++ implementation uses `std::chrono::steady_clock`.

The PostgreSQL implementation uses timestamps and database-side expiration calculations.

These choices prevent application wall-clock adjustments from affecting in-process elapsed-time calculations. Distributed deployments still require careful clock management when comparing timestamps across independent machines.

## 7. Service Metadata and Versioning

Metadata describes additional properties of an instance.

Example:

| Key | Value |
|---|---|
| region | asia |
| environment | production |
| deployment | blue |
| zone | zone-a |

A consumer can request instances matching a particular environment or geographic region.

For example:

`payment-service + v1 + production`

This prevents a production consumer from accidentally selecting a staging endpoint.

### Version-Based Discovery

Versioning allows multiple service releases to operate simultaneously.

Consider:

- Payment service v1
- Payment service v2

Both versions can be registered under the same logical service name.

Consumers can select a compatible version without knowing the underlying host addresses.

This is useful for rolling deployments, canary releases, backward compatibility, and gradual migration.

Metadata is discovery information, not an authorization mechanism. A production environment must separately enforce network access, identity, and service-to-service permissions.

## 8. Load Distribution

Discovery can return several healthy instances. A selection strategy determines which endpoint a consumer uses.

The implementations provide two strategies.

### 8.1 Round-Robin Selection

Round-robin distributes requests sequentially across eligible instances.

For three instances:

    Request 1 -> Instance A
    Request 2 -> Instance B
    Request 3 -> Instance C
    Request 4 -> Instance A
    Request 5 -> Instance B

The selection index advances with each request.

If an instance becomes unhealthy or is deregistered, it is removed from the candidate collection.

For a candidate list of n instances, endpoint selection is O(1) after candidate collection. Building and filtering the candidate collection is O(n).

Round-robin is appropriate when instances have approximately equal capacity.

### 8.2 Weighted Random Selection

Weighted selection assigns each instance a relative capacity weight.

Example:

| Instance | Weight | Relative selection probability |
|---|---:|---:|
| A | 3 | 75% |
| B | 1 | 25% |

The probability is:

\[
P(i)=\frac{w_i}{\sum_{j=1}^{n}w_j}
\]

Where:

- \(P(i)\) is the selection probability of instance i.
- \(w_i\) is its configured weight.
- \(n\) is the number of eligible instances.

Weighted selection is useful when instances have different processing capacities.

It does not guarantee an exact distribution over a small number of requests. Its observed distribution approaches the configured probabilities over a sufficiently large number of independent selections.

Neither strategy replaces a complete load balancer. Production systems may also require latency-aware routing, connection limits, circuit breakers, retry policies, and request-level health evaluation.

## 9. Graceful Deregistration and Draining

Deregistration removes an instance from the registry.

Graceful draining is a separate operation that prepares an instance for shutdown.

A typical shutdown sequence is:

1. Change the instance state to DRAINING.
2. Stop selecting it for new requests.
3. Allow existing requests to complete.
4. Terminate the service.
5. Deregister the instance.

The distinction is important because immediately deleting an instance can interrupt requests that are still being processed.

The implementations prevent draining instances from being selected for new discovery requests.

A production implementation should coordinate draining with the service's connection manager and deployment orchestrator.

## 10. Python Implementation

The Python implementation provides a thread-safe in-memory registry.

### Main Components

| Component | Responsibility |
|---|---|
| ServiceInstance | Represents one registered endpoint |
| ServiceRegistry | Maintains service and instance information |
| DiscoveryClient | Resolves service names into endpoints |
| ServiceStatus | Defines instance states |
| DiscoveryError | Base error type |
| Registry inventory | Reports registered instance states |

### Important Mechanisms

**Dataclasses**

`ServiceInstance` uses a dataclass to organize endpoint attributes and registration state.

**Dictionaries**

Nested dictionaries provide efficient service and instance lookup.

The structure is:

`service_name -> instance_id -> ServiceInstance`

**RLock**

A reentrant lock protects registry updates and discovery operations.

A reentrant lock is appropriate because expiration processing invokes other registry operations while holding the registry lock.

**Sets and Lists**

The registry maintains structured event information and candidate collections.

**Assertions**

The automated tests verify registration, health transitions, draining, discovery, and deregistration.

### Execution

Run the file using:

`python service_discovery.py`

The program executes automated assertions and then runs the demonstration.

The implementation is an in-memory model. Its state is lost when the process terminates.

## 11. JavaScript Implementation

The JavaScript implementation adopts an event-driven architecture using Node.js.

### Main Components

| Component | Responsibility |
|---|---|
| ServiceRegistry | Manages dynamic service registration |
| RegistryMonitor | Periodically checks expired instances |
| EventEmitter | Publishes registry events |
| DiscoveryClient behavior | Resolves eligible endpoints |
| validateInstance | Enforces registration constraints |

### Event-Driven Architecture

The registry emits events when significant state changes occur.

Examples:

- REGISTERED
- HEARTBEAT
- HEALTH_CHANGED
- DRAINING
- DEREGISTERED

Event subscribers can use these notifications for monitoring, logging, metrics, and cache invalidation.

### JavaScript-Specific Decisions

**Map**

The implementation uses `Map` for explicit service and instance indexing.

**Private Class Fields**

Private fields protect registry internals from direct external modification.

**EventEmitter**

The event system separates registry state management from monitoring behavior.

**Promises**

The asynchronous discovery method demonstrates nonblocking integration with an event-driven application.

**Periodic Maintenance**

The monitor performs lease cleanup without requiring every consumer to initiate expiration checks.

### Execution

Run using:

`node service_discovery.js`

The implementation uses Node.js built-in modules and requires no npm packages.

## 12. C++17 Implementation

The C++ implementation emphasizes explicit domain modeling, resource management, and synchronized state access.

### Main Components

| Component | Responsibility |
|---|---|
| ServiceInstance | Stores endpoint and registration information |
| DiscoveryFilter | Represents discovery conditions |
| ServiceRegistry | Implements registry operations |
| HealthStatus | Defines lifecycle states |
| Service selection | Performs endpoint resolution |

### C++17 Design Decisions

**STL Containers**

`unordered_map` provides average O(1) service and instance lookup.

`map` provides ordered metadata storage.

`vector` holds discovered candidates.

**RAII and Mutex Management**

`std::lock_guard` automatically releases locks when execution leaves the protected scope, including exceptional paths.

**Chrono**

`std::chrono::steady_clock` measures heartbeat expiration using monotonic elapsed time.

**Random Distribution**

`std::discrete_distribution` performs weighted endpoint selection.

**Value Semantics**

Discovered instances are returned as value copies, avoiding references that could become invalid after registry modifications.

### Complexity

| Operation | Complexity |
|---|---|
| Instance lookup | Average O(1) |
| Registration | Average O(1) |
| Deregistration | Average O(1) |
| Discovery | O(n) |
| Round-robin candidate selection | O(n log n) including sorting |
| Weighted selection | O(n) |
| Expiration cleanup | O(n) |

The sorting step in round-robin provides deterministic candidate ordering at an additional computational cost.

### Compilation

Compile with:

`g++ -std=c++17 -O2 -pthread service_discovery.cpp -o service_discovery`

Run with:

`./service_discovery`

## 13. Java 17 Implementation

The Java implementation models service discovery as an enterprise-oriented domain service.

It separates registration requests, service instances, discovery policies, and registry operations.

### Domain Types

**RegistrationRequest**

An immutable record containing validated registration information.

**ServiceInstance**

Represents the runtime state of a registered endpoint.

**DiscoveryPolicy**

Defines the version, metadata, and selection strategy required by a consumer.

**ServiceRegistry**

Coordinates registration, health transitions, expiration, discovery, and deregistration.

**DiscoveryClient**

Provides a service-consumer interface for endpoint resolution.

### Enterprise Design Decisions

**Records**

Java records provide concise immutable registration and discovery policy structures.

**Enums**

Enums prevent invalid textual representations of lifecycle and selection states.

**ConcurrentHashMap**

Concurrent maps provide thread-safe access to individual registry mappings.

**ReentrantReadWriteLock**

The registry uses read locks for discovery and write locks for registration and removal.

**Custom Exceptions**

Distinct exceptions communicate missing instances, invalid registrations, and unavailable services.

**Streams**

Streams filter, sort, and aggregate discovered instances.

### Execution

Compile:

`javac ServiceDiscovery.java`

Run:

`java ServiceDiscovery`

Java 17 is required because the implementation uses records and modern collection APIs.

## 14. PostgreSQL Implementation

The PostgreSQL implementation persists registry information in relational tables.

Unlike the in-memory implementations, it supports database-backed registry state and transactional operations.

### Relational Data Model

| Table | Purpose |
|---|---|
| services | Logical service definitions |
| service_versions | Supported service releases |
| service_instances | Registered endpoints |
| instance_metadata | Instance attributes |
| registry_events | Audit history |
| discovery_counters | Round-robin state |

### Entity Relationships

    services
       |
       +---- service_versions
       |
       +---- service_instances
                  |
                  +---- instance_metadata
                  |
                  +---- registry_events

    services
       |
       +---- discovery_counters

### Integrity Constraints

The schema enforces:

- Unique logical service names
- Unique service-version combinations
- Valid network ports
- Positive instance weights
- Valid heartbeat TTL values
- Valid service and version references
- Unique instance endpoints within a service
- Unique metadata keys per instance

The database also uses an audit trigger to capture important registration and lifecycle events.

### Registration Function

`register_instance()` validates incoming registration data and performs the following operations:

1. Resolves the logical service.
2. Verifies the service is active.
3. Resolves the requested version.
4. Verifies the version is active.
5. Inserts the instance.
6. Stores its metadata.
7. Initializes discovery counter information.
8. Returns the generated instance identifier.

The function runs within the calling transaction.

### Discovery Function

`discover_instances()` retrieves healthy instances matching:

- Logical service name
- Optional version
- Optional metadata conditions

The function returns endpoint information rather than exposing database implementation details to consumers.

### Database Load Distribution

`resolve_round_robin()` uses a persistent counter.

An atomic counter update serializes selection-state changes for a particular service.

`resolve_weighted()` selects an endpoint using cumulative instance weights.

### Concurrent Expiration Processing

`cleanup_expired_instances()` uses `FOR UPDATE SKIP LOCKED`.

This allows multiple cleanup workers to process different eligible rows without unnecessarily waiting on rows already locked by another worker.

### Reporting

The database provides two views:

- `service_registry_view`
- `service_health_report`

They expose operational information for endpoint monitoring and registry reporting.

### Execution

Execute the SQL file using PostgreSQL `psql`:

`psql -U postgres -d postgres -f service_discovery.sql`

The script creates the `service_discovery` schema and its demonstration data.

It uses `gen_random_uuid()` for UUID generation, which is available in supported modern PostgreSQL installations.

The script intentionally recreates its project schema, so existing objects in `service_discovery` are dropped.

## 15. Service Discovery Patterns

Service discovery can be implemented through different architectural patterns.

### Client-Side Discovery

In client-side discovery, the consumer queries the registry and selects a service instance.

Workflow:

    Consumer
       |
       v
    Registry
       |
       v
    Instance List
       |
       v
    Consumer Selects Endpoint
       |
       v
    Provider

The Python, C++, and Java implementations demonstrate this model.

Advantages:

- Direct endpoint selection
- Flexible load-distribution strategies
- No mandatory intermediate routing component

Limitations:

- Consumers must understand discovery behavior.
- Registry integration is required in client applications.
- Each consumer must handle endpoint changes and failure conditions.

### Server-Side Discovery

In server-side discovery, consumers communicate with a load balancer or routing gateway.

The intermediary resolves service names and selects an appropriate instance.

Workflow:

    Consumer
       |
       v
    Load Balancer
       |
       v
    Service Registry
       |
       v
    Selected Provider

Advantages:

- Centralized routing
- Simpler consumer implementation
- Centralized traffic-management policies

Limitations:

- Additional routing infrastructure
- Potential bottlenecks
- Additional operational dependencies

### DNS-Based Discovery

DNS-based discovery publishes service endpoints through DNS records.

Consumers resolve a logical hostname into one or more addresses.

DNS-based discovery benefits from existing networking infrastructure, but caching and TTL behavior affect how quickly endpoint changes become visible.

DNS discovery is not identical to a dynamic application registry. It has different consistency, update, and health-management characteristics.

## 16. Registry Consistency and Failure Handling

A service registry is a critical infrastructure component.

Incorrect registry information can cause consumers to connect to unavailable endpoints.

### Important Failure Scenarios

| Failure | Potential consequence | Control |
|---|---|---|
| Provider crashes | Stale registration | TTL expiration |
| Network partition | Missing heartbeat | Lease-based cleanup |
| Duplicate registration | Conflicting endpoint state | Unique constraints |
| Incorrect metadata | Wrong instance selection | Validation |
| Health check failure | Requests reach unhealthy instance | Health-state filtering |
| Registry outage | Discovery requests fail | Replication and caching |
| Consumer cache becomes stale | Old endpoint selection | Cache invalidation and TTL |
| Shutdown without draining | Interrupted requests | Graceful deregistration |

### Registry Availability

The in-memory implementations demonstrate registry behavior within a single process.

They do not provide distributed replication or fault-tolerant persistence.

A production registry may require:

- Replicated registry nodes
- Durable state storage
- Leader election or consensus where required
- Client-side caching
- Registration authentication
- Secure transport
- Registry recovery
- Operational monitoring

### Consistency Trade-offs

A registry must balance availability, freshness, and consistency.

For example, during a network partition, a consumer may continue using a previously cached endpoint even though the provider is no longer reachable.

A short cache TTL improves endpoint freshness but increases registry traffic.

A long cache TTL reduces registry requests but increases the possibility of stale endpoint selection.

Service discovery therefore requires an explicit consistency and failure-handling strategy.

## 17. Security Considerations

Service registration should not be open to arbitrary clients.

An attacker who can register an endpoint under a trusted service name could redirect application traffic to an unauthorized host.

Important controls include:

- Mutual TLS for service-to-service authentication
- Authentication of registration requests
- Authorization based on service identity
- Restricted registration permissions
- Network segmentation
- Endpoint validation
- Secure metadata handling
- Audit logging
- Rate limiting
- Protection against registration replay
- Encryption of registry communications

Metadata must not contain credentials, passwords, API keys, or other secrets.

The implementations provide domain validation and registry state management, but they do not implement production-grade authentication, authorization, or encrypted network communication.

These controls must be integrated into the actual deployment environment.

## 18. Performance Considerations

Service discovery introduces additional operations into distributed application communication.

Performance depends on:

- Number of registered services
- Number of instances per service
- Discovery frequency
- Registry query latency
- Metadata complexity
- Heartbeat frequency
- Cleanup frequency
- Concurrent registration and discovery activity

### In-Memory Registry

The Python, JavaScript, C++, and Java implementations use indexed in-memory structures.

They avoid database access for every discovery request.

Their principal limitation is process-local state.

### Persistent Registry

PostgreSQL provides durable storage and relational integrity.

Indexes support common service, health, version, heartbeat, and metadata queries.

Database-backed discovery introduces query and transaction overhead, which can be reduced through caching and carefully selected query strategies.

### Caching

Consumers can cache discovered endpoints to reduce registry load.

A practical caching policy must account for:

- Cache expiration
- Instance deregistration
- Health changes
- Version changes
- Registry failures
- Maximum acceptable stale information

A cache should never be treated as a permanent source of endpoint truth.

## 19. Comparison of Implementations

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Registration | Yes | Yes | Yes | Yes | Yes |
| Deregistration | Yes | Yes | Yes | Yes | Yes |
| Heartbeats | Yes | Yes | Yes | Yes | Yes |
| Health management | Yes | Yes | Yes | Yes | Yes |
| TTL cleanup | Yes | Yes | Yes | Yes | Yes |
| Metadata filtering | Yes | Yes | Yes | Yes | Yes |
| Round-robin | Yes | Yes | Yes | Yes | Yes |
| Weighted selection | Yes | Yes | Yes | Yes | Yes |
| Graceful draining | Yes | Yes | Yes | Yes | Yes |
| Persistent storage | No | No | No | No | Yes |
| Event notifications | Logged events | EventEmitter | Console | Console | Audit trigger |
| Concurrency control | RLock | Event loop | Mutex | Read/write lock | Transactions |

## 20. Limitations and Practical Implications

The implementations are educational registry engines, not complete distributed service discovery platforms.

The following capabilities require additional infrastructure or integration:

1. Distributed registry replication.
2. Consensus-based coordination.
3. Network registration APIs.
4. Mutual TLS authentication.
5. Service identity and authorization.
6. Circuit breakers and retry policies.
7. Connection-aware load balancing.
8. Distributed cache invalidation.
9. Registry failover.
10. Production observability and alerting.

The JavaScript implementation uses a single-process event loop. Its in-memory maps are not a distributed coordination mechanism.

The C++ and Python implementations synchronize local registry access but do not synchronize independent application processes.

The Java implementation uses concurrent collections and read/write locking but still maintains process-local registry state.

The PostgreSQL implementation persists data and enforces relational integrity, but it does not independently provide a complete distributed consensus protocol or network discovery service.

A complete deployment must coordinate service registration, health monitoring, endpoint resolution, and network communication across its actual infrastructure.

## 21. Technical Learning Outcomes

The implementations demonstrate the following interconnected concepts:

| Area | Technical concept |
|---|---|
| Distributed systems | Dynamic endpoint resolution |
| Service architecture | Logical service identity |
| Data management | Registry and instance indexing |
| Networking | Hostnames, IP addresses, and ports |
| Reliability | Heartbeats and TTL leases |
| Application health | Healthy, unhealthy, and draining states |
| Algorithms | Round-robin and weighted selection |
| Data filtering | Version and metadata matching |
| Concurrency | Locks and atomic updates |
| Event-driven systems | Registry lifecycle events |
| Database engineering | Constraints, triggers, functions, and indexes |
| Transaction management | Atomic registration and cleanup |
| Security engineering | Registration validation and trust boundaries |
| Operations | Health reporting and graceful shutdown |

The central architectural distinction is that a service name identifies a logical capability, while a service instance identifies a particular running network endpoint. The registry connects these two concepts and maintains the information required for consumers to locate eligible instances as the distributed environment changes.
