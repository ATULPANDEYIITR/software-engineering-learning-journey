# Infrastructure Plan and Policy Compliance Evaluator

## 1. Overview

Day 114 covers **Infrastructure as Code** with six files: four standalone implementations in Python, JavaScript, C++17, and Java 17, a PostgreSQL evidence store, and this guide.

A pre-apply infrastructure plan assessment that reports policy violations and control gaps.

## 2. Learning objectives

- Understand declarative infrastructure.
- Understand Terraform plan and apply.
- Understand state files.
- Understand state locking.
- Understand policy as code.
- Understand drift detection.
- Understand module version pinning.
- Understand change review.
- Convert platform requirements into measurable checks.
- Record evidence and explain failed checks.
- Apply validation before evaluating a plan or pipeline.
- Keep the same decision logic across different languages.
- Distinguish a useful learning model from an actual production platform integration.

## 3. Problem and example scenario

Infrastructure as Code (IaC) makes infrastructure repeatable, reviewable, and testable. A plan can still create public storage, omit encryption, grant broad administration rights, contain secrets, or drift from the approved declaration. Policy checks should run before changes are applied.

**Example:** A Terraform-style infrastructure plan for a production environment is reviewed. The assessment checks public exposure, encryption, unapproved changes, drift, peer review, state protection, and secret scanning.

The example data is intentionally static. It demonstrates the assessment method, not a live inspection of infrastructure or a real pipeline.

## 4. Assessment logic

Each metric contains a name, an observed value, an allowed operator, a target, and a rationale. Each control has a boolean result and an explanation.

| Check | Sample | Result | Explanation |
|---|---:|---|---|
| public_storage_resources | 1 == 0 | FAIL | Public storage resources should be explicitly approved and protected by access policy. |
| unencrypted_resources | 0 == 0 | PASS | Data stores and communication paths must use the required encryption controls. |
| unapproved_changes | 1 == 0 | FAIL | Every infrastructure change must be linked to an authorized review and change record. |
| drifted_resources | 3 == 0 | FAIL | Unexpected live changes should be reconciled before the next deployment. |
| plan_reviewed_before_apply | evidence | PASS | Review the generated plan before making infrastructure changes. |
| policy_as_code_checks_enabled | evidence | PASS | Evaluate security and compliance rules automatically in the pipeline. |
| remote_state_encrypted_and_locked | evidence | PASS | Protect state confidentiality and prevent concurrent state corruption. |
| secret_scanning_enabled_for_templates | evidence | FAIL | Detect embedded credentials and sensitive values before a plan is applied. |
| module_versions_are_pinned | evidence | PASS | Pin reusable module versions to make infrastructure changes reproducible. |

Score = passed checks / total checks * 100. PASS requires every check to pass. Otherwise the result is ACTION_REQUIRED. The score is a summary only. A critical failure should block a release or require a documented risk decision even when the percentage is high.

## 5. Workflow and architecture

```text
Infrastructure plan or pipeline evidence
                  |
                  v
             Input validation
                  |
                  v
       Metric comparisons and controls
                  |
                  v
          Findings and score
                  |
                  v
         PASS / ACTION_REQUIRED
                  |
                  v
          Remediation actions
                  |
                  v
         CLI output / SQL report
```

## 6. Files

| File | Purpose |
|---|---|
| `day_114_infrastructure_as_code.py` | Python assessment with JSON output. |
| `day_114_infrastructure_as_code.js` | Node.js equivalent assessment. |
| `day_114_infrastructure_as_code.cpp` | C++17 implementation using typed structures. |
| `day_114_infrastructure_as_code.java` | Java 17 implementation using records. |
| `day_114_infrastructure_as_code.sql` | PostgreSQL tables, constraints, evaluation function, and report view. |
| `README.md` | Concepts, commands, tests, and limitations. |

## 7. Run instructions

**Python 3.9+:**
```bash
python day_114_infrastructure_as_code.py
```

**Node.js 18+:**
```bash
node day_114_infrastructure_as_code.js
```

**C++17:**
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_infrastructure_as_code.cpp -o assessment
./assessment
```

**Windows PowerShell:**
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_infrastructure_as_code.cpp -o assessment.exe
.\assessment.exe
```

**Java 17:**
```bash
javac day_114_infrastructure_as_code.java
java Day114InfrastructureAsCode
```

**PostgreSQL 14+:**
```bash
psql -U postgres -d learning_db -f day_114_infrastructure_as_code.sql
```

Inspect the report and failed checks:
```sql
SELECT * FROM day_114_infrastructure_as_code.report;
SELECT check_name, passed, rationale FROM day_114_infrastructure_as_code.checks ORDER BY check_name;
```

The SQL sample uses an upsert so re-running the script refreshes the sample evidence rather than adding duplicate check rows.

## 8. Expected result

The sample passes **5 of 9 checks**, scoring **55.56%**. The expected decision is **ACTION_REQUIRED**. The language implementations and SQL report should agree.

- **public_storage_resources:** Public storage resources should be explicitly approved and protected by access policy.
- **unapproved_changes:** Every infrastructure change must be linked to an authorized review and change record.
- **drifted_resources:** Unexpected live changes should be reconciled before the next deployment.
- **secret_scanning_enabled_for_templates:** Detect embedded credentials and sensitive values before a plan is applied.

## 9. Validation and error handling

Inputs must contain an assessment subject, at least one rule and one control, supported comparison operators, finite numeric metric values, and explicit boolean control results. SQL constraints validate check type, the shape of metric or control evidence, comparison operators, and uniqueness of check names within an assessment.

The console programs use exit code 0 for PASS, 2 for ACTION_REQUIRED, and 1 for invalid data or execution errors.

## 10. Exercises

1. Adjust a failed metric to meet its threshold and compare the score.
2. Introduce a failed control and confirm that a remediation is reported.
3. Try an unsupported operator and a non-finite metric.
4. Add another check in each language and in the SQL sample data.
5. Re-run the SQL script and confirm that named checks are updated rather than duplicated.

## 11. Complexity

For (m) metric checks and (c) control checks, evaluation takes (O(m+c)) time and (O(m+c)) memory for the findings. The database stores (O(m+c)) evidence rows per assessment and processes those rows when calculating the report.

## 12. Limitations and safe use

This assessment uses sample plan findings. It does not parse HCL, contact a cloud provider, or apply infrastructure. Validate the actual plan, provider configuration, and state backend before deployment.

The sample evaluator does not provision infrastructure, configure a cluster, execute pipeline scanners, or attest releases. Use outputs from real tools and preserve evidence links, timestamps, owners, approvals, and exception expiry. Do not place cloud credentials, deployment tokens, or signing keys in these files.

## 13. Further work

Add real plan or pipeline integrations, policy severity, exception approvals, evidence retention, trend reporting, and scheduled reassessment. Enforce critical rules as gates rather than relying only on an aggregate score.

## 14. Expected outcome

After Day 114, you should be able to explain infrastructure as code, implement a repeatable evidence check across five technologies, identify a failed control, and describe the evidence required before approving a real change.
