# High Availability: Redundancy, Failover and Multi-Zone Architecture

## 1. Project Overview

This project implements a High Availability (HA) management simulator using five different programming and database technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

The system demonstrates how distributed applications maintain service availability when individual infrastructure zones experience failures.

The implementation uses three independent availability zones:

- zone-a: Primary zone
- zone-b: Secondary zone
- zone-c: Tertiary zone

Each zone maintains an independent health state.

The controller monitors zone availability and automatically transfers service responsibility to a healthy zone when the active zone fails.

## 2. Problem Statement

Applications running in a single infrastructure zone can become unavailable when that zone experiences:

- Infrastructure failure.
- Network connectivity problems.
- Hardware failures.
- Data center outages.
- Application service interruptions.

High Availability reduces this risk through redundancy and automated failover.

The objective is to implement a controller that:

1. Maintains multiple redundant availability zones.
2. Tracks individual zone health.
3. Identifies the currently active zone.
4. Detects simulated zone failures.
5. Automatically selects a healthy replacement.
6. Maintains service availability when possible.
7. Records failover events.
8. Reports complete service unavailability when all zones fail.

## 3. Architecture

### Multi-Zone Infrastructure

The application uses a priority-based three-zone architecture.

Zone A (Primary)
    |
    | Failure
    v
Zone B (Secondary)
    |
    | Failure
    v
Zone C (Tertiary)

Each zone represents an independent infrastructure deployment.

The controller maintains the health state of all three zones.

### Architecture Components

**Zone Registry**

Stores the available zones, their priorities, and their health states.

**Health Monitoring**

Receives health status updates indicating whether a zone is operational.

**Failover Controller**

Determines whether the current active zone is healthy and selects a replacement when necessary.

**Service State Manager**

Maintains the currently active zone and overall service availability.

**Event Logger**

Records changes in active service responsibility and service recovery.

## 4. Failover Strategy

The implementation uses priority-based failover.

The selection order is:

1. zone-a
2. zone-b
3. zone-c

The controller selects the first healthy zone according to priority.

### Example Scenario

Initial condition:

zone-a = UP
zone-b = UP
zone-c = UP

Active zone = zone-a

Primary failure:

zone-a = DOWN

Result:

Active zone = zone-b

Secondary failure:

zone-b = DOWN

Result:

Active zone = zone-c

Complete failure:

zone-a = DOWN
zone-b = DOWN
zone-c = DOWN

Result:

Service = UNAVAILABLE

Recovery:

zone-a = UP

Result:

Active zone = zone-a

The controller does not automatically switch back to a higher-priority zone when the current active zone remains healthy.

This avoids unnecessary failback operations.

## 5. Implementation Details

### Python

The Python implementation uses:

- Dataclasses for zone representation.
- Dictionaries for zone management.
- Lists for event tracking.
- Optional values for active-zone tracking.
- Exception handling for invalid input.
- Sorting for priority-based zone selection.

Run:

python high_availability.py

### JavaScript

The JavaScript implementation uses:

- ES6 classes.
- Map for zone management.
- Array methods for filtering and sorting.
- Optional null values for service state.
- Node.js readline for interactive input.
- Exception handling for invalid operations.

Run:

node high_availability.js

### C++17

The C++ implementation uses:

- Classes and structures.
- STL map for zone management.
- Vector for event storage.
- Optional for active-zone representation.
- Lambda expressions for sorting.
- Exception handling.
- Standard input and output streams.

Compile:

g++ -std=c++17 -O2 -Wall -Wextra -pedantic high_availability.cpp -o high_availability

Run:

./high_availability

On Windows:

.\high_availability.exe

### Java 17

The Java implementation uses:

- Object-oriented programming.
- Encapsulation.
- LinkedHashMap for zone management.
- ArrayList for event storage.
- Streams for filtering and selection.
- Optional for safe zone selection.
- Scanner for interactive input.
- Exception handling.

Compile:

javac HighAvailabilityController.java

Run:

java HighAvailabilityController

### PostgreSQL

The PostgreSQL implementation uses:

- Relational database tables.
- Primary and foreign keys.
- Constraints for data validation.
- PL/pgSQL stored functions.
- Transaction-level advisory locks.
- Row-level locking.
- Database views.
- Automatic failover event recording.

Execute:

psql -U postgres -d postgres -f high_availability.sql

The SQL script creates a dedicated schema named high_availability.

The execution examples at the end demonstrate primary failure, secondary failure, complete outage, and recovery.

## 6. Input Format

All four application implementations accept interactive health updates.

Format:

ZONE STATUS

Valid zone names:

zone-a
zone-b
zone-c

Valid statuses:

UP
DOWN

Example:

zone-a DOWN
zone-b DOWN
zone-c DOWN
zone-a UP

Enter EXIT to terminate the simulation.

Invalid zone names and invalid health states are rejected.

## 7. Validation and Error Handling

The implementations include the following validation mechanisms:

| Validation | Expected behavior |
|---|---|
| Unknown zone | Reject the operation |
| Invalid health status | Reject the operation |
| Empty input | Ignore the input |
| Incorrect input format | Display an error |
| All zones unavailable | Report service outage |
| Primary zone failure | Select secondary zone |
| Secondary zone failure | Select tertiary zone |
| Primary zone recovery | Restore service if necessary |

The PostgreSQL implementation also uses database constraints to protect the consistency of zone and service records.

## 8. Complexity Analysis

Let:

N = Number of availability zones.

### Zone Selection

The implementations filter healthy zones and sort them by priority.

Time complexity:

O(N log N)

Space complexity:

O(N)

### Health Update

Updating a zone requires an average O(1) lookup using a hash-based map or O(log N) lookup using an ordered map.

The subsequent zone selection takes O(N log N).

Overall time complexity:

O(N log N)

### Status Reporting

Displaying all zones requires:

O(N) time.

### PostgreSQL

Zone lookup uses indexed primary or unique keys.

The priority-based selection can use an index on the priority column for larger deployments.

The advisory transaction lock serializes controller updates to prevent conflicting failover decisions.

## 9. High Availability Concepts Demonstrated

### Redundancy

Multiple zones provide alternative service locations when an individual zone becomes unavailable.

### Automatic Failover

The controller switches service responsibility to another healthy zone without requiring manual intervention.

### Multi-Zone Architecture

The application distributes infrastructure responsibility across multiple independent zones.

### Health Monitoring

The controller maintains the health state of each infrastructure zone.

### Recovery

When a zone recovers, it becomes eligible for future service selection.

### Failover Logging

Changes in service availability are recorded for operational monitoring and auditing.

## 10. Production Considerations

This project is a simulation of a high availability control plane. It does not independently deploy or monitor real infrastructure.

A production implementation requires additional engineering.

### Real Health Checks

Replace manually supplied health updates with:

- HTTP health endpoints.
- TCP connectivity checks.
- Heartbeat monitoring.
- Application readiness probes.
- Infrastructure monitoring agents.

### Distributed Failure Detection

Use multiple monitoring sources to reduce false failure detection.

Introduce configurable timeouts, retry policies, and failure thresholds.

### Split-Brain Prevention

A distributed failover controller must prevent multiple zones from simultaneously assuming exclusive primary responsibility.

Production architectures should consider:

- Quorum-based coordination.
- Distributed consensus.
- Leader election.
- Fencing tokens.
- Lease expiration.
- Network partition handling.

### Data Replication

Service failover alone does not guarantee data availability.

Production systems should implement appropriate replication mechanisms:

- Synchronous replication.
- Asynchronous replication.
- Database standby replicas.
- Replication lag monitoring.
- Backup and restoration procedures.

### Traffic Management

Integrate failover decisions with:

- DNS routing.
- Global load balancers.
- Reverse proxies.
- Kubernetes Services.
- Ingress controllers.
- Cloud traffic management services.

### Security

Production deployments should implement:

- Authenticated health reports.
- Encrypted communication.
- Role-based access control.
- Restricted administrative operations.
- Audit logging.
- Secure service credentials.

### Recovery Objectives

Define measurable recovery targets:

RTO: Recovery Time Objective.

RPO: Recovery Point Objective.

These determine acceptable service restoration time and potential data loss.

## 11. Testing Scenarios

Recommended test cases:

| Test | Operation | Expected result |
|---|---|---|
| 1 | Initial startup | zone-a active |
| 2 | zone-a DOWN | zone-b active |
| 3 | zone-b DOWN | zone-c active |
| 4 | zone-c DOWN | Service unavailable |
| 5 | zone-a UP | zone-a active |
| 6 | zone-b UP | zone-a remains active |
| 7 | Unknown zone | Validation error |
| 8 | Invalid status | Validation error |
| 9 | Repeated DOWN event | No unnecessary failover |
| 10 | Standby zone failure | Current active zone unchanged |

## 12. Technical Limitations

The simulator assumes that health status updates are accurate.

It does not implement:

- Real infrastructure provisioning.
- Actual cloud availability zones.
- Network heartbeat detection.
- Distributed consensus.
- Live database replication.
- Traffic routing.
- Automated application deployment.
- Real-time monitoring dashboards.

The PostgreSQL implementation serializes controller operations within its database, but it does not provide distributed consensus across independent databases or infrastructure regions.

The implementations also assume that each zone represents an independently deployable service replica. Actual redundancy requires independent infrastructure, network connectivity, and appropriate data replication.

## 13. Learning Outcomes

After implementing this project, developers should understand:

1. High Availability architecture.
2. Infrastructure redundancy.
3. Primary and standby service models.
4. Automated failover mechanisms.
5. Multi-zone service distribution.
6. Health monitoring.
7. Failure recovery.
8. Database-backed state management.
9. Operational event logging.
10. Distributed system reliability considerations.

## 14. Conclusion

This project provides five independent implementations of a priority-based High Availability controller.

It demonstrates how redundant infrastructure zones can maintain service availability through automatic failover and controlled recovery.

The architecture provides a foundation for studying production-grade cloud resilience, distributed infrastructure, database availability, and fault-tolerant application design.
