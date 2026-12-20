# Cloud-Native Service Readiness and Resilience Evaluator

## 1. Project overview

Day 113 studies **Cloud-Native Engineering** through five independent implementations: Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A service-readiness model that evaluates cloud-native operational capabilities alongside measurable elasticity and recovery targets.

## 2. Learning objectives

- Learn and apply managed cloud services.
- Learn and apply autoscaling.
- Learn and apply multi-zone design.
- Learn and apply cloud identity.
- Learn and apply observability.
- Learn and apply resilience patterns.
- Learn and apply data residency.
- Learn and apply cost governance.
- Convert platform requirements into numeric thresholds and verifiable controls.
- Validate inputs and produce repeatable decisions.
- Keep business rules consistent across programming languages.
- Store check-level evidence and produce a database report.
- Explain the limits of a sample assessment before using it in production.

## 3. Problem statement and sample scenario

Cloud-native systems use managed platform capabilities and automation to operate reliably at changing demand. Moving an application to a cloud provider alone does not make it cloud-native; service boundaries, failure handling, data protection, observability, and cost controls still need deliberate engineering.

**Scenario:** An order-processing service is reviewed for multi-zone resilience, autoscaling, dependency recovery, observability, managed data services, and monthly cost guardrails.

The sample values are training data. Replace them with current outputs from platform inspection, automated tests, or a documented engineering review before making a release decision.

## 4. Assessment model

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls record whether a stated engineering practice has been verified.

| Check | Sample measurement | Result | Explanation |
|---|---:|---|---|
| maximum_autoscaling_instances | 8 >= 5 | PASS | The configured scale range should support forecast peak demand with headroom. |
| dependency_recovery_seconds | 42 <= 60 | PASS | The service should recover from a transient dependency failure within the agreed budget. |
| monthly_cost_estimate | 12800 <= 15000 | PASS | The design should remain within the approved cost envelope under the stated workload. |
| availability_zones_used | 2 >= 2 | PASS | Critical components should span independent failure zones where supported. |
| managed_database_backup_and_restore_verified | evidence check | PASS | Confirm managed backup retention and perform restoration exercises. |
| autoscaling_signal_is_meaningful | evidence check | PASS | Scale on suitable workload signals rather than CPU alone when CPU is not the limiting resource. |
| timeouts_retries_and_backoff_configured | evidence check | PASS | Use bounded timeouts, capped retries, and backoff to avoid retry storms. |
| logs_metrics_and_traces_correlated | evidence check | PASS | Use consistent service identity and trace context across dependencies. |
| data_residency_and_region_constraints_reviewed | evidence check | FAIL | Validate data location, cross-region transfer, and service availability obligations. |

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
| `day_113_cloud_native_engineering.py` | Python implementation with validation and JSON results. |
| `day_113_cloud_native_engineering.js` | Node.js implementation with equivalent rules. |
| `day_113_cloud_native_engineering.cpp` | C++17 implementation using typed structures. |
| `day_113_cloud_native_engineering.java` | Java 17 implementation using records and collections. |
| `day_113_cloud_native_engineering.sql` | PostgreSQL schema, constraints, sample evidence, function, and view. |
| `README.md` | Concepts, execution instructions, assumptions, and exercises. |

## 7. How to run

Run the following commands from this directory.

**Python 3.9+**
```bash
python day_113_cloud_native_engineering.py
```

**Node.js 18+**
```bash
node day_113_cloud_native_engineering.js
```

**C++17**
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_cloud_native_engineering.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_cloud_native_engineering.cpp -o assessment.exe
.\assessment.exe
```

**Java 17**
```bash
javac day_113_cloud_native_engineering.java
java Day113CloudNativeEngineering
```

**PostgreSQL 14+**
```bash
psql -U postgres -d learning_db -f day_113_cloud_native_engineering.sql
```

Inspect the report:
```sql
SELECT * FROM day_113_cloud_native_engineering.assessment_report;
```

Inspect individual findings:
```sql
SELECT check_type, check_name, passed, rationale
FROM day_113_cloud_native_engineering.checks ORDER BY check_type, check_name;
```

Run the stored function:
```sql
SELECT result.*
FROM day_113_cloud_native_engineering.assessments a
CROSS JOIN LATERAL day_113_cloud_native_engineering.evaluate(a.id) result
WHERE a.subject = 'Production platform review';
```

The SQL script uses a stable sample subject and named-check upserts. Running it again refreshes the sample rather than duplicating it.

## 8. Expected sample result

The sample passes **8 of 9 checks**, giving **88.89%** and status **ACTION_REQUIRED**. The four application implementations and the SQL report should agree on the counts and score.

- **data_residency_and_region_constraints_reviewed:** Validate data location, cross-region transfer, and service availability obligations.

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

Cloud-provider features and prices vary. The sample values are planning inputs and must be replaced with provider-specific measurements, contractual terms, and workload tests.

The sample model uses equal weights and self-reported evidence. A production review should retain evidence sources, timestamps, owner identity, approvals, exception expiry, and remediation deadlines. Critical failures should be release-blocking regardless of the overall percentage. Provider-specific behavior, cluster configuration, and runtime state must be verified independently.

## 13. Further work

Connect the assessment to approved platform APIs and scanners, preserve links to evidence, add exception workflows, track trends, and schedule periodic reassessment. Use least-privilege service identities and keep credentials outside source code.

## 14. Expected outcome

After Day 113, you should be able to explain cloud-native engineering, implement a repeatable assessment in five technologies, interpret failed checks, and state what further evidence is needed before relying on the result.
