# Architecture Quality and Decision Review Scorecard

## 1. Overview

Day 118 covers **Software Architecture Review**. This folder provides a complete assessment in Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A review scorecard that records measurable architecture indicators and evidence-backed review controls.

## 2. Learning objectives

- Understand and apply architecture drivers.
- Understand and apply quality attributes.
- Understand and apply trade-off analysis.
- Understand and apply ADRs.
- Understand and apply failure-mode analysis.
- Understand and apply security boundaries.
- Understand and apply evolution and migration.
- Understand and apply operational ownership.
- Convert an engineering requirement into a measurable threshold or verifiable control.
- Validate evidence before calculating a decision.
- Keep business rules consistent across languages.
- Store check-level results and query an auditable database report.
- Explain the limitations of a scorecard before using it in a production decision.

## 3. Problem and scenario

An architecture review tests whether a system structure supports its business and technical requirements. It should consider quality attributes, boundaries, data ownership, failure modes, security, operations, and migration risk rather than treating one diagram or technology choice as proof of quality.

**Scenario:** A team reviews a service-oriented order platform before expanding to more regions. Reviewers score modularity, capacity headroom, single points of failure, ADR coverage, security, operational ownership, and migration readiness.

This is an educational assessment with static sample data. It does not connect to a live production environment.

## 4. Assessment rules

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls document whether a practice has been verified.

| Check | Sample value | Result | Rationale |
|---|---:|---|---|
| modularity_review_score | 4 >= 4 | PASS | The design should have clear boundaries and manageable dependency direction. |
| peak_capacity_headroom_pct | 30 >= 25 | PASS | Capacity planning should leave an agreed margin above expected peak demand. |
| unmitigated_critical_single_points | 1 == 0 | FAIL | Critical single points of failure must be removed or formally accepted with compensating controls. |
| architecture_decision_record_coverage_pct | 90 >= 90 | PASS | Material architectural decisions should have a recorded context, choice, and consequences. |
| quality_attributes_prioritized | evidence check | PASS | Rank availability, security, performance, cost, and maintainability for the actual workload. |
| security_and_threat_model_reviewed | evidence check | PASS | Include trust boundaries, sensitive data, and threat mitigations in the review. |
| migration_and_rollback_path_documented | evidence check | FAIL | Document a staged migration, compatibility plan, and safe rollback approach. |
| operational_ownership_defined | evidence check | PASS | Assign responsibility for alerts, upgrades, incident response, and service lifecycle. |

Score = passed checks divided by total checks multiplied by 100. PASS requires all checks to pass. Otherwise the result is ACTION_REQUIRED. A score is a summary, not a substitute for reviewing the criticality of each failed item.

## 5. Design and data flow

```text
Measurements and engineering evidence
                 |
                 v
            Input validation
                 |
                 v
    Metric thresholds + control review
                 |
                 v
        Findings and score
                 |
                 v
    PASS / ACTION_REQUIRED decision
                 |
                 v
       Remediation recommendations
                 |
                 v
       CLI output or SQL report
```

Each programming-language version is a standalone CLI program. PostgreSQL stores the assessment and individual checks and provides an evaluation function and report view.

## 6. Files

| File | Purpose |
|---|---|
| `day_118_software_architecture_review.py` | Python validation, evaluation, and JSON output. |
| `day_118_software_architecture_review.js` | Node.js version of the same scoring model. |
| `day_118_software_architecture_review.cpp` | C++17 version with typed rule and control structures. |
| `day_118_software_architecture_review.java` | Java 17 version using records and collections. |
| `day_118_software_architecture_review.sql` | PostgreSQL tables, constraints, function, sample rows, and view. |
| `README.md` | Concepts, usage, exercises, and limitations. |

## 7. Run instructions

Python 3.9+:
```bash
python day_118_software_architecture_review.py
```

Node.js 18+:
```bash
node day_118_software_architecture_review.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_software_architecture_review.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_software_architecture_review.cpp -o assessment.exe
.\assessment.exe
```

Java 17:
```bash
javac day_118_software_architecture_review.java
java Day118SoftwareArchitectureReview
```

PostgreSQL 14+:
```bash
psql -U postgres -d learning_db -f day_118_software_architecture_review.sql
```

View the summary and individual failed checks:
```sql
SELECT * FROM day_118_software_architecture_review.report;
SELECT check_name, passed, rationale FROM day_118_software_architecture_review.checks ORDER BY check_name;
```

The sample SQL uses an upsert keyed by the assessment subject and check name. Running the script again refreshes the sample instead of duplicating it.

## 8. Expected sample result

The sample passes **6 of 8 checks**, a score of **75.00%**, and a decision of **ACTION_REQUIRED**. The four CLI implementations and SQL report should agree on the counts and score.

- **unmitigated_critical_single_points:** Critical single points of failure must be removed or formally accepted with compensating controls.
- **migration_and_rollback_path_documented:** Document a staged migration, compatibility plan, and safe rollback approach.

## 9. Validation and error handling

The applications reject a blank subject, missing check collections, unsupported operators, non-finite numeric values, and control outcomes that are not explicit booleans. The SQL schema enforces valid check types, required metric values, allowed operators, uniqueness per assessment, and consistency between a metric comparison and its stored result.

Exit codes are 0 for PASS, 2 for ACTION_REQUIRED, and 1 for invalid input or an execution error.

## 10. Practical exercises

1. Change a failed metric to meet the target and verify the score.
2. Change a passing metric so that it fails and observe the remediation.
3. Add a new control and keep the rules aligned in all five implementations.
4. Test an unsupported operator and a non-finite numeric value.
5. Re-run the SQL file and confirm that the sample rows are refreshed.
6. Create a second assessment record and compare the report.

## 11. Complexity

For (m) metric rules and (c) controls, evaluation uses (O(m+c)) time and (O(m+c)) space for the findings. PostgreSQL retains (O(m+c)) check rows per assessment and processes those rows for the score.

## 12. Limitations and safe use

Architecture scores are reviewer judgments and depend on evidence quality. A high score does not prove that the design meets real load, security, or availability needs.

A real review should record the evidence source, timestamp, reviewer, owner, risk acceptance, and remediation deadline. Do not use aggregate scores to conceal a critical reliability, performance, or architecture defect.

## 13. Further work

Integrate trusted measurement sources, preserve evidence links, add severity weights and exception approvals, track trends, and schedule periodic reassessments. Keep credentials out of source code and use least-privilege access for any future integrations.

## 14. Expected outcome

After Day 118, you should be able to explain software architecture review, implement a consistent evaluator in five technologies, interpret failed checks, and identify which conclusions require additional production evidence.
