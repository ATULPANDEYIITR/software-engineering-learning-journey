
# Distributed Caching: Cache Clusters, Invalidation and Consistency

## 1. Distributed Caching Architecture

Distributed caching stores frequently accessed data across multiple networked cache nodes. Applications access cached values instead of repeatedly querying an authoritative database.

A distributed cache provides:

- Reduced database query volume.
- Lower read latency.
- Horizontal capacity expansion.
- Shared data access across application instances.
- Controlled expiration and invalidation.
- Improved resilience against individual cache-node failures.

The reference architecture is:

Application
→ Distributed Cache Client
→ Cache Cluster
→ Cache Nodes
→ Authoritative Database

The database remains the source of truth. Cached entries are derived copies and must not be treated as independently authoritative.

## 2. Cache Clusters and Node Distribution

A cache cluster consists of multiple cache nodes operating as one logical caching service.

Each node maintains a local collection of key-value entries. The client determines which node should receive a particular key.

### Consistent hashing

Consistent hashing maps cache keys and cache nodes onto a logical hash ring.

Each physical node receives multiple virtual positions. A key is assigned to the first node encountered clockwise from its hash position.

The assignment process is:

1. Hash the cache key.
2. Locate its position on the ring.
3. Find the next node position.
4. Route the request to that node.
5. Use the same mapping for subsequent requests while cluster membership remains unchanged.

When a node is added or removed, only a portion of the key assignments normally changes.

This is preferable to simple modulo-based distribution when the cluster changes frequently.

The implementations use:

| Language | Ring representation |
|---|---|
| Python | Sorted positions and binary search |
| JavaScript | BigInt positions and binary search |
| C++17 | Ordered STL map |
| Java 17 | TreeMap |

The Python, JavaScript and Java implementations use SHA-256-derived positions. The C++ implementation uses FNV-1a for a lightweight deterministic demonstration.

Consistent hashing does not itself provide replication, fault tolerance or data consistency. Those mechanisms require separate implementation.

### Virtual nodes

Virtual nodes distribute a physical node's responsibility across several ring positions.

Increasing the number of virtual nodes can improve distribution balance, but it also increases ring memory consumption and node-management work.

A real deployment should monitor:

- Key distribution.
- Node memory utilization.
- Request throughput.
- Network latency.
- Hot keys.
- Rebalancing activity.

## 3. Cache Entries and Expiration

A cache entry contains:

| Field | Purpose |
|---|---|
| Key | Identifies the cached object |
| Value | Stores the cached data |
| Version | Identifies the data revision |
| Creation time | Records insertion time |
| Expiration time | Determines when the entry becomes invalid |

### Time to Live

Time to Live (TTL) defines how long an entry remains eligible for retrieval.

For example, an entry with a 60-second TTL becomes expired when its expiration timestamp is reached.

TTL limits the lifetime of outdated data, but it does not guarantee immediate consistency.

Two expiration strategies are common:

- Lazy expiration: Remove an entry when a read discovers that it has expired.
- Active expiration: Periodically scan or sample entries and remove expired records.

The Python, JavaScript, C++ and Java examples implement lazy expiration.

### Eviction

Expiration and eviction are different.

Expiration is based on time. Eviction removes entries because storage capacity is limited.

The implementations demonstrate bounded cache capacity with LRU-style eviction in Python, JavaScript and Java.

The C++ implementation uses expiration-time ordering as a lightweight capacity-removal policy. It is not a strict LRU implementation.

Production eviction strategies include:

- LRU: Least Recently Used.
- LFU: Least Frequently Used.
- FIFO: First In, First Out.
- TTL-based eviction.
- Size-aware eviction.

The appropriate strategy depends on access patterns, object sizes and memory constraints.

## 4. Cache Invalidation

Cache invalidation removes or marks cached entries as unusable after the authoritative data changes.

Consider a customer record:

- Initial database version: 1.
- Cached version: 1.
- Database update: version 2.
- Invalidation event: version 2.
- Cached version 1: removed or rejected.
- Next read: retrieves version 2 from the database.

### Write-through invalidation

The implementations follow this general sequence:

Database update
→ Increment version
→ Invalidate cached copies
→ Return updated value on subsequent reads

This is a cache-aside design with write-triggered invalidation.

The database is updated before invalidation. This avoids invalidating the cache before the authoritative write succeeds.

A failure can still occur between database commit and successful invalidation. That failure requires durable invalidation delivery or another recovery mechanism.

### Version-based invalidation

A version number prevents an older cache entry from replacing a newer entry.

For a key:

| Event | Version |
|---|---:|
| Initial insertion | 1 |
| First update | 2 |
| Second update | 3 |
| Third update | 4 |

A node rejects an incoming entry if its current version is greater than the incoming version.

Versioning helps identify stale entries and prevents certain out-of-order cache writes.

It does not independently prevent stale reads from an unavailable or partitioned node. The client must also compare versions against authoritative metadata or enforce an appropriate consistency protocol.

### Invalidation patterns

| Pattern | Mechanism | Main tradeoff |
|---|---|---|
| Cache-aside | Application reads and populates cache | Application manages invalidation |
| Write-through | Writes update cache and backing store | Higher write-path coordination |
| Write-behind | Cache acknowledges before delayed persistence | Risk of losing unpersisted data |
| Explicit invalidation | Update publishes a removal event | Delivery failures require recovery |
| TTL expiration | Entries expire automatically | Stale values may remain until expiry |

The examples primarily demonstrate cache-aside retrieval and explicit write-triggered invalidation.

## 5. Consistency Models

Consistency determines which versions of data different application instances can observe.

### Eventual consistency

Under eventual consistency, replicas may temporarily contain different versions.

After an update, invalidation events propagate to cache nodes. A failed node can retain stale data until it receives the invalidation or its entries expire.

Eventual consistency provides operational flexibility but requires careful handling of stale reads.

### Strong consistency

Strong consistency aims to ensure that successful operations observe the latest committed state according to the system's defined consistency guarantees.

A distributed system cannot obtain strong consistency merely by sending invalidation messages to all nodes.

It generally requires coordination, such as:

- Synchronous replication.
- Quorum-based reads and writes.
- Version validation.
- Leader-based ordering.
- Distributed transactions or equivalent protocols.

The examples provide a simplified strong-invalidation policy. They detect failed invalidation attempts but do not implement a complete linearizable distributed storage protocol.

### Consistency comparison

| Property | Eventual | Strong |
|---|---|---|
| Temporary stale reads | Possible | Excluded by the chosen strong protocol |
| Coordination | Usually lower | Usually higher |
| Availability during partitions | Can be higher | May be restricted |
| Operational complexity | Moderate | High |
| Suitable applications | Catalogues, public content | Financial and critical transactional data |

The actual guarantees depend on the replication and coordination protocol, not merely the configuration name.

## 6. Python Implementation

The Python implementation models the cache cluster using separate domain classes.

### Main components

**CacheEntry**

A dataclass stores the cached value, version and timestamps.

**CacheNode**

Uses an ordered dictionary to manage entries and implement LRU-style eviction.

It provides:

- Cache reads.
- Cache writes.
- Version-aware invalidation.
- Expiration checks.
- Availability checks.
- Hit, miss and eviction statistics.

**ConsistentHashRing**

Maintains virtual-node positions and uses binary search to locate the responsible node.

**DistributedCache**

Coordinates database access, cache retrieval, updates, deletion, node membership and invalidation.

### Important design decisions

- `threading.RLock` protects shared state in the demonstration.
- `time.monotonic()` is used for TTL calculations.
- Database records remain authoritative.
- Node failures do not prevent database fallback during reads.
- Versions are incremented during updates.
- Assertions validate important workflow behavior.

The global lock simplifies correctness but limits concurrent throughput. A production implementation should use finer-grained locking or a concurrency-safe distributed coordination protocol.

## 7. JavaScript Implementation

The JavaScript implementation uses an event-driven architecture.

### Main components

**CacheNode**

Uses `Map` to maintain cache entries and their access order.

**HashRing**

Uses BigInt to preserve 64-bit hash positions without JavaScript number precision loss.

**DistributedCache**

Extends Node.js `EventEmitter` to publish operational events.

Events include:

- `nodeAdded`
- `nodeFailure`
- `cacheWriteFailure`
- `invalidate`
- `delete`
- `nodeRecovered`

The implementation exposes asynchronous operations through `async` methods.

It also uses:

- `structuredClone()` to isolate stored objects.
- `crypto` for hashing and event identifiers.
- Assertions for behavioral verification.
- Explicit error classes for failure handling.

The implementation is an in-process simulation. Its asynchronous interface does not make the underlying cache cluster a network-distributed service.

## 8. C++17 Implementation

The C++ implementation emphasizes explicit state management and efficient data structures.

### Main components

**CacheEntry**

Stores the value, version and expiration timestamp.

**CacheNode**

Uses an `unordered_map` for average constant-time lookup.

**ConsistentHashRing**

Uses an ordered `map` to locate the next ring position through `lower_bound()`.

**DistributedCache**

Coordinates authoritative records, node availability, cache operations, updates and invalidation.

### Complexity considerations

| Operation | Expected complexity |
|---|---|
| Hash-map cache lookup | O(1) average |
| Hash-map cache insertion | O(1) average |
| Ring lookup | O(log V) |
| Ring node insertion | O(V log V) in the map |
| Ring node removal | O(V) |
| Replica invalidation | O(N) |

Where:

- V is the total number of virtual nodes.
- N is the number of physical cache nodes.

The implementation uses standard C++17 libraries without third-party dependencies.

The node capacity policy uses expiration ordering rather than a strict LRU list. This demonstrates a different tradeoff between implementation simplicity and eviction accuracy.

## 9. Java 17 Enterprise Implementation

The Java implementation emphasizes domain modeling and service separation.

### Main components

| Component | Responsibility |
|---|---|
| `CacheEntry` | Immutable cache value and version |
| `InvalidationEvent` | Durable-event representation |
| `CacheNode` | Node-level storage and metrics |
| `ConsistentHashRing` | Key-to-node routing |
| `Repository` | Authoritative record management |
| `DistributedCacheService` | Cluster coordination |

Java records provide immutable data structures for cache entries and invalidation events.

Enums model consistency and node states.

`ConcurrentHashMap` supports concurrent access to repository state. Atomic counters manage versions and metrics.

The enterprise model distinguishes:

- Authoritative data management.
- Cache-node availability.
- Cache population.
- Invalidation coordination.
- Node recovery.
- Operational reporting.

The recovery operation clears the affected node rather than reconstructing its complete assigned keyspace. This avoids incorrectly treating a demonstration recovery process as a complete production replication protocol.

## 10. PostgreSQL Data Model

The SQL implementation stores authoritative records and operational metadata.

### Relational structure

Cache clusters
→ Cache nodes
→ Cache records
→ Cache replicas
→ Invalidation events
→ Access logs

### Tables

| Table | Responsibility |
|---|---|
| `cache_clusters` | Cluster configuration |
| `cache_nodes` | Node membership and availability |
| `cache_records` | Authoritative cached-object metadata and values |
| `cache_replicas` | Replica versions and validity |
| `invalidation_events` | Durable invalidation queue |
| `cache_access_logs` | Read performance and cache statistics |

### Database integrity

Primary keys identify records.

Foreign keys maintain relationships between clusters, nodes, records and replicas.

Check constraints enforce valid states, positive TTL values and positive versions.

Indexes support:

- Node-health queries.
- Expiration processing.
- Version comparisons.
- Replica-state filtering.
- Pending invalidation retrieval.
- Cache performance reporting.

A GIN index supports JSONB containment and related document queries.

### Expiration trigger

The `set_cache_expiration()` function calculates expiration timestamps from the configured TTL.

The trigger keeps the expiration metadata synchronized with relevant record changes.

### Transactional invalidation

The `enqueue_cache_invalidation()` trigger creates an invalidation event when an authoritative record is updated.

The record update and event insertion occur in the same database transaction.

This is a transactional outbox pattern.

It prevents a committed database update from being separated from its corresponding durable invalidation event.

An external worker must still deliver the event to actual cache nodes.

### Concurrent event processing

The `claim_invalidation_events()` function uses:

- `FOR UPDATE SKIP LOCKED`.
- Bounded batches.
- Attempt counters.
- Explicit processing states.

This allows multiple workers to claim different events without processing the same locked row concurrently.

Delivery completion is represented by `complete_invalidation()`.

In production, event delivery must be idempotent because workers can fail after sending an event but before recording its completion.

## 11. Failure Handling and Recovery

Distributed caching must account for partial failures rather than assuming all nodes are simultaneously available.

| Failure | Expected handling |
|---|---|
| Cache miss | Retrieve authoritative data |
| Expired entry | Remove and reload |
| Node unavailable | Use an alternate read path |
| Failed invalidation | Retry durable event delivery |
| Stale replica | Reject or invalidate stale version |
| Node addition | Recalculate key ownership |
| Node removal | Rebalance affected keys |
| Database unavailable | Apply an explicit fallback or failure policy |
| Hot key | Apply replication, request coalescing or controlled sharding |

### Cache stampede

A cache stampede occurs when many concurrent requests discover that the same popular entry is missing or expired.

They may all query the database simultaneously.

Common controls include:

- Single-flight request coalescing.
- Per-key locks.
- Probabilistic early refresh.
- TTL jitter.
- Background refresh.
- Stale-while-revalidate where application semantics permit it.

### Cache penetration

Cache penetration occurs when repeated requests target keys that do not exist.

Possible controls include:

- Negative caching.
- Input validation.
- Bloom filters.
- Request rate limits.

Negative cache entries must have carefully selected expiration periods.

### Cache avalanche

A cache avalanche occurs when a large number of entries expire simultaneously.

TTL jitter and controlled refresh schedules reduce synchronized database load.

## 12. Security Considerations

Distributed cache infrastructure can expose sensitive information if network access and data handling are poorly controlled.

Important controls include:

- Authentication between application clients and cache nodes.
- Network segmentation.
- TLS-protected communication.
- Encryption at rest where supported.
- Least-privilege access policies.
- Key-length restrictions.
- Input validation.
- Rate limiting.
- Sensitive-data classification.
- Restricted administrative operations.
- Audit logging.
- Protection against cache poisoning.

Cache keys should not contain passwords, authentication tokens or other unnecessary secrets.

Applications should avoid allowing untrusted users to choose arbitrary cache keys or overwrite entries outside their authorization scope.

Cache invalidation messages should be authenticated and protected against replay or unauthorized modification.

## 13. Monitoring and Performance Measurement

A cache cluster requires continuous monitoring.

Important metrics include:

| Metric | Interpretation |
|---|---|
| Hit ratio | Percentage of successful cache reads |
| Miss ratio | Percentage of reads requiring another data source |
| Eviction rate | Frequency of capacity-driven removal |
| Read latency | Time spent retrieving cache entries |
| Write latency | Time spent updating cache state |
| Invalidation delay | Time between authoritative update and replica invalidation |
| Node availability | Percentage of healthy cache nodes |
| Memory utilization | Cache storage consumption |
| Replication lag | Difference between authoritative and replica versions |
| Queue depth | Number of pending invalidation events |

Hit ratio is calculated as:

Hit Ratio = Cache Hits / (Cache Hits + Cache Misses) × 100

A high hit ratio does not independently establish correctness. A cache can achieve excellent hit performance while returning outdated values.

Performance measurement should therefore combine latency, hit ratio, consistency violations, invalidation delay and database load.

## 14. Limitations of the Reference Implementations

These implementations are educational simulations, not production distributed-cache servers.

They do not implement:

- Actual TCP or HTTP communication between independent cache processes.
- Consensus protocols.
- Quorum-based consistency.
- Durable replicated cache storage.
- Complete distributed transactions.
- Network partition detection.
- Authentication and TLS configuration.
- Production-grade replication and rebalancing.
- Persistent event delivery workers.
- Automatic retry scheduling with dead-letter handling.

The Python, JavaScript, C++17 and Java 17 programs use in-process authoritative storage.

The PostgreSQL implementation provides a durable metadata and invalidation-event model, but it does not itself perform network delivery to external cache nodes.

A production architecture must connect these mechanisms through a real distributed transport and define explicit consistency guarantees, retry semantics, failure recovery and security boundaries.
