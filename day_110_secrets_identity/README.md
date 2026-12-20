# Identity Access and Secret Lifecycle Auditor

## 1. Project overview

This Day 110 implementation studies **Secrets and Identity** through a small, executable assessment application. The same assessment model is implemented independently in Python, JavaScript, C++17, Java 17, and PostgreSQL.

An identity and secret hygiene audit with lifecycle thresholds and control evidence.

The program combines measurable rules with evidence-based control checks. It reports a percentage score, a clear decision, the individual results, and actions for failed checks.

## 2. Learning objectives

By completing this exercise, you should be able to:

- Explain and apply identity lifecycle.
- Explain and apply IAM roles and policies.
- Explain and apply least privilege.
- Explain and apply MFA.
- Explain and apply service identities.
- Explain and apply secret stores.
- Explain and apply rotation.
- Explain and apply revocation.
- Explain and apply audit evidence.
- Translate an engineering requirement into a measurable rule or verifiable control.
- Validate assessment input and reject malformed or non-finite values.
- Produce consistent results in multiple programming languages.
- Store assessment evidence in a relational database and query the results.
- Separate an assessment result from a claim of complete security or operational readiness.

## 3. Problem statement and scenario

Long-lived credentials, excessive permissions, inactive identities, and poorly controlled service accounts create paths for unauthorized access. Secrets and identities require ownership, expiry, rotation, revocation, and evidence of access review.

**Example scenario:** A platform team audits production service identities and application secrets. The assessment checks secret age, rotation policy, stale accounts, multifactor authentication, least privilege, audit trails, and revocation testing.

The sample data is deliberately transparent. Each metric includes an observed value, an allowed comparison, a target, and a rationale. Each control includes a pass/fail result and an explanation. Replace these example values with evidence from a real review before using the result to support a decision.

## 4. Assessment model

The evaluator applies two types of checks.

### Measurable rules

A measurable rule compares an observed numeric value with a target using one of five allow-listed operators: `<`, `<=`, `==`, `>=`, or `>`. Unsupported operators and non-finite values are rejected.

| Rule | Observed | Test | Target | Sample result |
|---|---:|:---:|---:|---|
| oldest_active_secret_age_days | 74 | <= | 60 | FAIL |
| secret_rotation_sla_days | 30 | <= | 30 | PASS |
| stale_privileged_identities | 2 | == | 0 | FAIL |

### Verifiable controls

Controls represent design or operational evidence that cannot always be reduced to one numeric metric.

| Control | Sample result | Why it matters |
|---|---|---|
| multifactor_authentication_enabled | PASS | Require strong multifactor authentication for human privileged access. |
| least_privilege_roles_reviewed | FAIL | Remove broad roles and grant only the permissions needed for a defined task. |
| secret_store_used | PASS | Keep credentials in a managed secret store rather than source code or plain configuration. |
| identity_activity_audited | PASS | Record access, role changes, secret retrieval, and administrative actions. |
| revocation_and_rotation_tested | PASS | Demonstrate that compromised credentials can be rotated and revoked without unsafe downtime. |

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
| `day_110_secrets_identity.py` | Python 3 assessment with validation, scoring, and JSON output. |
| `day_110_secrets_identity.js` | Node.js implementation with the same comparison rules. |
| `day_110_secrets_identity.cpp` | C++17 implementation using typed structures and explicit error handling. |
| `day_110_secrets_identity.java` | Java 17 implementation using records and collections. |
| `day_110_secrets_identity.sql` | PostgreSQL schema, constraints, sample evidence, evaluation function, and report view. |
| `README.md` | Concepts, execution steps, assumptions, validation, and limitations. |

## 7. Run the implementations

Run commands from this directory.

### Python 3.9+

```bash
python day_110_secrets_identity.py
```

The program uses only the Python standard library.

### Node.js 18+

```bash
node day_110_secrets_identity.js
```

The program uses native JavaScript and CommonJS entry-point detection.

### C++17

Linux or macOS:

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_secrets_identity.cpp -o assessment
./assessment
```

Windows PowerShell:

```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_secrets_identity.cpp -o assessment.exe
.\assessment.exe
```

### Java 17

```bash
javac day_110_secrets_identity.java
java Day110SecretsIdentity
```

The class is package-private so the source filename can retain the repository's day-based naming convention.

### PostgreSQL 14+

Create or select a practice database, then execute:

```bash
psql -U postgres -d learning_db -f day_110_secrets_identity.sql
```

Review the assessment summary:

```sql
SELECT *
FROM day_110_secrets_identity.assessment_report;
```

Review individual evidence:

```sql
SELECT check_type, check_name, passed, rationale
FROM day_110_secrets_identity.assessment_checks
ORDER BY check_type, check_name;
```

Run the stored evaluation function for an assessment:

```sql
SELECT result.*
FROM day_110_secrets_identity.assessments AS a
CROSS JOIN LATERAL day_110_secrets_identity.evaluate_assessment(a.assessment_id) AS result
WHERE a.subject = 'Production platform review';
```

The SQL script is repeatable for its sample subject. Re-running it updates the same assessment and its named checks rather than creating duplicate sample rows.

## 8. Expected sample result

The supplied data produces **5 passed checks out of 8**, for a score of **62.50%** and status **ACTION_REQUIRED**.

Failed checks and suggested actions:

- **oldest_active_secret_age_days:** Production secrets should be rotated within the approved maximum age for their risk class.
- **stale_privileged_identities:** Unused privileged identities must be disabled or removed after ownership verification.
- **least_privilege_roles_reviewed:** Remove broad roles and grant only the permissions needed for a defined task.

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

This assessment does not connect to an identity provider or secret manager. Real deployments must verify settings using provider APIs and controlled tests.

The example dataset is illustrative and should not be treated as an audit certificate. A real engineering review should preserve evidence sources, timestamps, reviewer identity, risk owners, exceptions, approval records, and remediation deadlines. Restrict access to assessment records because findings can reveal useful information about a system's weaknesses.

The score is intentionally simple and gives each check equal weight. A production risk model should assign severity and criticality weights, define risk acceptance authority, track evidence freshness, and prevent low-risk passing checks from masking a critical failure.

## 13. Further engineering work

Extend this exercise by importing findings from appropriate scanners or platform APIs, adding weighted risk and exception workflows, recording evidence links and reviewer identities, scheduling re-assessments, and publishing trend reports. Keep credentials outside source code and use a least-privilege database role for operational deployments.

## 14. Expected outcome

After completing Day 110, you should be able to explain **Secrets and Identity**, implement a reproducible assessment in five technologies, interpret the result, identify limitations in the model, and convert a failed finding into an actionable engineering task.
