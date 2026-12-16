# Disaster Recovery Planning and Readiness Evaluator

## 1. Project Overview

This project implements a Disaster Recovery (DR) Planning and Readiness Evaluator using five technologies:

- Python 3
- JavaScript (Node.js)
- C++17
- Java 17
- PostgreSQL

The application evaluates disaster recovery configurations using backup intervals, replication lag, restoration duration, failover duration, Recovery Point Objectives (RPO), Recovery Time Objectives (RTO), and backup retention policies.

The objective is to determine whether an organization's disaster recovery configuration meets its defined recovery requirements.

## 2. Problem Statement

Organizations depend on databases, applications, infrastructure, and distributed services.

Hardware failures, ransomware, cyberattacks, accidental deletion, infrastructure outages, and natural disasters can interrupt business operations or cause data loss.

A disaster recovery plan must establish:

1. How frequently backups are created.
2. How much data an organization can afford to lose.
3. How quickly systems must become operational.
4. Which recovery strategy should be implemented.
5. How long backup copies should be retained.
6. Whether recovery procedures have been tested.

This project provides a consistent evaluation mechanism for these requirements.

## 3. Core Concepts

### Recovery Point Objective (RPO)

RPO defines the maximum acceptable amount of data loss measured in time.

For example:

An RPO of 15 minutes means the organization aims to recover data with no more than 15 minutes of data loss.

A smaller RPO generally requires more frequent backups or more frequent replication.

### Recovery Time Objective (RTO)

RTO defines the maximum acceptable time required to restore a service after disruption.

For example:

An RTO of 60 minutes means the service should become operational within 60 minutes after a disaster.

A smaller RTO generally requires faster restoration procedures, automation, or standby infrastructure.

### Backup Retention

Backup retention defines how long backup copies remain available.

Retention policies help organizations recover from:

- Accidental deletion.
- Database corruption.
- Ransomware.
- Historical data errors.
- Long-running security incidents.

Retention must account for storage capacity, recovery requirements, regulatory obligations, and organizational policies.

## 4. Recovery Strategies

The project implements three recovery strategies.

### Backup and Restore

The organization restores infrastructure and data using stored backups.

Characteristics:

- Relatively low infrastructure cost.
- Requires restoration operations.
- Generally longer recovery time.
- Suitable for workloads with less demanding recovery objectives.

Calculation:

Achieved RPO = Backup Interval

Achieved RTO = Restore Time + Failover Time

### Warm Standby

A secondary environment remains partially operational.

Characteristics:

- Secondary infrastructure is maintained.
- Data is replicated from the primary environment.
- Some initialization or restoration is required.
- Faster recovery than traditional backup restoration.

Calculation:

Achieved RPO = Replication Lag

Achieved RTO = (Restore Time × 0.25) + Failover Time

The 25% factor is an illustrative planning assumption, not a universal industry standard.

### Hot Standby

A secondary environment remains operational and ready for failover.

Characteristics:

- Continuous or frequent replication.
- Faster service recovery.
- Higher infrastructure and operational costs.
- Suitable for critical workloads.

Calculation:

Achieved RPO = Replication Lag

Achieved RTO = Failover Time

The calculations use simplified planning assumptions. Actual RPO and RTO must be established through workload-specific measurements and recovery exercises.

## 5. Architecture

The project follows a simple evaluation architecture:

Input Configuration
    |
    v
Input Validation
    |
    v
Recovery Strategy Selection
    |
    v
RPO Calculation
    |
    v
RTO Calculation
    |
    v
Compliance Evaluation
    |
    v
Recommendations
    |
    v
Structured Output

Each programming language implements the same business logic independently.

The PostgreSQL implementation additionally provides persistent storage and database-level evaluation.

## 6. Input Parameters

| Parameter | Description |
|---|---|
| workload | Application or infrastructure name |
| targetRPO | Maximum acceptable data loss in minutes |
| targetRTO | Maximum acceptable recovery time in minutes |
| backupInterval | Time between backups in minutes |
| replicationLag | Replication delay in minutes |
| restoreTime | Estimated restoration duration |
| failoverTime | Estimated failover duration |
| strategy | Selected disaster recovery strategy |
| retentionDays | Backup retention duration |

All time values use minutes except backup retention, which uses days.

## 7. Example Configuration

The example workload is a production database.

| Parameter | Value |
|---|---:|
| Workload | Production Database |
| Target RPO | 15 minutes |
| Target RTO | 60 minutes |
| Backup Interval | 10 minutes |
| Replication Lag | 2 minutes |
| Restore Time | 120 minutes |
| Failover Time | 5 minutes |
| Strategy | Warm Standby |
| Retention | 30 days |

Expected calculations:

Achieved RPO = 2 minutes

Achieved RTO = (120 × 0.25) + 5

Achieved RTO = 35 minutes

RPO Compliance = PASS

RTO Compliance = PASS

Overall Compliance = PASS

## 8. Project Files

Recommended directory structure:

disaster-recovery/
    disaster_recovery.py
    disaster_recovery.js
    disaster_recovery.cpp
    DisasterRecovery.java
    disaster_recovery.sql
    README.md

## 9. Execution Instructions

### Python 3

Requirements:

- Python 3.9 or later.

Run:

    python disaster_recovery.py

No external Python packages are required.

### JavaScript

Requirements:

- Node.js 18 or later.

Run:

    node disaster_recovery.js

The implementation uses native JavaScript features and does not require external packages.

### C++17

Requirements:

- GCC or Clang with C++17 support.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic disaster_recovery.cpp -o disaster_recovery

Run:

    ./disaster_recovery

On Windows:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic disaster_recovery.cpp -o disaster_recovery.exe

    .\disaster_recovery.exe

### Java 17

Requirements:

- JDK 17 or later.

Compile:

    javac DisasterRecovery.java

Run:

    java DisasterRecovery

The implementation uses Java records and switch expressions.

### PostgreSQL

Requirements:

- PostgreSQL 14 or later.
- A database user with permission to create schemas, tables, functions, and indexes.

Execute:

    psql -U postgres -d your_database -f disaster_recovery.sql

The script creates the disaster_recovery schema, recovery_plans table, evaluation function, sample record, and indexes.

Evaluate a plan:

    SELECT *
    FROM disaster_recovery.evaluate_plan(1);

Display registered plans:

    SELECT *
    FROM disaster_recovery.recovery_plans;

## 10. Validation and Error Handling

The implementations validate:

- Workload name presence and length.
- Numeric input types.
- Finite numeric values.
- Positive RPO and RTO targets.
- Positive backup intervals.
- Non-negative restoration and failover durations.
- Valid replication lag.
- Supported recovery strategies.
- Backup retention boundaries.

The permitted time range is zero to 525600 minutes, subject to positive constraints on specific parameters.

Invalid configurations are rejected rather than evaluated.

The PostgreSQL implementation enforces equivalent restrictions using table constraints and PL/pgSQL validation through stored data constraints.

## 11. Security Considerations

Disaster recovery systems must be protected against unauthorized access and malicious modification.

Important controls include:

### Backup Encryption

Encrypt backups at rest and during transmission.

Use properly managed encryption keys.

### Access Control

Apply role-based access control.

Restrict backup deletion, restoration, and recovery administration privileges.

### Immutable Backups

Maintain immutable or write-protected backup copies to reduce ransomware-related destruction risks.

### Geographic Separation

Store recovery copies in separate failure domains.

A backup stored in the same infrastructure as the primary system may be unavailable during a regional outage.

### Credential Protection

Avoid hardcoding database passwords, encryption keys, and cloud credentials.

Use secure secret-management systems.

### Recovery Verification

Validate backup integrity and restoration success.

A successful backup operation does not automatically guarantee that the backup can be restored.

## 12. Backup and Recovery Testing

A practical disaster recovery program should include:

1. Scheduled backup verification.
2. Automated backup integrity checks.
3. Periodic restoration tests.
4. Database consistency verification.
5. Application functionality testing.
6. Network and infrastructure recovery testing.
7. Failover and failback exercises.
8. Recovery documentation updates.

Testing should establish actual recovery times rather than relying exclusively on estimated durations.

## 13. Complexity Analysis

Let:

n = Number of disaster recovery plans.

### Python

Validation requires checking a fixed number of fields.

Evaluation requires a fixed number of arithmetic operations.

Time complexity: O(1) per plan.

Space complexity: O(1) auxiliary space, excluding output and recommendations.

### JavaScript

The implementation uses a fixed-size configuration object and a constant number of calculations.

Time complexity: O(1) per plan.

Space complexity: O(1) auxiliary space, excluding output.

### C++17

The implementation evaluates a fixed number of numeric parameters.

Time complexity: O(1) per plan.

Space complexity: O(1) auxiliary space, excluding the recommendation collection.

### Java 17

The implementation validates a fixed set of fields and evaluates one recovery strategy.

Time complexity: O(1) per plan.

Space complexity: O(1) auxiliary space, excluding output collections.

### PostgreSQL

Individual plan evaluation performs an indexed primary-key lookup followed by a constant number of calculations.

Expected lookup complexity: O(log n).

Evaluation complexity after lookup: O(1).

Storage complexity: O(n) for n stored plans, excluding indexes.

The workload and strategy indexes require additional storage and support reporting queries.

## 14. Technical Limitations

This project is a disaster recovery planning evaluator, not a complete production disaster recovery platform.

It does not directly:

- Create database backups.
- Configure cloud replication.
- Provision standby infrastructure.
- Execute application failover.
- Detect infrastructure failures.
- Restore databases.
- Verify backup contents.
- Monitor live replication lag.
- Enforce backup immutability.
- Measure actual service availability.

The warm standby calculation uses an illustrative 25% restoration factor. Real recovery durations must be measured.

The evaluator also assumes that the selected replication lag or backup interval represents the achievable data recovery point. Actual data loss can differ because of transaction timing, backup consistency, replication failures, and corruption.

A production implementation should integrate backup systems, monitoring platforms, cloud infrastructure, access controls, and automated recovery testing.

## 15. Future Enhancements

Potential extensions include:

- Automated full, incremental, and differential backups.
- Backup scheduling and monitoring.
- Cloud disaster recovery integration.
- Multi-region replication.
- Recovery orchestration.
- Ransomware-resistant backup storage.
- Backup integrity verification.
- Recovery testing automation.
- SLA compliance dashboards.
- Recovery cost estimation.
- Business impact analysis.
- Application dependency mapping.
- Disaster recovery audit reports.
- Recovery simulation and scenario analysis.

## 16. Expected Outcome

The project provides a consistent foundation for evaluating disaster recovery readiness across multiple programming languages and a relational database.

It demonstrates backup planning, RPO and RTO calculations, recovery strategy comparison, retention validation, compliance assessment, and actionable recovery recommendations.

The resulting framework can serve as a foundation for a larger enterprise disaster recovery management and business continuity platform.
