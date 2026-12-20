# Container Image and Runtime Configuration Assessor

## 1. Project overview

Day 111 studies **Containerization** through five independent implementations: Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A container release assessment combining image measurements with runtime-hardening controls.

## 2. Learning objectives

- Learn and apply container images.
- Learn and apply layers and registries.
- Learn and apply Dockerfile design.
- Learn and apply multi-stage builds.
- Learn and apply non-root execution.
- Learn and apply read-only filesystems.
- Learn and apply health checks.
- Learn and apply image provenance.
- Convert platform requirements into numeric thresholds and verifiable controls.
- Validate inputs and produce repeatable decisions.
- Keep business rules consistent across programming languages.
- Store check-level evidence and produce a database report.
- Explain the limits of a sample assessment before using it in production.

## 3. Problem statement and sample scenario

A container packages an application with its runtime dependencies, but a poorly constructed image can include unnecessary packages, run with excessive privilege, expose secrets, or lack health checks. Image provenance and runtime configuration must be treated as part of the software supply chain.

**Scenario:** A Node.js service image is being prepared for release. The review checks vulnerability counts, image freshness, pinned identity, non-root execution, read-only filesystem configuration, and health-check evidence.

The sample values are training data. Replace them with current outputs from platform inspection, automated tests, or a documented engineering review before making a release decision.

## 4. Assessment model

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls record whether a stated engineering practice has been verified.

| Check | Sample measurement | Result | Explanation |
|---|---:|---|---|
| critical_vulnerabilities | 0 == 0 | PASS | No unresolved critical image vulnerability should be accepted by the standard release gate. |
| high_vulnerabilities | 2 == 0 | FAIL | High-severity findings need remediation or formally approved, time-bound exceptions. |
| image_age_days | 12 <= 30 | PASS | Images should be rebuilt regularly to incorporate base-image and package updates. |
| image_layers_mb | 185 <= 250 | PASS | A sensible image-size budget reduces transfer time and unnecessary software. |
| base_image_pinned_by_digest | evidence check | PASS | Use an immutable image digest so builds do not silently change when a tag moves. |
| container_runs_as_non_root | evidence check | PASS | Avoid running application processes with root privileges. |
| read_only_root_filesystem_enabled | evidence check | PASS | Make the root filesystem read-only where the workload permits it. |
| health_check_defined | evidence check | PASS | Expose a meaningful health signal for runtime supervision. |
| secrets_excluded_from_image | evidence check | FAIL | Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments. |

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
| `day_111_containerization.py` | Python implementation with validation and JSON results. |
| `day_111_containerization.js` | Node.js implementation with equivalent rules. |
| `day_111_containerization.cpp` | C++17 implementation using typed structures. |
| `day_111_containerization.java` | Java 17 implementation using records and collections. |
| `day_111_containerization.sql` | PostgreSQL schema, constraints, sample evidence, function, and view. |
| `README.md` | Concepts, execution instructions, assumptions, and exercises. |

## 7. How to run

Run the following commands from this directory.

**Python 3.9+**
```bash
python day_111_containerization.py
```

**Node.js 18+**
```bash
node day_111_containerization.js
```

**C++17**
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_containerization.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_containerization.cpp -o assessment.exe
.\assessment.exe
```

**Java 17**
```bash
javac day_111_containerization.java
java Day111Containerization
```

**PostgreSQL 14+**
```bash
psql -U postgres -d learning_db -f day_111_containerization.sql
```

Inspect the report:
```sql
SELECT * FROM day_111_containerization.assessment_report;
```

Inspect individual findings:
```sql
SELECT check_type, check_name, passed, rationale
FROM day_111_containerization.checks ORDER BY check_type, check_name;
```

Run the stored function:
```sql
SELECT result.*
FROM day_111_containerization.assessments a
CROSS JOIN LATERAL day_111_containerization.evaluate(a.id) result
WHERE a.subject = 'Production platform review';
```

The SQL script uses a stable sample subject and named-check upserts. Running it again refreshes the sample rather than duplicating it.

## 8. Expected sample result

The sample passes **7 of 9 checks**, giving **77.78%** and status **ACTION_REQUIRED**. The four application implementations and the SQL report should agree on the counts and score.

- **high_vulnerabilities:** High-severity findings need remediation or formally approved, time-bound exceptions.
- **secrets_excluded_from_image:** Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments.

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

The evaluator does not build or scan an image. Vulnerability counts and runtime settings must come from a trusted image scanner and runtime inspection.

The sample model uses equal weights and self-reported evidence. A production review should retain evidence sources, timestamps, owner identity, approvals, exception expiry, and remediation deadlines. Critical failures should be release-blocking regardless of the overall percentage. Provider-specific behavior, cluster configuration, and runtime state must be verified independently.

## 13. Further work

Connect the assessment to approved platform APIs and scanners, preserve links to evidence, add exception workflows, track trends, and schedule periodic reassessment. Use least-privilege service identities and keep credentials outside source code.

## 14. Expected outcome

After Day 111, you should be able to explain containerization, implement a repeatable assessment in five technologies, interpret failed checks, and state what further evidence is needed before relying on the result.
