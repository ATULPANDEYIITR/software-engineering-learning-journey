# SLI SLO SLA and Error Budget Evaluator

## 1. Overview

Day 117 covers **Reliability Engineering**. This folder provides a complete assessment in Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A reliability scorecard that evaluates service objectives and signals and highlights when error-budget action is required.

## 2. Learning objectives

- Understand and apply SLI.
- Understand and apply SLO.
- Understand and apply SLA.
- Understand and apply availability measurement.
- Understand and apply latency and error indicators.
- Understand and apply error budgets.
- Understand and apply burn-rate alerts.
- Understand and apply incident learning.
- Convert an engineering requirement into a measurable threshold or verifiable control.
- Validate evidence before calculating a decision.
- Keep business rules consistent across languages.
- Store check-level results and query an auditable database report.
- Explain the limitations of a scorecard before using it in a production decision.

## 3. Problem and scenario

Reliability engineering replaces vague availability claims with measurable indicators and explicit objectives. An SLI measures observed service behavior, an SLO defines the internal target, and an SLA expresses an external commitment. Error budgets make the reliability-versus-change trade-off visible.

**Scenario:** A customer-facing API has a monthly availability objective and an error-budget policy. The assessment checks actual availability, budget remaining, recovery time, alert coverage, ownership, and incident learning.

This is an educational assessment with static sample data. It does not connect to a live production environment.

## 4. Assessment rules

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls document whether a practice has been verified.

| Check | Sample value | Result | Rationale |
|---|---:|---|---|
| observed_availability_pct | 99.92 >= 99.9 | PASS | Measured availability should meet or exceed the service-level objective for the selected window. |
| error_budget_remaining_pct | 18 >= 10 | PASS | The remaining error budget should stay above the escalation threshold. |
| mean_time_to_recovery_minutes | 22 <= 30 | PASS | Recovery time should remain within the operational recovery target. |
| critical_alert_coverage_pct | 92 >= 95 | FAIL | Critical user-impacting failure modes should have actionable alert coverage. |
| service_level_indicators_documented | evidence check | PASS | Define the exact good-event and total-event measurements. |
| slo_owner_and_review_cadence_assigned | evidence check | PASS | Assign an owner and review objectives using service evidence. |
| error_budget_policy_defined | evidence check | PASS | Document how release pace changes when the budget is consumed. |
| burn_rate_alerts_configured | evidence check | FAIL | Alert on fast budget consumption before the full window target is breached. |
| incident_reviews_track_corrective_actions | evidence check | PASS | Use blameless learning reviews and track corrective actions to completion. |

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
| `day_117_reliability_engineering.py` | Python validation, evaluation, and JSON output. |
| `day_117_reliability_engineering.js` | Node.js version of the same scoring model. |
| `day_117_reliability_engineering.cpp` | C++17 version with typed rule and control structures. |
| `day_117_reliability_engineering.java` | Java 17 version using records and collections. |
| `day_117_reliability_engineering.sql` | PostgreSQL tables, constraints, function, sample rows, and view. |
| `README.md` | Concepts, usage, exercises, and limitations. |

## 7. Run instructions

Python 3.9+:
```bash
python day_117_reliability_engineering.py
```

Node.js 18+:
```bash
node day_117_reliability_engineering.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_reliability_engineering.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_reliability_engineering.cpp -o assessment.exe
.\assessment.exe
```

Java 17:
```bash
javac day_117_reliability_engineering.java
java Day117ReliabilityEngineering
```

PostgreSQL 14+:
```bash
psql -U postgres -d learning_db -f day_117_reliability_engineering.sql
```

View the summary and individual failed checks:
```sql
SELECT * FROM day_117_reliability_engineering.report;
SELECT check_name, passed, rationale FROM day_117_reliability_engineering.checks ORDER BY check_name;
```

The sample SQL uses an upsert keyed by the assessment subject and check name. Running the script again refreshes the sample instead of duplicating it.

## 8. Expected sample result

The sample passes **7 of 9 checks**, a score of **77.78%**, and a decision of **ACTION_REQUIRED**. The four CLI implementations and SQL report should agree on the counts and score.

- **critical_alert_coverage_pct:** Critical user-impacting failure modes should have actionable alert coverage.
- **burn_rate_alerts_configured:** Alert on fast budget consumption before the full window target is breached.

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

Availability and error-budget calculations depend on the exact SLI definition, time window, exclusions, and event aggregation. This example does not establish a legal SLA or contractual entitlement.

A real review should record the evidence source, timestamp, reviewer, owner, risk acceptance, and remediation deadline. Do not use aggregate scores to conceal a critical reliability, performance, or architecture defect.

## 13. Further work

Integrate trusted measurement sources, preserve evidence links, add severity weights and exception approvals, track trends, and schedule periodic reassessments. Keep credentials out of source code and use least-privilege access for any future integrations.

## 14. Expected outcome

After Day 117, you should be able to explain reliability engineering, implement a consistent evaluator in five technologies, interpret failed checks, and identify which conclusions require additional production evidence.
