# Scalability Engineering: Vertical and Horizontal Scaling

## 1. Project Overview

This project models infrastructure scalability through two principal approaches:

- **Vertical scaling:** Increasing or decreasing the resources assigned to an existing computing instance.
- **Horizontal scaling:** Increasing or decreasing the number of computing instances that share a workload.

The implementations use Python, JavaScript, C++17, Java 17, and PostgreSQL to examine capacity planning, resource monitoring, automated decisions, infrastructure governance, cost management, and operational reliability.

The central engineering problem is to maintain sufficient processing capacity as application demand changes without exceeding infrastructure limits or operating budgets.

## 2. Scalability Fundamentals

Scalability describes the ability of a system to maintain acceptable performance as workload increases.

A scalable application must consider several independent dimensions:

| Dimension | Meaning |
|---|---|
| Throughput | Number of requests processed per unit of time |
| Latency | Time required to complete a request |
| CPU utilization | Percentage of processor capacity being consumed |
| Memory utilization | Percentage of available memory being consumed |
| Availability | Ability to serve requests when components fail |
| Capacity | Maximum sustainable workload |
| Elasticity | Ability to adjust resources as demand changes |
| Cost efficiency | Infrastructure expenditure relative to delivered capacity |

Scalability and elasticity are related but different.

Scalability concerns the ability to handle larger workloads. Elasticity concerns adjusting resources dynamically according to changing demand.

A system can be scalable without having automated elasticity.

## 3. Vertical Scaling

Vertical scaling changes the resources of an existing machine.

Two operations are involved:

- **Scale-up:** Increase CPU cores, memory, or other machine resources.
- **Scale-down:** Reduce allocated resources when demand decreases.

Example:

| Configuration | CPU cores | Memory |
|---|---:|---:|
| Initial | 2 | 4 GB |
| Scale-up | 4 | 8 GB |
| Further scale-up | 8 | 16 GB |
| Scale-down | 4 | 8 GB |

The Python, C++, and Java implementations represent vertical scaling by changing instance resource attributes.

The JavaScript implementation uses an event-driven policy controller to evaluate resource conditions before changing machine configuration.

### 3.1 Advantages

- Relatively simple infrastructure management.
- No requirement to distribute requests across additional machines.
- Less application-level coordination.
- Suitable for workloads that depend on shared memory or a single large processing environment.

### 3.2 Limitations

- Physical and virtual machine resource limits.
- Increasing resource costs.
- Potential service interruption during machine resizing.
- A single machine remains a potential failure domain.
- Performance improvements eventually encounter diminishing returns.

Vertical scaling is appropriate when an application has a practical upper capacity requirement and can benefit from larger individual machines.

## 4. Horizontal Scaling

Horizontal scaling changes the number of machines or application instances.

Two operations are involved:

- **Scale-out:** Add instances to increase aggregate processing capacity.
- **Scale-in:** Remove instances when the workload decreases.

Example:

| Configuration | Instances | CPU cores per instance | Total CPU cores |
|---|---:|---:|---:|
| Initial | 2 | 4 | 8 |
| Scale-out | 3 | 4 | 12 |
| Further scale-out | 5 | 4 | 20 |
| Scale-in | 3 | 4 | 12 |

Horizontal scaling requires workload distribution. A load balancer, message broker, partitioning strategy, or another traffic-distribution mechanism may be necessary.

The implementations use proportional capacity-based distribution.

For instance \(i\), its traffic allocation is:

\[
R_i = R_{\text{total}}
\frac{C_i}{\sum_{j=1}^{n} C_j}
\]

Where:

- \(R_i\) is the traffic assigned to instance \(i\).
- \(R_{\text{total}}\) is the incoming request rate.
- \(C_i\) is the capacity of instance \(i\).
- \(n\) is the number of active instances.

This method distributes traffic according to relative capacity rather than assuming that all instances are identical.

### 4.1 Advantages

- Aggregate capacity can increase by adding instances.
- Better opportunities for fault isolation.
- Suitable for distributed applications.
- Individual instances can be replaced independently.
- Supports large workloads across multiple machines.

### 4.2 Limitations

- Requires traffic distribution.
- Introduces network communication overhead.
- Requires distributed state management.
- Database connections and shared services may become bottlenecks.
- Instance coordination and monitoring become more complex.

Horizontal scaling is particularly useful for stateless web applications, API services, distributed processing systems, and containerized applications.

## 5. Comparison of Vertical and Horizontal Scaling

| Characteristic | Vertical scaling | Horizontal scaling |
|---|---|---|
| Fundamental operation | Change machine resources | Change instance count |
| Scale-up operation | Increase CPU and memory | Add instances |
| Scale-down operation | Reduce CPU and memory | Remove instances |
| Distribution requirement | Usually lower | Usually higher |
| Hardware limitation | Individual machine limits | Aggregate infrastructure limits |
| Failure domain | Larger dependence on individual machines | Can distribute failure risk |
| Application complexity | Often lower | Often higher |
| Typical workload | Large individual processes | Distributed application workloads |
| State management | Often simpler | Requires distributed-state considerations |
| Capacity expansion | Limited by machine size | Limited by infrastructure and architecture |

Neither strategy is universally superior.

A practical infrastructure architecture can combine both approaches. For example, a system may use larger machines for database workloads and multiple application instances for web traffic.

## 6. Capacity Planning

Capacity planning estimates the resources required to support expected traffic.

The implementations use the following calculation:

\[
N =
\left\lceil
\frac{R}{C \times U / 100}
\right\rceil
\]

Where:

- \(N\) is the required instance count.
- \(R\) is incoming requests per second.
- \(C\) is the sustainable capacity of one instance.
- \(U\) is the target utilization percentage.

Example:

- Incoming traffic: 3,000 requests per second.
- Instance capacity: 400 requests per second.
- Target utilization: 60%.

\[
N =
\left\lceil
\frac{3000}{400 \times 0.60}
\right\rceil
= 13
\]

The result is 13 instances.

The utilization target creates spare capacity for traffic variations. Planning at maximum theoretical utilization leaves little room for unexpected demand.

The calculation assumes that instance capacity is known and that workload distribution is reasonably efficient. Actual production capacity must be established through performance testing.

## 7. Autoscaling Architecture

Autoscaling evaluates workload measurements and applies infrastructure changes according to configured policies.

The implemented decision process is:

Incoming Workload
       |
       v
Resource Monitoring
       |
       v
Metric Validation
       |
       v
Scaling Policy Evaluation
       |
       +----------------------+
       |                      |
       v                      v
High Utilization        Low Utilization
       |                      |
       v                      v
Scale-Out or Scale-Up   Scale-In or Scale-Down
       |                      |
       +----------+-----------+
                  |
                  v
          Capacity Validation
                  |
                  v
          Cost and Limit Check
                  |
                  v
          Scaling Event Record
                  |
                  v
          Updated Infrastructure


7.1 Monitoring metrics
The implementations monitor:
- CPU utilization.
- Memory utilization.
- Incoming requests per second.
- Response latency.
- Error rate.
CPU utilization alone is not sufficient for scaling decisions.

For example, an application may experience high latency because of database contention even when CPU utilization remains low.

Similarly, a memory-intensive workload may require more memory without requiring additional processor capacity.
7.2 Threshold-based decisions
The example policies use the following default thresholds:
Metric	Scaling condition
CPU	Scale when utilization reaches 75%
CPU	Consider reduction at or below 30%
Memory	Scale when utilization reaches 80%
Latency	Scale when latency reaches 250 ms
Target utilization	60%
Minimum instances	2
Maximum instances	10

These values are illustrative policy settings, not universal production thresholds.
7.3 Cooldown periods
A cooldown period prevents repeated scaling operations from occurring too frequently.

Without cooldown controls, a system can repeatedly add and remove instances as measurements fluctuate around a threshold.

This behavior is known as scaling oscillation.

The Python and Java implementations use timestamps to enforce cooldown periods. The JavaScript controller also supports a configurable cooldown interval.

A production system should consider separate scale-out and scale-in thresholds, sustained measurement windows, and different cooldown periods for the two operations.
8. Cost-Aware Scaling
Scaling decisions have direct financial implications.

For horizontal scaling:
\[
Cost_{\text{total}} =
\sum_{i=1}^{n} Cost_i
\]

For vertical scaling, increasing machine resources changes the cost of the existing instance.

The implementations include:
- Monthly instance cost.
- Maximum monthly infrastructure budget.
- Cost validation before selected scaling operations.
- Updated cost records after scaling.
- Infrastructure inventory reporting.
A system should not scale indefinitely simply because resource utilization is high.

If a budget limit prevents scaling, the decision should be recorded and escalated because the service may remain overloaded.

Cost estimation in these programs uses simplified fixed monthly prices. Actual cloud expenditure can include storage, network transfer, database services, reserved capacity, licensing, and variable usage charges.
9. Python Implementation
The Python script uses object-oriented modeling and a simulation-oriented design.
Main components
Component	Responsibility
Machine	Represents an infrastructure instance
Metrics	Validates workload measurements
ScalingPolicy	Stores scaling thresholds and limits
Cluster	Manages active and inactive machines
CapacityPlanner	Calculates required instance capacity
AutoScaler	Evaluates and executes scaling decisions
WorkloadSimulator	Processes workload measurements

Important mechanisms
The Cluster class maintains a collection of machines and calculates aggregate capacity, memory, CPU resources, and expenditure.

The AutoScaler evaluates resource metrics against policy thresholds.

The ScalingType enumeration distinguishes vertical and horizontal operations.

The ScalingEvent dataclass captures the results of scaling operations.

The script also includes:
- Input validation.
- Exception handling.
- Assertions.
- JSON report generation.
- Traffic distribution.
- Capacity estimation.
- Cost calculation.
The simulation is useful for understanding how infrastructure state changes in response to workload measurements.
10. JavaScript Implementation
The JavaScript implementation uses an event-driven architecture.
Main components
Component	Responsibility
Instance	Represents a compute instance
Cluster	Maintains infrastructure state
ScalingPolicy	Defines operational thresholds
CapacityPlanner	Calculates required capacity
AutoscalingController	Evaluates scaling decisions
MonitoringService	Publishes and processes metric events

The implementation uses EventEmitter to separate monitoring from scaling decisions.

A monitoring producer publishes metrics. The monitoring service receives the event and passes the measurements to the autoscaling controller.

The controller emits a scaling event when an infrastructure change occurs.

This architecture reduces direct coupling between monitoring and infrastructure management.

The implementation also uses:
- Map for instance management.
- Set-independent validation and collection operations.
- Promises and asynchronous execution.
- Private class fields.
- Immutable event records.
- Structured JSON reporting.
The asynchronous evaluation method demonstrates how monitoring operations can yield execution to other tasks.

A production controller would also need to integrate infrastructure APIs, retry policies, distributed locks, and durable event processing.
11. C++17 Implementation
The C++ program provides a capacity governance engine using explicit domain structures and resource constraints.
Main components
Component	Responsibility
Instance	Stores machine resource configuration
ResourceMetrics	Validates monitoring measurements
ScalingPolicy	Defines scaling constraints
Cluster	Maintains infrastructure instances
CapacityPlanner	Calculates required capacity
GovernanceEngine	Determines scaling eligibility
ScalingDecision	Stores decision results

The implementation uses STL algorithms to calculate aggregate capacity, infrastructure cost, and instance selection.

The largestActiveInstance() method identifies an appropriate machine for vertical scaling.

The scaleIn() operation selects the least-loaded active machine and transitions it through draining before termination.

The governance engine considers:
- Resource utilization.
- Instance-count limits.
- Vertical resource limits.
- Monthly expenditure.
- Scaling mode.
- Infrastructure availability.
The program uses exceptions to report invalid configurations and unavailable infrastructure.

Its explicit domain modeling makes the resource-management rules suitable for extension into larger infrastructure-control systems.
12. Java 17 Implementation
The Java implementation models infrastructure scaling as an enterprise service.

It separates infrastructure state, scaling policy, capacity planning, scaling decisions, and audit reporting.
Main components
Component	Responsibility
Instance	Encapsulates compute resource state
Cluster	Manages infrastructure inventory
ScalingPolicy	Defines enterprise scaling constraints
CapacityPlanningService	Estimates required infrastructure
ScalingService	Evaluates and executes decisions
ScalingObserver	Receives scaling notifications
ScalingEvent	Records operational decisions

Java records provide immutable representations of metrics, decisions, reports, and audit events.

The ScalingObserver interface supports event notifications without requiring the scaling service to depend on a particular monitoring or logging implementation.

The ScalingService enforces:
- Minimum and maximum instance counts.
- Maximum vertical resources.
- Maximum infrastructure expenditure.
- Cooldown periods.
- Valid state transitions.
- Decision audit history.
The Java implementation illustrates how scaling policies can be integrated into an enterprise service architecture.

The example uses an in-memory cluster. A production implementation would persist state and coordinate concurrent infrastructure operations through transactional services.
13. PostgreSQL Database Architecture
The PostgreSQL implementation provides a relational representation of infrastructure management.
Entity relationships
Organizations
     |
     v
Infrastructure Clusters
     |
     +-------------------+
     |                   |
     v                   v
Compute Instances   Scaling Policies
     |
     v
Resource Metrics
     |
     v
Scaling Decisions
     |
     v
Scaling Events


Database tables
Table	Purpose
organizations	Stores infrastructure owners
infrastructure_clusters	Represents infrastructure environments
compute_instances	Stores individual compute resources
scaling_policies	Stores scaling thresholds and limits
resource_metrics	Stores workload measurements
scaling_decisions	Stores evaluated scaling operations
scaling_events	Maintains infrastructure change history

Database mechanisms
Primary keys and foreign keys

These enforce entity identity and relationships between infrastructure records.

Check constraints

These prevent invalid CPU percentages, memory values, instance limits, and infrastructure costs.

Enumerated types

These restrict scaling modes, infrastructure states, actions, and decision statuses to supported values.

Indexes

Indexes support cluster-based instance retrieval, metric history searches, and scaling-event reporting.

Generated columns

The capacity_rps column derives nominal instance capacity from CPU cores.

Triggers

Policy validation prevents inconsistent scaling thresholds. Instance-state validation restricts invalid state transitions.

Functions

The capacity and cost functions provide reusable calculations.

Procedures

The evaluate_scaling procedure records a policy-based scaling decision. The execute_horizontal_scaling procedure performs approved horizontal changes.

Transactions

Provisioning or termination operations and their audit records execute within the caller's transaction.

The database separates decision recording from infrastructure execution. Actual cloud provisioning still requires an external infrastructure-management service.
14. Infrastructure State Management
A compute instance can move through the following states:
Current state	Allowed next state
ACTIVE	DRAINING
ACTIVE	FAILED
DRAINING	INACTIVE
DRAINING	FAILED
FAILED	ACTIVE

The draining state is important during horizontal scale-in.

An instance should not be terminated while it is still processing active requests.

A production implementation should wait for outstanding requests to complete, remove the instance from load-balancer registration, and verify that termination is safe.

The example models the state transition but does not implement real network-level traffic draining.
15. Failure Conditions and Edge Cases
Condition	Required handling
Negative incoming traffic	Reject invalid metrics
Zero active instances	Report unavailable infrastructure
Maximum instance count reached	Reject further scale-out
Minimum instance count reached	Prevent further scale-in
Vertical resource maximum reached	Reject further scale-up
Budget exceeded	Record rejected scaling decision
Invalid resource percentage	Reject measurements
Cooldown active	Delay additional scaling
Instance failure	Remove failed capacity from active calculations
No available capacity	Report inability to distribute workload
Concurrent scaling requests	Serialize infrastructure changes

A critical production consideration is that monitoring measurements can become outdated between evaluation and execution.

A scaling decision must therefore revalidate infrastructure state immediately before applying the operation.
16. Performance and Reliability Considerations
16.1 Stateless application design
Horizontal scaling is easier when application instances do not depend on local persistent session state.

Sessions, shared application data, and uploaded files should be managed through appropriately shared services.
16.2 Database bottlenecks
Increasing application instances does not automatically increase database capacity.

A horizontally scaled application may overload its database through:
- Excessive concurrent connections.
- Expensive queries.
- Lock contention.
- Insufficient indexes.
- Increased transaction volume.
Database connection pooling, query optimization, caching, and database capacity planning must be considered separately.
16.3 Load balancing
Traffic distribution should account for:
- Instance health.
- Available capacity.
- Request duration.
- Network conditions.
- Session affinity requirements.
- Failed instance detection.
The capacity-weighted distribution used in the implementations is a simplified model. Real load balancers use health checks and more sophisticated scheduling strategies.
16.4 High availability
Horizontal scaling can improve availability by distributing workload across independent instances.

It does not automatically provide fault tolerance.

Infrastructure availability also depends on failure domains, network dependencies, storage replication, database availability, and service discovery.
16.5 Monitoring
Operational monitoring should retain historical measurements to identify workload trends and support capacity forecasts.

Scaling decisions should be auditable so that operators can identify why infrastructure changed and whether the resulting capacity improvement was effective.
17. Running the Implementations
Python
Requirements: Python 3.10 or later.
- Save the first source block as scalability.py.
- Run python scalability.py.
- The program executes assertions and demonstrates vertical and horizontal scaling.
- A JSON report is written to scalability_report.json.
JavaScript
Requirements: Node.js 18 or later.
- Save the second source block as scalability.js.
- Run node scalability.js.
- The program processes monitoring events asynchronously.
- A JSON report is written to scalability_report.json.
C++17
Requirements: A C++17-compatible compiler.
- Save the third source block as scalability.cpp.
- Compile using g++ -std=c++17 -O2 -Wall -Wextra -pedantic scalability.cpp -o scalability.
- Run ./scalability on Linux or macOS.
- On Windows, run scalability.exe.
Java 17
Requirements: JDK 17.
- Save the fourth source block as ScalabilityEnterprise.java.
- Compile using javac ScalabilityEnterprise.java.
- Run using java ScalabilityEnterprise.
PostgreSQL
Requirements: PostgreSQL 14 or later.
- Save the fifth source block as scalability.sql.
- Execute using psql -d your_database -f scalability.sql.
- The script creates the scalability schema and its database objects.
- Sample infrastructure, policies, metrics, and scaling decisions are inserted automatically.
The script uses transactional database operations. It should be executed in a dedicated development database because it creates schema objects and sample records.
18. Implementation Limitations
The five implementations are executable educational models of infrastructure scaling. They do not directly provision cloud resources.

The following production capabilities are outside their scope:
- Real cloud-provider API integration.
- Kubernetes deployment and replica management.
- Distributed consensus and leader election.
- Real load-balancer configuration.
- Persistent distributed locks.
- Predictive autoscaling.
- Multi-region traffic management.
- Actual network-level instance draining.
- Cloud-provider billing integration.
- Distributed tracing and production alerting.
The capacity calculations also assume simplified workload characteristics. Real systems require benchmark-derived capacity measurements and continuous verification under representative traffic.
19. Practical Engineering Implications
Vertical and horizontal scaling address different infrastructure constraints.

Vertical scaling increases the resources available to an individual machine. Horizontal scaling increases the number of machines participating in workload processing.

Effective scalability engineering requires more than increasing CPU, memory, or instance count. It requires accurate workload measurement, realistic capacity planning, traffic distribution, infrastructure state management, cost controls, and reliable execution of scaling decisions.

The implementations demonstrate how these responsibilities can be separated into resource models, monitoring systems, policy engines, capacity-planning services, audit records, and database operations.
