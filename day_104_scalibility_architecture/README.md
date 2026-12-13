# Database Scaling: Read Replicas, Partitioning and Sharding

## 1. Problem Statement

Database scaling becomes necessary when a single database server cannot efficiently handle increasing application traffic, storage requirements, concurrent users, or transaction volumes.

A traditional single-database architecture can experience:

- High read traffic.
- Excessive write contention.
- Increasing query execution times.
- Large table sizes.
- Expensive indexing operations.
- Storage limitations.
- Increased database availability risks.

This project implements a database scaling simulator and PostgreSQL-based scaling control plane using three major techniques:

1. Read replicas.
2. Horizontal table partitioning.
3. Database sharding.

All five implementations demonstrate the same underlying architecture using native language features.

## 2. Architecture

The application uses a combination of a primary database, read replicas, logical shards, and monthly partitions.

### Logical architecture

    Application
         |
         v
    Database Router
         |
         +--------------------------+
         |                          |
         v                          v
    Write Requests              Read Requests
         |                          |
         v                          v
    Shard Router               Replica Selector
         |                          |
         v                          v
    Primary Shard               Read Replicas
         |                          |
         v                          |
    Monthly Partitions        Health and Lag Checks
         |                          |
         +--------------------------+
                                    |
                                    v
                            Primary Fallback

### Main components

| Component | Responsibility |
|---|---|
| Database router | Directs application requests |
| Primary database | Handles writes |
| Read replicas | Handle eligible read requests |
| Shard router | Assigns tenants to database shards |
| Partition manager | Organizes records by month |
| Replica monitor | Tracks health and replication lag |
| Statistics module | Tracks reads, writes and storage distribution |

## 3. Read Replicas

### Definition

A read replica is a secondary database server that receives replicated changes from a primary database.

The primary database handles writes, while read replicas can handle read-only queries.

This reduces the read workload on the primary database.

### Example

Consider an application processing 100,000 database requests per minute.

Assume:

- 80,000 read requests.
- 20,000 write requests.

Without replicas, all 100,000 requests reach the primary database.

With three equally utilized read replicas:

| Database | Approximate requests/minute |
|---|---:|
| Primary | 20,000 |
| Replica 1 | 26,667 |
| Replica 2 | 26,667 |
| Replica 3 | 26,666 |

These are illustrative distribution figures, not guaranteed performance results.

### Implementation

The implementations include:

- Replica registration.
- Replica health monitoring.
- Replication lag measurement.
- Maximum permitted lag.
- Round-robin replica selection.
- Primary fallback.

A replica is eligible when:

    healthy = true
    replication_lag <= maximum_allowed_lag

If no replica satisfies these conditions, the router selects the primary.

### Important consideration: replication lag

Read replicas can contain slightly outdated data because replication is not necessarily instantaneous.

For example:

1. A customer updates an account balance.
2. The primary commits the transaction.
3. The replica has not received the update.
4. An immediate read from that replica could return the previous balance.

Applications requiring read-after-write consistency should route relevant reads to the primary or use an appropriate replication synchronization strategy.

## 4. Database Partitioning

### Definition

Partitioning divides a large database table into smaller physical tables while retaining a common logical parent table.

Applications can query the parent table without manually selecting individual partitions.

### Implemented strategy: monthly range partitioning

The event table is partitioned using the event timestamp.

Example:

| Partition | Data |
|---|---|
| events_2026_01 | January 2026 |
| events_2026_02 | February 2026 |
| events_2026_03 | March 2026 |
| events_2026_12 | December 2026 |

The simulator generates partition identifiers dynamically.

The PostgreSQL implementation creates monthly range partitions.

### Partition pruning

Consider this query:

    SELECT *
    FROM scaling.events
    WHERE event_time >= TIMESTAMPTZ '2026-12-01 00:00:00+00'
      AND event_time < TIMESTAMPTZ '2027-01-01 00:00:00+00';

PostgreSQL can eliminate partitions that cannot contain matching records.

This process is called partition pruning.

### Benefits

- Smaller working data sets.
- Faster time-based queries when pruning applies.
- Easier archival.
- Easier retention management.
- More manageable index maintenance.
- Efficient removal of expired partitions.

### Important consideration

Partitioning does not automatically distribute a database across multiple servers.

It organizes data within a database system.

Partition boundaries, indexing strategies, and retention policies must be planned carefully.

## 5. Database Sharding

### Definition

Sharding distributes records across multiple independent database instances.

Each database instance stores a subset of the overall dataset.

Each subset is called a shard.

### Implemented strategy: tenant-based hash sharding

The application calculates a deterministic hash of the tenant identifier.

The shard is selected using:

    shard_id = hash(tenant_id) % shard_count

The Python, JavaScript, C++17 and Java 17 implementations use 64-bit FNV-1a hashing.

The SQL implementation uses a deterministic MD5-derived routing value.

The SQL and application-language hash algorithms are separate implementations and are not guaranteed to assign the same tenant to the same shard.

A production deployment must use one canonical shard-mapping algorithm across every application and database service.

### Example

With four shards:

| Tenant | Assigned shard |
|---|---|
| tenant_001 | Calculated by hash |
| tenant_002 | Calculated by hash |
| tenant_003 | Calculated by hash |
| tenant_004 | Calculated by hash |

The actual mapping is deterministic for a given implementation and shard count.

### Benefits

- Horizontal storage expansion.
- Distribution of write workloads.
- Independent shard scaling.
- Reduced pressure on individual database instances.
- Improved capacity for large multi-tenant applications.

### Important consideration: resharding

Changing the number of shards can move many existing records.

For example:

    hash(tenant_id) % 4

Changing to:

    hash(tenant_id) % 8

can change the destination of existing tenants.

Production systems should consider consistent hashing, virtual shards, or an explicit shard-mapping registry to reduce migration complexity.

## 6. Implementation Details

### Python

File: `database_scaling.py`

Features:

- Dataclasses for records and replicas.
- Type validation.
- FNV-1a hashing.
- Dictionary-based record storage.
- Monthly partition indexing.
- Round-robin replica selection.
- Operational statistics.
- JSON serialization checks.

Run:

    python database_scaling.py

### JavaScript

File: `database_scaling.js`

Features:

- ES6 classes.
- BigInt-based 64-bit hashing.
- Map-based storage.
- Immutable record objects.
- Input validation.
- Replica health management.
- Round-robin routing.

Run:

    node database_scaling.js

### C++17

File: `database_scaling.cpp`

Features:

- Strongly typed data structures.
- STL containers.
- Unsigned 64-bit FNV-1a hashing.
- Optional values.
- Exception-based error handling.
- Efficient record lookup.
- Monthly partition indexing.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic database_scaling.cpp -o database_scaling

Run:

    ./database_scaling

On Windows:

    .\database_scaling.exe

### Java 17

File: `DatabaseScalingSimulator.java`

Features:

- Object-oriented architecture.
- Strongly typed records.
- Java collections.
- Instant-based timestamps.
- Unsigned hash remainder.
- Immutable payload snapshots.
- Optional-based record retrieval.
- Structured exception handling.

Compile:

    javac DatabaseScalingSimulator.java

Run:

    java DatabaseScalingSimulator

### PostgreSQL

File: `database_scaling.sql`

Features:

- Dedicated scaling schema.
- Shard configuration.
- Tenant hash routing.
- Monthly range partitioning.
- Automatic partition creation.
- Replica registration.
- Replica health management.
- Lag-aware read routing.
- Transactional routing counters.
- Database indexes.
- Monitoring views.

Execute:

    psql -v ON_ERROR_STOP=1 -d your_database -f database_scaling.sql

The SQL script requires PostgreSQL 14 or later.

The SQL implementation creates the logical structures needed for routing. It does not provision physical database servers or establish streaming replication.

## 7. Execution Workflow

### Step 1: Initialize the database

Create a PostgreSQL database and execute the SQL script.

### Step 2: Configure shards

The demonstration initializes four logical shards.

Each tenant receives a deterministic shard assignment.

### Step 3: Register replicas

Register one or more replicas for each shard.

Each replica has:

- Unique identifier.
- Assigned shard.
- Health status.
- Current replication lag.
- Maximum permitted lag.

### Step 4: Insert records

Write requests are routed to the primary shard.

The partition manager selects the appropriate monthly partition.

### Step 5: Route reads

The read router:

1. Identifies the tenant's shard.
2. Checks replica availability.
3. Checks replica health.
4. Checks replication lag.
5. Selects an eligible replica.
6. Falls back to the primary if necessary.

### Step 6: Inspect statistics

Review:

- Total records.
- Shard distribution.
- Partition distribution.
- Primary read count.
- Primary write count.
- Replica read count.
- Replica health.
- Replication lag.

## 8. Input Validation and Security

The implementations incorporate the following controls:

| Validation | Purpose |
|---|---|
| Tenant ID validation | Prevents invalid routing identifiers |
| Record ID validation | Prevents malformed record identifiers |
| Duplicate detection | Prevents duplicate in-memory records |
| Shard range validation | Prevents invalid shard assignments |
| Non-negative lag validation | Rejects invalid replication measurements |
| Replica health validation | Prevents unhealthy replica selection |
| Timestamp validation | Ensures valid partition boundaries |
| Payload validation | Rejects invalid payload structures |
| SQL parameterization | Encourages safe application-level database access |
| Transaction boundaries | Protects SQL routing operations |

Production applications must also implement:

- TLS-encrypted database connections.
- Least-privilege database accounts.
- Secure credential storage.
- Network isolation.
- Connection pooling.
- SQL injection prevention.
- Audit logging.
- Backup and recovery procedures.
- Access control for replica registration.
- Monitoring of replication failures.

The PostgreSQL control-plane functions should be granted only to authorized application roles.

## 9. Complexity Analysis

Let:

- N = total records.
- S = number of shards.
- R = replicas per shard.
- P = number of monthly partitions.
- K = records in a selected partition.

| Operation | Average time complexity |
|---|---|
| Tenant hash calculation | O(L), where L is tenant ID length |
| Shard selection | O(L) |
| Record insertion in Python/JavaScript | O(1) average |
| Record lookup in Python/JavaScript | O(1) average |
| Record lookup in C++ unordered map | O(1) average |
| Record lookup in Java HashMap | O(1) average |
| Replica selection | O(R) |
| Replica registration | O(R) in these implementations |
| Partition lookup | O(1) average |
| Partition record retrieval | O(K) |
| Statistics generation | O(S + R + P + N) in the in-memory implementations |

### Space complexity

The primary record storage requires:

    O(N)

Partition indexes require:

    O(N + P)

Replica metadata requires:

    O(S × R)

Total storage complexity is:

    O(N + P + S × R)

The SQL implementation has additional database index and catalog storage requirements.

Actual PostgreSQL query performance depends on table sizes, indexes, query plans, partition pruning, caching, storage and concurrency.

## 10. Read Replicas vs Partitioning vs Sharding

| Characteristic | Read replicas | Partitioning | Sharding |
|---|---|---|---|
| Primary objective | Scale reads | Organize large tables | Scale storage and workload |
| Multiple servers | Yes | Not required | Yes |
| Write distribution | No, writes go to primary | No, within database | Yes |
| Read distribution | Yes | Within database | Across shards |
| Replication lag | Possible | Not applicable by itself | Depends on architecture |
| Operational complexity | Medium | Medium | High |
| Resharding requirement | No | Partition maintenance | Often required |

### Recommended combined architecture

For a high-volume multi-tenant application:

1. Use sharding to distribute tenants.
2. Use monthly partitioning within each shard.
3. Use read replicas for read-heavy workloads.
4. Route consistency-sensitive reads to the primary.
5. Monitor replica lag and shard utilization.
6. Automate partition creation and archival.
7. Use a shard registry to support future migrations.

## 11. Important Production Considerations

### A. Replica consistency

Do not assume that a successful write is immediately visible on every replica.

Use primary reads or a suitable synchronization mechanism when consistency is required.

### B. Hot shards

A few highly active tenants can generate disproportionate workloads.

Monitor request volume, storage, CPU, connections and latency by shard.

### C. Connection management

Avoid opening a new database connection for every request.

Use connection pools and enforce connection limits.

### D. Partition lifecycle

Create partitions ahead of time.

Define archival, retention and backup policies.

### E. Shard migration

Plan for moving tenants between shards without losing writes.

Use explicit migration states, data verification and controlled cutover procedures.

### F. Failure recovery

Replica routing is not equivalent to automatic primary failover.

Production failover requires separate leader election, fencing, replication-state verification and recovery procedures.

### G. SQL routing limitations

The PostgreSQL SQL implementation is a logical control plane in one database.

Its replica registry does not verify that a registered replica is reachable or that it contains the requested data.

The returned replica identifier must be resolved by an application-level database connection manager.

The SQL routing counter serializes selection within the control database. A distributed deployment may require a dedicated routing service or another coordination mechanism.

## 12. Testing Checklist

- [ ] Initialize four shards.
- [ ] Register multiple replicas.
- [ ] Insert records for different tenants.
- [ ] Verify deterministic shard assignment.
- [ ] Verify monthly partition assignment.
- [ ] Verify duplicate record rejection.
- [ ] Verify invalid tenant rejection.
- [ ] Verify replica round-robin selection.
- [ ] Verify unhealthy replica exclusion.
- [ ] Verify high-lag replica exclusion.
- [ ] Verify primary fallback.
- [ ] Update replica health.
- [ ] Update replication lag.
- [ ] Retrieve records from a partition.
- [ ] Inspect shard statistics.
- [ ] Inspect replica statistics.
- [ ] Test partition creation across month boundaries.
- [ ] Verify database permissions.
- [ ] Test backup and recovery separately.

## 13. Limitations

This project is an educational database scaling implementation.

The Python, JavaScript, C++17 and Java 17 versions use in-memory storage. They simulate database routing rather than connect to actual database servers.

The PostgreSQL version implements real table partitioning and logical routing metadata, but physical sharding and replication require separate infrastructure.

The demonstration does not implement:

- Distributed transactions.
- Two-phase commit.
- Physical replica provisioning.
- Automatic primary failover.
- Cross-shard joins.
- Distributed query execution.
- Live replica synchronization.
- Production-grade connection pooling.
- Automated tenant migration.
- Consensus-based shard leadership.

These are separate engineering concerns in production distributed database systems.

## 14. Learning Outcomes

After completing this project, developers should understand:

1. How read replicas distribute read traffic.
2. Why asynchronous replication introduces consistency challenges.
3. How monthly partitioning organizes large datasets.
4. How hash-based sharding distributes tenant data.
5. Why shard-count changes require migration planning.
6. How lag-aware replica selection works.
7. How a primary fallback improves read availability.
8. How PostgreSQL implements declarative partitioning.
9. How application-level routing complements database infrastructure.
10. Why monitoring and failure recovery are essential for distributed databases.

## 15. Conclusion

This project demonstrates three complementary database scaling techniques through five independent programming-language implementations and a PostgreSQL implementation.

The central architectural principle is to distribute database workload at the appropriate level:

- Read replicas distribute read traffic.
- Partitioning organizes large tables.
- Sharding distributes data across database instances.

Combining these techniques can improve scalability, maintainability and workload distribution when supported by appropriate consistency, monitoring, security and recovery mechanisms.
