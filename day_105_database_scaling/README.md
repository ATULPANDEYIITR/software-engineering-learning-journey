# Scalability Architecture: Stateless Services, Sharding and Replication

## 1. Project Overview

This project demonstrates three essential distributed-system scalability techniques:

1. Stateless service architecture.
2. Horizontal database sharding.
3. Data replication with quorum-based operations.

The project implements a distributed key-value storage simulator using Python, JavaScript, C++17, Java 17 and PostgreSQL.

All five implementations solve the same underlying problem using native language features and independent execution environments.

## 2. Problem Statement

A traditional centralized application can experience performance and availability problems as its user base and data volume increase.

Common limitations include:

- Application servers retaining user-specific session state.
- Database bottlenecks caused by increasing read and write traffic.
- Limited storage capacity on a single database server.
- Data loss risks caused by individual node failures.
- Reduced availability when a database replica becomes unavailable.

The objective is to design a scalable architecture that distributes requests and data across multiple logical nodes while maintaining replica consistency.

## 3. Architecture

The simulator contains four logical shards, each with three replicas.

### Architecture diagram

Client requests
    |
    v
Stateless application service
    |
    v
Deterministic hash-based router
    |
    +-----------------------+
    |                       |
    v                       v
  Shard 0                 Shard 1
    |                       |
    +-- Replica 0           +-- Replica 0
    +-- Replica 1           +-- Replica 1
    +-- Replica 2           +-- Replica 2

  Shard 2                 Shard 3
    |                       |
    +-- Replica 0           +-- Replica 0
    +-- Replica 1           +-- Replica 1
    +-- Replica 2           +-- Replica 2

Each shard independently manages its replicated records.

### Architecture configuration

| Parameter | Value |
|---|---:|
| Logical shards | 4 |
| Replicas per shard | 3 |
| Total logical replicas | 12 |
| Write quorum | 2 |
| Read quorum | 2 |
| Hash algorithm | FNV-1a 64-bit |
| Maximum key length | 256 characters |
| Maximum value length | 10,000 characters |

## 4. Stateless Services

A stateless service does not retain client session information between independent requests.

Each request contains the information needed to execute its operation.

The application calculates the destination shard directly from the supplied key.

For example:

- PUT customer-100 Atul
- GET customer-100
- DELETE customer-100

The service does not need to remember which application server previously processed a request.

### Benefits

- Horizontal application scaling.
- Simplified load balancing.
- Easier application-server replacement.
- Better fault isolation.
- Reduced dependence on server-local sessions.

### Production considerations

Authentication should use independently verifiable credentials, such as signed access tokens.

Shared session information, when necessary, should be stored in a distributed session store rather than local application memory.

## 5. Horizontal Sharding

Sharding distributes records across multiple logical database partitions.

The implementations use deterministic hash-based routing.

The routing formula is:

shard_id = hash(key) % shard_count

The same key always maps to the same shard when the shard configuration remains unchanged.

### Example

| Key | Destination |
|---|---|
| customer-100 | Hash-derived shard |
| customer-200 | Hash-derived shard |
| order-300 | Hash-derived shard |
| product-400 | Hash-derived shard |

The actual destination is calculated at runtime.

### Benefits

- Distributes database storage.
- Reduces the workload handled by individual shards.
- Supports horizontal capacity expansion.
- Allows independent shard-level operations.

### Production considerations

Modulo-based sharding can cause extensive data movement when the shard count changes.

A production implementation should consider:

- Consistent hashing.
- Virtual shards.
- Online data migration.
- Shard rebalancing.
- Hot-key detection.
- Cross-shard transactions.

The implementations use fixed shard counts to keep routing deterministic and easy to demonstrate.

## 6. Data Replication

Each logical shard contains three independent replicas.

A successful write is applied to all currently healthy replicas, provided that the minimum write quorum is available.

### Replication model

For three replicas:

- Replica 0
- Replica 1
- Replica 2

The quorum requirement is:

quorum = floor(replication_factor / 2) + 1

For three replicas, the quorum is two.

### Write operation

1. Identify the destination shard.
2. Identify healthy replicas.
3. Check write quorum availability.
4. Determine the next record version.
5. Apply the same versioned record to healthy replicas.
6. Return the successful write result.

### Read operation

1. Identify the destination shard.
2. Check read quorum availability.
3. Inspect available replicas.
4. Select the record with the highest version.
5. Check whether the record is deleted.
6. Return the value or NOT_FOUND.

### Benefits

- Improved availability during individual replica failures.
- Multiple copies of stored records.
- Better read availability.
- Reduced dependency on a single storage node.

## 7. Consistency and Failure Handling

The implementations use version-based record selection.

Every successful update increments the record version.

For example:

| Operation | Version |
|---|---:|
| Initial write | 1 |
| First update | 2 |
| Second update | 3 |
| Delete | 4 |

The latest available version determines the current record state.

### Replica failure

The FAIL command simulates a replica failure.

Example:

FAIL 0 1

This marks replica 1 of shard 0 as unavailable.

### Replica recovery

The RECOVER command restores the replica's health status.

Example:

RECOVER 0 1

The simulator does not automatically synchronize old replica data during recovery. Version-based reads can select a newer available record, and subsequent writes update all healthy replicas.

A production recovery process must perform replica synchronization before treating a recovered node as fully synchronized.

### Tombstones

DELETE operations use tombstones instead of immediately removing records.

A tombstone records the deletion version and prevents older replica data from being interpreted as a valid current record.

Production systems need tombstone retention and garbage-collection policies.

## 8. Implementation Details

### Python

- Uses dataclasses for record representation.
- Uses dictionaries for replica storage.
- Uses classes to represent shards and replicas.
- Uses exception-based validation.
- Implements deterministic FNV-1a hashing.

Execution:

python scalability.py

### JavaScript

- Uses ES6 classes.
- Uses Map for record storage.
- Uses BigInt for unsigned 64-bit hash arithmetic.
- Uses Node.js readline for interactive input.
- Uses asynchronous input iteration.

Execution:

node scalability.js

### C++17

- Uses classes and structures for architecture components.
- Uses std::map for replica storage.
- Uses std::optional for missing records and tombstones.
- Uses unsigned 64-bit integer arithmetic.
- Uses exception-based error handling.

Compilation:

g++ -std=c++17 -O2 -Wall -Wextra -pedantic scalability.cpp -o scalability

Execution:

./scalability

On Windows:

scalability.exe

### Java 17

- Uses Java records for immutable record representation.
- Uses HashMap for replica storage.
- Uses Optional for missing values.
- Uses streams for replica selection.
- Uses BufferedReader for command processing.

Compilation:

javac ScalabilityArchitecture.java

Execution:

java ScalabilityArchitecture

### PostgreSQL

The SQL implementation provides:

- Configuration tables.
- Shard metadata.
- Replica metadata.
- Replicated key-value storage.
- Deterministic SHA-256-based shard routing.
- Transactional write operations.
- Version-based reads.
- Tombstone deletion.
- Replica health monitoring.
- Quorum validation.

Execution:

psql -U postgres -d your_database -f scalability.sql

The PostgreSQL implementation uses a separate deterministic SHA-256 routing function rather than FNV-1a. This is a language- and database-specific implementation choice. Its shard assignments are not identical to the four application implementations.

The SQL script creates a logical simulation inside one PostgreSQL database. It does not provision separate database servers.

## 9. Command Reference

All four interactive application implementations support the following commands.

| Command | Description |
|---|---|
| PUT key value | Insert or update a record |
| GET key | Retrieve a record |
| DELETE key | Delete a record using a tombstone |
| FAIL shard replica | Simulate replica failure |
| RECOVER shard replica | Restore replica availability |
| STATUS | Display replica health |
| EXIT | Terminate the application |

### Example execution

PUT customer-100 Atul
GET customer-100
STATUS
FAIL 0 1
STATUS
GET customer-100
RECOVER 0 1
DELETE customer-100
GET customer-100
EXIT

The exact shard number is determined by the routing algorithm.

## 10. Validation and Edge Cases

The implementations include checks for:

- Empty keys.
- Invalid shard identifiers.
- Invalid replica identifiers.
- Invalid commands.
- Missing command arguments.
- Oversized keys.
- Oversized values.
- Missing records.
- Insufficient read quorum.
- Insufficient write quorum.
- Replica failure.
- Replica recovery.
- Deleted records.
- Outdated replica versions.

### Failure scenarios

| Scenario | Expected behavior |
|---|---|
| All replicas healthy | Reads and writes succeed |
| One replica unavailable | Quorum remains available |
| Two replicas unavailable | Reads and writes fail |
| Missing key | NOT_FOUND |
| Deleted key | NOT_FOUND |
| Invalid replica | Validation error |
| Invalid shard | Validation error |

## 11. Complexity Analysis

Let:

- N = number of records per replica.
- S = number of logical shards.
- R = replication factor.
- K = key length.

| Operation | Expected complexity |
|---|---|
| Hash calculation | O(K) |
| Shard routing | O(K) |
| Replica health inspection | O(R) |
| Dictionary lookup | O(1) average |
| HashMap lookup | O(1) average |
| Tree-map lookup | O(log N) |
| Write replication | O(R) |
| Read version selection | O(R) |
| Cluster status | O(S × R) |

The primary memory complexity is:

O(S × R × N)

This represents the logical record copies across all shards and replicas.

The simulator intentionally uses a small fixed cluster to demonstrate the architecture rather than benchmark production-scale throughput.

## 12. Security Considerations

A production implementation should incorporate:

1. TLS encryption for service-to-service communication.
2. Authentication for client requests.
3. Role-based access control.
4. Input size restrictions.
5. Parameterized SQL statements.
6. Encryption at rest.
7. Secure management of database credentials.
8. Audit logging for write and delete operations.
9. Rate limiting.
10. Replica health monitoring.
11. Network isolation between database nodes.
12. Backup and disaster recovery procedures.

The interactive simulators are educational programs and do not implement network authentication, authorization, or persistent storage.

The PostgreSQL functions should be exposed only through appropriately permissioned database roles in production.

## 13. Important Distributed-System Limitations

This project demonstrates quorum checks and version-based record selection but does not implement a complete distributed consensus protocol.

In particular:

- There is no Raft or Paxos leader election.
- There is no network partition simulation.
- There is no durable write-ahead log in the application implementations.
- There is no automatic replica synchronization.
- There is no cross-shard transaction coordinator.
- There is no distributed locking service.
- There is no persistent storage in the application implementations.

A quorum count alone does not guarantee linearizable consistency.

Concurrent writes require additional coordination, and safe failover requires fencing, leadership management, and protection against split-brain behavior.

A production system should use an established distributed database or implement an appropriate consensus and replication protocol.

## 14. Performance Optimization Opportunities

Potential production enhancements include:

- Connection pooling.
- Asynchronous request processing.
- Batching writes.
- Read caching.
- Consistent hashing.
- Adaptive shard balancing.
- Replica-aware load balancing.
- Compression.
- Database indexing.
- Partition pruning.
- Backpressure.
- Circuit breakers.
- Distributed tracing.
- Automated failover.
- Background replica synchronization.

## 15. Learning Outcomes

After completing this project, developers should understand:

1. Why stateless application servers improve horizontal scalability.
2. How deterministic routing distributes records across shards.
3. Why replication improves availability.
4. How quorum thresholds affect read and write availability.
5. How version numbers help identify newer records.
6. Why tombstones are useful for replicated deletion.
7. Why replica recovery requires data synchronization.
8. Why distributed consensus is necessary for stronger consistency guarantees.
9. How PostgreSQL can model logical sharding and replication metadata.
10. How the same architecture can be implemented in multiple programming languages.

## 16. Final Project Structure

scalability-architecture/

    scalability.py
    scalability.js
    scalability.cpp
    ScalabilityArchitecture.java
    scalability.sql
    README.md

## 17. Conclusion

This project provides an executable foundation for understanding scalable distributed application architecture.

It combines stateless request processing, deterministic horizontal sharding, replicated storage, quorum validation, version-based conflict resolution, and replica health management.

The five implementations provide independent approaches to the same core architecture while highlighting the strengths and engineering considerations of each technology.
