# Threat Model and Secure Design Risk Evaluator

## 1. Project overview

This Day 108 implementation studies **Security Engineering** through a small, executable assessment application. The same assessment model is implemented independently in Python, JavaScript, C++17, Java 17, and PostgreSQL.

A structured threat-model assessment with likelihood-impact risk scoring, control verification, and remediation tracking.

The program combines measurable rules with evidence-based control checks. It reports a percentage score, a clear decision, the individual results, and actions for failed checks.

## 2. Learning objectives

By completing this exercise, you should be able to:

- Explain and apply asset inventory.
- Explain and apply data-flow diagrams.
- Explain and apply trust boundaries.
- Explain and apply STRIDE-style threat discovery.
- Explain and apply likelihood and impact.
- Explain and apply mitigation ownership.
- Explain and apply security review cadence.
- Translate an engineering requirement into a measurable rule or verifiable control.
- Validate assessment input and reject malformed or non-finite values.
- Produce consistent results in multiple programming languages.
- Store assessment evidence in a relational database and query the results.
- Separate an assessment result from a claim of complete security or operational readiness.

## 3. Problem statement and scenario

A production service may expose valuable data and operations through users, APIs, background workers, databases, and third-party integrations. Security engineering makes these assets and trust boundaries explicit, ranks threats, and assigns testable mitigations before an incident occurs.

**Example scenario:** A payment and customer-profile platform is being reviewed. The assessment checks threat-model coverage, risk exposure, review freshness, mitigation ownership, and abuse-case testing.

The sample data is deliberately transparent. Each metric includes an observed value, an allowed comparison, a target, and a rationale. Each control includes a pass/fail result and an explanation. Replace these example values with evidence from a real review before using the result to support a decision.

## 4. Assessment model

The evaluator applies two types of checks.

### Measurable rules

A measurable rule compares an observed numeric value with a target using one of five allow-listed operators: `<`, `<=`, `==`, `>=`, or `>`. Unsupported operators and non-finite values are rejected.

| Rule | Observed | Test | Target | Sample result |
|---|---:|:---:|---:|---|
| highest_residual_risk_score | 12 | <= | 9 | FAIL |
| threat_model_scope_coverage_pct | 96 | >= | 90 | PASS |
| days_since_threat_model_review | 45 | <= | 30 | FAIL |

### Verifiable controls

Controls represent design or operational evidence that cannot always be reduced to one numeric metric.

| Control | Sample result | Why it matters |
|---|---|---|
| critical_assets_classified | PASS | Identify sensitive data, privileged actions, and business-critical services. |
| trust_boundaries_documented | PASS | Document where identity, privilege, network, or data ownership changes. |
| mitigation_owner_assigned | FAIL | Every high-risk threat needs an accountable owner, due date, and verification evidence. |
| abuse_cases_tested | PASS | Test misuse and attacker-oriented scenarios, not only normal user journeys. |

### Scoring and decision

```text
score = (number of passed checks / total checks) * 100
status = PASS when every check passes
status = ACTION_REQUIRED when one or more checks fail
```

The maturity label is a communication aid: 90% or above is STRONG, 75% to below 90% is DEVELOPING, and below 75% is AT_RISK. A high percentage does not override a failed critical control. Always review failed checks and severity before release or risk acceptance.

## 5. Architecture and data flow

```text
Configuration and evidence
          |
          v
Input validation
          |
          v
Metric comparison + control verification
          |
          v
Pass/fail findings
          |
          v
Score and decision
          |
          v
Remediation recommendations
          |
          v
Console output / PostgreSQL report
```

The four application-language implementations run locally without third-party packages. The SQL implementation creates a dedicated schema, stores each check as a row, and provides a function and view for repeatable reporting.

## 6. Repository files

| File | Purpose |
|---|---|
| `day_108_security_engineering.py` | Python 3 assessment with validation, scoring, and JSON output. |
| `day_108_security_engineering.js` | Node.js implementation with the same comparison rules. |
| `day_108_security_engineering.cpp` | C++17 implementation using typed structures and explicit error handling. |
| `day_108_security_engineering.java` | Java 17 implementation using records and collections. |
| `day_108_security_engineering.sql` | PostgreSQL schema, constraints, sample evidence, evaluation function, and report view. |
| `README.md` | Concepts, execution steps, assumptions, validation, and limitations. |

## 7. Run the implementations

Run commands from this directory.

### Python 3.9+

```bash
python day_108_security_engineering.py
```

The program uses only the Python standard library.

### Node.js 18+

```bash
node day_108_security_engineering.js
```

The program uses native JavaScript and CommonJS entry-point detection.

### C++17

Linux or macOS:

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_security_engineering.cpp -o assessment
./assessment
```

Windows PowerShell:

```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_security_engineering.cpp -o assessment.exe
.\assessment.exe
```

### Java 17

```bash
javac day_108_security_engineering.java
java Day108SecurityEngineering
```

The class is package-private so the source filename can retain the repository's day-based naming convention.

### PostgreSQL 14+

Create or select a practice database, then execute:

```bash
psql -U postgres -d learning_db -f day_108_security_engineering.sql
```

Review the assessment summary:

```sql
SELECT *
FROM day_108_security_engineering.assessment_report;
```

Review individual evidence:

```sql
SELECT check_type, check_name, passed, rationale
FROM day_108_security_engineering.assessment_checks
ORDER BY check_type, check_name;
```

Run the stored evaluation function for an assessment:

```sql
SELECT result.*
FROM day_108_security_engineering.assessments AS a
CROSS JOIN LATERAL day_108_security_engineering.evaluate_assessment(a.assessment_id) AS result
WHERE a.subject = 'Production platform review';
```

The SQL script is repeatable for its sample subject. Re-running it updates the same assessment and its named checks rather than creating duplicate sample rows.

## 8. Expected sample result

The supplied data produces **4 passed checks out of 7**, for a score of **57.14%** and status **ACTION_REQUIRED**.

Failed checks and suggested actions:

- **highest_residual_risk_score:** Likelihood multiplied by impact must remain within the agreed risk appetite after mitigations.
- **days_since_threat_model_review:** A material architecture or threat change should trigger a timely model review.
- **mitigation_owner_assigned:** Every high-risk threat needs an accountable owner, due date, and verification evidence.

The exact formatting differs slightly by language, but the score, passed-check count, total-check count, status, and findings should agree across all four application implementations and PostgreSQL.

## 9. Validation and error handling

The implementations reject:
- Missing or blank assessment subjects.
- Empty metric-rule or control collections.
- Unsupported comparison operators.
- Boolean values where a numeric measurement is expected in Python.
- NaN or infinite numeric values.
- Control results that are not explicit booleans.

The SQL schema enforces required fields, check types, valid operators, numeric evidence, uniqueness of a named check per assessment, and consistency between a metric comparison and its stored pass/fail result.

## 10. Testing exercises

1. Change one failed metric so it meets its target and verify that the score increases.
2. Change a passing metric to an invalid value and confirm that the program rejects it.
3. Flip one control from `true` to `false` and check that a remediation action appears.
4. Add a new metric and a matching SQL row, then compare the results in each language.
5. Run the SQL script twice and confirm that the sample assessment and named checks are updated rather than duplicated.
6. Create a separate assessment subject and compare its report with the sample.

## 11. Complexity analysis

Let (m) be the number of metric rules and (c) the number of control checks.

- **Time:** (O(m+c)), because each rule and control is visited once.
- **Application memory:** (O(m+c)), because findings and recommendations are retained for output.
- **PostgreSQL storage:** (O(m+c)) evidence rows per assessment, excluding indexes.
- **Database evaluation:** (O(m+c)) for an assessment's checks; the foreign-key and reporting indexes support retrieval as the evidence set grows.

## 12. Security, assumptions, and limitations

Risk scores are prioritization aids, not precise probabilities. A numeric score cannot replace expert review, penetration testing, or incident evidence.

The example dataset is illustrative and should not be treated as an audit certificate. A real engineering review should preserve evidence sources, timestamps, reviewer identity, risk owners, exceptions, approval records, and remediation deadlines. Restrict access to assessment records because findings can reveal useful information about a system's weaknesses.

The score is intentionally simple and gives each check equal weight. A production risk model should assign severity and criticality weights, define risk acceptance authority, track evidence freshness, and prevent low-risk passing checks from masking a critical failure.

## 13. Further engineering work

Extend this exercise by importing findings from appropriate scanners or platform APIs, adding weighted risk and exception workflows, recording evidence links and reviewer identities, scheduling re-assessments, and publishing trend reports. Keep credentials outside source code and use a least-privilege database role for operational deployments.

## 14. Expected outcome

After completing Day 108, you should be able to explain **Security Engineering**, implement a reproducible assessment in five technologies, interpret the result, identify limitations in the model, and convert a failed finding into an actionable engineering task.
