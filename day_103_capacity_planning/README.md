# Capacity Planning Calculator

## 1. Project Overview

The Capacity Planning Calculator estimates the infrastructure requirements of an application or distributed system.

It calculates:

1. Average application traffic.
2. Peak requests per second.
3. Incoming network bandwidth.
4. Outgoing network bandwidth.
5. Total peak network bandwidth.
6. Daily storage consumption.
7. Storage requirements over a retention period.
8. Storage requirements after replication.
9. Total provisioned storage after accounting for utilization.

The project provides five independent implementations:

- Python 3
- JavaScript (Node.js)
- C++17
- Java 17
- PostgreSQL

All implementations follow the same mathematical model.

## 2. Problem Definition

Applications must have sufficient infrastructure to handle expected traffic, store generated data, and maintain acceptable performance during peak demand.

Underestimating capacity can result in:

- Increased application latency.
- Network congestion.
- Storage exhaustion.
- Failed requests.
- Service interruptions.
- Infrastructure scaling problems.

This calculator provides an initial infrastructure sizing estimate using application traffic and storage assumptions.

## 3. Input Parameters

The calculator accepts eight inputs.

| Parameter | Description | Example |
|---|---|---:|
| Daily requests | Total requests per day | 1,000,000 |
| Peak multiplier | Peak traffic relative to average traffic | 3 |
| Request size | Average incoming request size in KB | 20 |
| Response size | Average outgoing response size in KB | 100 |
| Storage per request | Data stored per request in KB | 5 |
| Retention days | Number of days data is retained | 30 |
| Replication factor | Number of storage copies | 3 |
| Utilization | Maximum target storage utilization | 70% |

### Example input

1,000,000 3 20 100 5 30 3 70

## 4. Mathematical Approach

### 4.1 Average requests per second

There are 86,400 seconds in one day.

Average request rate:

Average RPS = Daily Requests / 86,400

For one million daily requests:

Average RPS = 1,000,000 / 86,400

Average RPS = 11.5741

### 4.2 Peak requests per second

Peak traffic is estimated using a peak multiplier.

Peak RPS = Average RPS × Peak Multiplier

For a multiplier of 3:

Peak RPS = 11.5741 × 3

Peak RPS = 34.7222

### 4.3 Incoming bandwidth

Incoming bandwidth represents the data transferred from clients to the application.

Peak Ingress Mbps =

Peak RPS × Request Size KB × 1024 × 8 / 1,000,000

### 4.4 Outgoing bandwidth

Outgoing bandwidth represents the data transferred from the application to clients.

Peak Egress Mbps =

Peak RPS × Response Size KB × 1024 × 8 / 1,000,000

### 4.5 Total network bandwidth

Total Peak Bandwidth =

Peak Ingress Mbps + Peak Egress Mbps

This represents combined application ingress and egress traffic. It does not mean that both directions necessarily require one shared network interface of that capacity.

### 4.6 Daily storage

Daily Storage GB =

Daily Requests × Storage per Request KB × 1024 / 1,000,000,000

### 4.7 Retained storage

Logical Retained Storage =

Daily Storage × Retention Days

### 4.8 Replicated storage

Replication creates additional physical storage requirements.

Replicated Storage =

Logical Retained Storage × Replication Factor

### 4.9 Provisioned storage

Storage utilization determines how much of the provisioned capacity can be consumed.

Provisioned Storage =

Replicated Storage / (Utilization Percentage / 100)

For example, 70% utilization means that only 70% of provisioned storage is intended to be occupied.

## 5. Example Calculation

Input:

| Parameter | Value |
|---|---:|
| Daily requests | 1,000,000 |
| Peak multiplier | 3 |
| Request size | 20 KB |
| Response size | 100 KB |
| Storage per request | 5 KB |
| Retention | 30 days |
| Replication factor | 3 |
| Utilization | 70% |

Expected results:

| Metric | Approximate result |
|---|---:|
| Average RPS | 11.5741 |
| Peak RPS | 34.7222 |
| Ingress bandwidth | 5.6889 Mbps |
| Egress bandwidth | 28.4444 Mbps |
| Total peak bandwidth | 34.1333 Mbps |
| Daily storage | 5.12 GB |
| Logical retained storage | 153.60 GB |
| Storage after replication | 460.80 GB |
| Required provisioned storage | 658.2857 GB |

Storage is expressed in decimal GB. Input data sizes use binary KB conversion, where 1 KB = 1,024 bytes.

## 6. Implementation Details

### Python

File: capacity_planning.py

Features:

- Standard library only.
- Structured input validation.
- Floating-point overflow checks.
- Reusable calculation function.
- Clear metric reporting.
- Exception handling.

Execution:

python capacity_planning.py

### JavaScript

File: capacity_planning.js

Features:

- Node.js runtime.
- Strict mode.
- Readline-based interactive input.
- Number validation.
- Safe integer validation.
- Reusable calculation function.
- Module exports for reuse.

Execution:

node capacity_planning.js

### C++17

File: capacity_planning.cpp

Features:

- Strongly structured input and result types.
- Standard C++ exception handling.
- Numeric validation.
- Non-finite result detection.
- Efficient constant-time calculations.
- Standard library only.

Compile:

g++ -std=c++17 -O2 -Wall -Wextra -pedantic capacity_planning.cpp -o capacity_planning

Run:

./capacity_planning

On Windows:

capacity_planning.exe

### Java 17

File: CapacityPlanning.java

Features:

- Object-oriented design.
- Separate input and result classes.
- Encapsulated validation.
- Scanner-based input.
- Arithmetic error handling.
- Locale-independent numeric output.

Compile:

javac CapacityPlanning.java

Run:

java CapacityPlanning

### PostgreSQL

File: capacity_planning.sql

Features:

- Reusable PostgreSQL function.
- NUMERIC arithmetic for decimal precision.
- PL/pgSQL input validation.
- Structured tabular output.
- Example execution.
- Validation tests.

Execution:

psql -U postgres -d capacity_db -f capacity_planning.sql

The PostgreSQL function can also be called directly:

SELECT *
FROM calculate_capacity(
    1000000,
    3,
    20,
    100,
    5,
    30,
    3,
    70
);

## 7. Input Validation

All implementations enforce the following conditions:

| Validation | Requirement |
|---|---|
| Daily requests | Positive integer |
| Peak multiplier | At least 1 |
| Request size | Positive |
| Response size | Positive |
| Storage per request | Positive |
| Retention days | Positive |
| Replication factor | Positive integer |
| Utilization | Greater than 0 and at most 100% |
| Numeric values | Finite |
| Calculated results | Finite |

Invalid inputs are rejected instead of silently generating misleading infrastructure estimates.

## 8. Complexity Analysis

Let n represent the number of input parameters.

There are eight input parameters and a fixed number of arithmetic operations.

| Operation | Time Complexity | Space Complexity |
|---|---|---|
| Input validation | O(1) | O(1) |
| Traffic calculation | O(1) | O(1) |
| Bandwidth calculation | O(1) | O(1) |
| Storage calculation | O(1) | O(1) |
| Result generation | O(1) | O(1) |
| Complete calculation | O(1) | O(1) |

The calculator does not process individual requests or store application traffic records.

Its computational requirements remain constant regardless of the daily request volume.

## 9. Technical Considerations

### Traffic estimation

The peak multiplier is an approximation. Real-world traffic may have irregular bursts, seasonal patterns, and unpredictable demand.

For production infrastructure, historical traffic measurements should be used to establish realistic peak rates.

### Bandwidth estimation

The calculator assumes constant average request and response sizes.

It does not automatically include:

- TLS overhead.
- TCP/IP headers.
- Network retransmissions.
- Compression.
- CDN traffic.
- Inter-service communication.
- Background replication traffic.
- Protocol-specific overhead.

These should be included separately when designing production network capacity.

### Storage estimation

The calculator assumes a constant amount of stored data per request.

It does not automatically include:

- Database indexes.
- Transaction logs.
- Backups.
- Temporary files.
- Metadata.
- Compression.
- Database vacuum overhead.
- Storage snapshots.
- Cross-region replication.
- Data growth within individual records.

These requirements should be added to production storage estimates.

### Replication considerations

The replication factor represents the number of full storage copies.

Actual infrastructure may use erasure coding, distributed replicas, asynchronous replication, or database-specific replication mechanisms.

### Utilization considerations

The target utilization percentage is a planning constraint, not a guarantee of available capacity.

Production systems should maintain additional capacity for failures, maintenance, recovery, and unexpected traffic increases.

## 10. Security and Reliability

The calculator performs local calculations and does not require external network access.

Security and reliability practices include:

- Input validation.
- Rejection of invalid numeric values.
- Protection against non-finite calculations.
- No dynamic code execution.
- No external package dependencies.
- No database modification during capacity estimation.
- Explicit error reporting.

The PostgreSQL function uses parameterized function arguments rather than dynamically constructed SQL.

## 11. Performance Optimization

The calculation is intentionally lightweight.

Performance characteristics:

- No unnecessary loops.
- No external API requests.
- No persistent application state.
- Constant-time mathematical operations.
- Minimal memory consumption.
- Reusable calculation functions in Python and JavaScript.
- Native numeric types in C++ and Java.
- PostgreSQL NUMERIC arithmetic for decimal calculations.

## 12. Limitations

This project provides baseline capacity estimates, not a complete infrastructure deployment plan.

It does not automatically determine:

- Required server count.
- CPU core requirements.
- RAM requirements.
- Database connection pool size.
- Load balancer configuration.
- Auto-scaling thresholds.
- Kubernetes replica count.
- Cloud instance specifications.
- Availability-zone distribution.
- Disaster recovery capacity.

Those calculations require additional workload, infrastructure, availability, and performance assumptions.

## 13. Potential Applications

- Cloud infrastructure planning.
- SaaS application sizing.
- API gateway capacity estimation.
- Database storage planning.
- Network bandwidth planning.
- Distributed systems engineering.
- Data center capacity planning.
- Microservices architecture.
- Kubernetes infrastructure planning.
- Enterprise application infrastructure assessment.

## 14. Project Learning Outcomes

This project demonstrates:

1. Traffic engineering fundamentals.
2. Requests-per-second calculations.
3. Network bandwidth estimation.
4. Data storage estimation.
5. Replication overhead.
6. Storage utilization planning.
7. Numerical validation.
8. Cross-language implementation.
9. SQL function development.
10. Infrastructure capacity modeling.

## 15. Conclusion

The Capacity Planning Calculator provides a reusable mathematical foundation for estimating application traffic, network bandwidth, and storage requirements.

Its five independent implementations demonstrate the same capacity-planning model using Python, JavaScript, C++17, Java 17, and PostgreSQL.

The results can serve as an initial input to more advanced infrastructure sizing, cloud architecture design, performance engineering, and distributed systems planning.
