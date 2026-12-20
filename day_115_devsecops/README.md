# DevSecOps Pipeline Security Gate Evaluator

## 1. Overview

Day 115 covers **DevSecOps** with six files: four standalone implementations in Python, JavaScript, C++17, and Java 17, a PostgreSQL evidence store, and this guide.

A pipeline release gate that combines security and quality metrics with verifiable supply-chain controls.

## 2. Learning objectives

- Understand shift-left security.
- Understand SAST.
- Understand DAST.
- Understand software composition analysis.
- Understand secret scanning.
- Understand SBOM.
- Understand artifact signing.
- Understand policy gates.
- Understand security exceptions.
- Convert platform requirements into measurable checks.
- Record evidence and explain failed checks.
- Apply validation before evaluating a plan or pipeline.
- Keep the same decision logic across different languages.
- Distinguish a useful learning model from an actual production platform integration.

## 3. Problem and example scenario

DevSecOps integrates security into planning, coding, building, testing, and release. A pipeline is not secure merely because scanners run; findings need severity thresholds, ownership, remediation, artifact integrity, and release decisions that are enforced consistently.

**Example:** A release pipeline is assessed before production deployment. It records critical findings, test pass percentage, open dependency vulnerabilities, and whether SAST, secret scanning, SBOM creation, artifact signing, and protected-branch approvals are enforced.

The example data is intentionally static. It demonstrates the assessment method, not a live inspection of infrastructure or a real pipeline.

## 4. Assessment logic

Each metric contains a name, an observed value, an allowed operator, a target, and a rationale. Each control has a boolean result and an explanation.

| Check | Sample | Result | Explanation |
|---|---:|---|---|
| unresolved_critical_security_findings | 0 == 0 | PASS | Critical security findings must block a release unless an approved emergency exception exists. |
| automated_test_pass_pct | 98 >= 95 | PASS | The build should meet the agreed automated test pass threshold. |
| unresolved_high_dependency_vulnerabilities | 2 == 0 | FAIL | High-risk vulnerable dependencies require remediation or a documented exception. |
| build_provenance_coverage_pct | 100 >= 100 | PASS | Released artifacts should be traceable to a controlled source revision and build process. |
| static_application_security_testing_enabled | evidence | PASS | Run and triage static application security testing in the pipeline. |
| secret_scanning_enabled | evidence | PASS | Detect credentials before they enter repository history or artifacts. |
| software_bill_of_materials_generated | evidence | PASS | Generate and retain an SBOM for each release artifact. |
| release_artifacts_signed_and_verified | evidence | FAIL | Sign build outputs and verify signatures before deployment. |
| branch_protection_and_required_reviews_enabled | evidence | PASS | Require controlled review and status checks before protected branch changes. |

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
| `day_115_devsecops.py` | Python assessment with JSON output. |
| `day_115_devsecops.js` | Node.js equivalent assessment. |
| `day_115_devsecops.cpp` | C++17 implementation using typed structures. |
| `day_115_devsecops.java` | Java 17 implementation using records. |
| `day_115_devsecops.sql` | PostgreSQL tables, constraints, evaluation function, and report view. |
| `README.md` | Concepts, commands, tests, and limitations. |

## 7. Run instructions

**Python 3.9+:**
```bash
python day_115_devsecops.py
```

**Node.js 18+:**
```bash
node day_115_devsecops.js
```

**C++17:**
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_devsecops.cpp -o assessment
./assessment
```

**Windows PowerShell:**
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_devsecops.cpp -o assessment.exe
.\assessment.exe
```

**Java 17:**
```bash
javac day_115_devsecops.java
java Day115Devsecops
```

**PostgreSQL 14+:**
```bash
psql -U postgres -d learning_db -f day_115_devsecops.sql
```

Inspect the report and failed checks:
```sql
SELECT * FROM day_115_devsecops.report;
SELECT check_name, passed, rationale FROM day_115_devsecops.checks ORDER BY check_name;
```

The SQL sample uses an upsert so re-running the script refreshes the sample evidence rather than adding duplicate check rows.

## 8. Expected result

The sample passes **7 of 9 checks**, scoring **77.78%**. The expected decision is **ACTION_REQUIRED**. The language implementations and SQL report should agree.

- **unresolved_high_dependency_vulnerabilities:** High-risk vulnerable dependencies require remediation or a documented exception.
- **release_artifacts_signed_and_verified:** Sign build outputs and verify signatures before deployment.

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

The evaluator records reported pipeline evidence; it does not execute scanners or attest an artifact. Tool coverage, false positives, severity policy, and signing-key custody require separate review.

The sample evaluator does not provision infrastructure, configure a cluster, execute pipeline scanners, or attest releases. Use outputs from real tools and preserve evidence links, timestamps, owners, approvals, and exception expiry. Do not place cloud credentials, deployment tokens, or signing keys in these files.

## 13. Further work

Add real plan or pipeline integrations, policy severity, exception approvals, evidence retention, trend reporting, and scheduled reassessment. Enforce critical rules as gates rather than relying only on an aggregate score.

## 14. Expected outcome

After Day 115, you should be able to explain devsecops, implement a repeatable evidence check across five technologies, identify a failed control, and describe the evidence required before approving a real change.
