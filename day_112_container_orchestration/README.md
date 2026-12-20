# Kubernetes Workload Deployment Readiness Evaluator

## 1. Project overview

Day 112 studies **Container Orchestration** through five independent implementations: Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A Kubernetes deployment-readiness evaluator using workload metrics and cluster-control evidence.

## 2. Learning objectives

- Learn and apply Kubernetes control plane.
- Learn and apply pods and deployments.
- Learn and apply services.
- Learn and apply readiness and liveness probes.
- Learn and apply resource requests and limits.
- Learn and apply RBAC.
- Learn and apply network policies.
- Learn and apply pod disruption budgets.
- Convert platform requirements into numeric thresholds and verifiable controls.
- Validate inputs and produce repeatable decisions.
- Keep business rules consistent across programming languages.
- Store check-level evidence and produce a database report.
- Explain the limits of a sample assessment before using it in production.

## 3. Problem statement and sample scenario

Orchestrators schedule containers across nodes and manage service discovery, scaling, health, and rollout. A workload can still fail when replicas are insufficient, resource requests are missing, probes are absent, or network and identity permissions are too broad.

**Scenario:** A customer API is deployed to a Kubernetes cluster. The release review examines replicas, unavailable pods, resource-limit coverage, readiness probes, RBAC, network policy, and disruption protection.

The sample values are training data. Replace them with current outputs from platform inspection, automated tests, or a documented engineering review before making a release decision.

## 4. Assessment model

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls record whether a stated engineering practice has been verified.

| Check | Sample measurement | Result | Explanation |
|---|---:|---|---|
| desired_replicas | 3 >= 3 | PASS | The workload should have the minimum number of replicas required by its availability design. |
| unavailable_replicas | 0 == 0 | PASS | The rollout should not leave replicas unavailable at the assessment point. |
| containers_with_resource_limits_pct | 92 >= 100 | FAIL | All production containers should have resource limits to constrain noisy-neighbour effects. |
| readiness_probe_coverage_pct | 100 >= 100 | PASS | Traffic should be sent only to pods that have passed readiness checks. |
| service_accounts_use_least_privilege | evidence check | PASS | Avoid default or broadly privileged service accounts. |
| network_policies_restrict_traffic | evidence check | FAIL | Define allowed ingress and egress paths between namespaces and workloads. |
| pod_security_context_configured | evidence check | PASS | Set non-root execution and drop unnecessary Linux capabilities. |
| pod_disruption_budget_defined | evidence check | PASS | Protect minimum service capacity during voluntary disruptions. |
| rolling_update_and_rollback_tested | evidence check | PASS | Verify rollout health checks and a tested rollback path. |

Score = passed checks divided by total checks, multiplied by 100. The status is PASS only when every check passes. Any failed check produces ACTION_REQUIRED. Maturity labels are STRONG (90% or higher), DEVELOPING (75% to below 90%), and AT_RISK (below 75%). A percentage score must not hide or overrule a critical control failure.

## 5. Architecture and execution flow

```text
Platform configuration and evidence
                |
                v
          Input validation
                |
                v
   Metric comparisons and control checks
                |
                v
       Findings and score calculation
                |
                v
      PASS / ACTION_REQUIRED decision
                |
                v
       Remediation action list
                |
                v
      CLI output or SQL report
```

The Python, JavaScript, C++, and Java programs evaluate the sample locally without third-party packages. PostgreSQL stores individual checks and exposes a scoring function and reporting view.

## 6. Files in this folder

| File | Purpose |
|---|---|
| `day_112_container_orchestration.py` | Python implementation with validation and JSON results. |
| `day_112_container_orchestration.js` | Node.js implementation with equivalent rules. |
| `day_112_container_orchestration.cpp` | C++17 implementation using typed structures. |
| `day_112_container_orchestration.java` | Java 17 implementation using records and collections. |
| `day_112_container_orchestration.sql` | PostgreSQL schema, constraints, sample evidence, function, and view. |
| `README.md` | Concepts, execution instructions, assumptions, and exercises. |

## 7. How to run

Run the following commands from this directory.

**Python 3.9+**
```bash
python day_112_container_orchestration.py
```

**Node.js 18+**
```bash
node day_112_container_orchestration.js
```

**C++17**
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_container_orchestration.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_container_orchestration.cpp -o assessment.exe
.\assessment.exe
```

**Java 17**
```bash
javac day_112_container_orchestration.java
java Day112ContainerOrchestration
```

**PostgreSQL 14+**
```bash
psql -U postgres -d learning_db -f day_112_container_orchestration.sql
```

Inspect the report:
```sql
SELECT * FROM day_112_container_orchestration.assessment_report;
```

Inspect individual findings:
```sql
SELECT check_type, check_name, passed, rationale
FROM day_112_container_orchestration.checks ORDER BY check_type, check_name;
```

Run the stored function:
```sql
SELECT result.*
FROM day_112_container_orchestration.assessments a
CROSS JOIN LATERAL day_112_container_orchestration.evaluate(a.id) result
WHERE a.subject = 'Production platform review';
```

The SQL script uses a stable sample subject and named-check upserts. Running it again refreshes the sample rather than duplicating it.

## 8. Expected sample result

The sample passes **7 of 9 checks**, giving **77.78%** and status **ACTION_REQUIRED**. The four application implementations and the SQL report should agree on the counts and score.

- **containers_with_resource_limits_pct:** All production containers should have resource limits to constrain noisy-neighbour effects.
- **network_policies_restrict_traffic:** Define allowed ingress and egress paths between namespaces and workloads.

## 9. Validation and error handling

The applications reject an empty subject, missing rule/control collections, unsupported operators, non-finite metric values, and non-boolean control results. SQL constraints enforce valid check types, numeric evidence for metric rows, allowed comparison operators, uniqueness of named checks, and consistency between a metric comparison and its stored result.

Process exit codes are: 0 for PASS, 2 for ACTION_REQUIRED, and 1 for invalid input or an execution error.

## 10. Testing exercises

1. Change one failed metric to meet its target and verify that the score increases.
2. Make a passing metric fail and confirm that a remediation item is reported.
3. Change a passing control to false and compare language outputs.
4. Add a new metric and its evidence row in SQL.
5. Run the SQL file twice and verify that the sample rows are updated, not duplicated.
6. Create a separate assessment and compare its report with the sample.

## 11. Complexity

Let (m) be the number of metric rules and (c) the number of controls. Evaluation requires (O(m+c)) time because every check is visited once. Application memory is (O(m+c)) for retained findings. The database stores (O(m+c)) evidence rows per assessment and processes those rows when evaluating one assessment.

## 12. Limitations and engineering cautions

This is a configuration review model, not a Kubernetes API client. Cluster state, admission policies, and effective permissions must be verified against the live cluster.

The sample model uses equal weights and self-reported evidence. A production review should retain evidence sources, timestamps, owner identity, approvals, exception expiry, and remediation deadlines. Critical failures should be release-blocking regardless of the overall percentage. Provider-specific behavior, cluster configuration, and runtime state must be verified independently.

## 13. Further work

Connect the assessment to approved platform APIs and scanners, preserve links to evidence, add exception workflows, track trends, and schedule periodic reassessment. Use least-privilege service identities and keep credentials outside source code.

## 14. Expected outcome

After Day 112, you should be able to explain container orchestration, implement a repeatable assessment in five technologies, interpret failed checks, and state what further evidence is needed before relying on the result.
