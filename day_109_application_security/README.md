# Secure API and Application Control Evaluator

## 1. Project overview

This Day 109 implementation studies **Application Security** through a small, executable assessment application. The same assessment model is implemented independently in Python, JavaScript, C++17, Java 17, and PostgreSQL.

A pre-release application security gate that combines measurable API tests with secure coding control evidence.

The program combines measurable rules with evidence-based control checks. It reports a percentage score, a clear decision, the individual results, and actions for failed checks.

## 2. Learning objectives

By completing this exercise, you should be able to:

- Explain and apply OWASP application risks.
- Explain and apply input validation.
- Explain and apply authentication.
- Explain and apply object-level authorization.
- Explain and apply SQL injection prevention.
- Explain and apply rate limiting.
- Explain and apply TLS.
- Explain and apply secure error handling.
- Translate an engineering requirement into a measurable rule or verifiable control.
- Validate assessment input and reject malformed or non-finite values.
- Produce consistent results in multiple programming languages.
- Store assessment evidence in a relational database and query the results.
- Separate an assessment result from a claim of complete security or operational readiness.

## 3. Problem statement and scenario

Applications process untrusted input and expose business operations through endpoints. Missing validation, authentication, authorization, safe query handling, rate limiting, and transport protections can turn a small defect into data exposure or account compromise.

**Example scenario:** A customer API is reviewed before release. Automated checks measure unauthenticated access and validation coverage, while control checks inspect authorization, parameterized data access, transport security, and response hardening.

The sample data is deliberately transparent. Each metric includes an observed value, an allowed comparison, a target, and a rationale. Each control includes a pass/fail result and an explanation. Replace these example values with evidence from a real review before using the result to support a decision.

## 4. Assessment model

The evaluator applies two types of checks.

### Measurable rules

A measurable rule compares an observed numeric value with a target using one of five allow-listed operators: `<`, `<=`, `==`, `>=`, or `>`. Unsupported operators and non-finite values are rejected.

| Rule | Observed | Test | Target | Sample result |
|---|---:|:---:|---:|---|
| unauthenticated_sensitive_requests_accepted | 1 | == | 0 | FAIL |
| validated_input_coverage_pct | 92 | >= | 95 | FAIL |
| rate_limit_policy_coverage_pct | 100 | >= | 100 | PASS |

### Verifiable controls

Controls represent design or operational evidence that cannot always be reduced to one numeric metric.

| Control | Sample result | Why it matters |
|---|---|---|
| authentication_enforced | PASS | Use a well-defined identity flow and reject invalid or expired credentials. |
| object_level_authorization_enforced | FAIL | Verify that each caller can access only the specific object and action they are permitted to use. |
| parameterized_database_queries | PASS | Bind query values rather than concatenating untrusted input into SQL statements. |
| tls_required_for_sensitive_traffic | PASS | Protect credentials and sensitive application data in transit. |
| security_headers_and_safe_errors_configured | PASS | Avoid verbose error leakage and configure appropriate browser-facing security headers. |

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
| `day_109_application_security.py` | Python 3 assessment with validation, scoring, and JSON output. |
| `day_109_application_security.js` | Node.js implementation with the same comparison rules. |
| `day_109_application_security.cpp` | C++17 implementation using typed structures and explicit error handling. |
| `day_109_application_security.java` | Java 17 implementation using records and collections. |
| `day_109_application_security.sql` | PostgreSQL schema, constraints, sample evidence, evaluation function, and report view. |
| `README.md` | Concepts, execution steps, assumptions, validation, and limitations. |

## 7. Run the implementations

Run commands from this directory.

### Python 3.9+

```bash
python day_109_application_security.py
```

The program uses only the Python standard library.

### Node.js 18+

```bash
node day_109_application_security.js
```

The program uses native JavaScript and CommonJS entry-point detection.

### C++17

Linux or macOS:

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_application_security.cpp -o assessment
./assessment
```

Windows PowerShell:

```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_application_security.cpp -o assessment.exe
.\assessment.exe
```

### Java 17

```bash
javac day_109_application_security.java
java Day109ApplicationSecurity
```

The class is package-private so the source filename can retain the repository's day-based naming convention.

### PostgreSQL 14+

Create or select a practice database, then execute:

```bash
psql -U postgres -d learning_db -f day_109_application_security.sql
```

Review the assessment summary:

```sql
SELECT *
FROM day_109_application_security.assessment_report;
```

Review individual evidence:

```sql
SELECT check_type, check_name, passed, rationale
FROM day_109_application_security.assessment_checks
ORDER BY check_type, check_name;
```

Run the stored evaluation function for an assessment:

```sql
SELECT result.*
FROM day_109_application_security.assessments AS a
CROSS JOIN LATERAL day_109_application_security.evaluate_assessment(a.assessment_id) AS result
WHERE a.subject = 'Production platform review';
```

The SQL script is repeatable for its sample subject. Re-running it updates the same assessment and its named checks rather than creating duplicate sample rows.

## 8. Expected sample result

The supplied data produces **5 passed checks out of 8**, for a score of **62.50%** and status **ACTION_REQUIRED**.

Failed checks and suggested actions:

- **unauthenticated_sensitive_requests_accepted:** Sensitive endpoints must reject requests without a valid authenticated identity.
- **validated_input_coverage_pct:** Validation should cover every externally controlled field, including path, query, header, and body values.
- **object_level_authorization_enforced:** Verify that each caller can access only the specific object and action they are permitted to use.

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

The evaluator records evidence supplied by tests and reviewers. It does not scan source code, prove the absence of vulnerabilities, or replace a security test plan.

The example dataset is illustrative and should not be treated as an audit certificate. A real engineering review should preserve evidence sources, timestamps, reviewer identity, risk owners, exceptions, approval records, and remediation deadlines. Restrict access to assessment records because findings can reveal useful information about a system's weaknesses.

The score is intentionally simple and gives each check equal weight. A production risk model should assign severity and criticality weights, define risk acceptance authority, track evidence freshness, and prevent low-risk passing checks from masking a critical failure.

## 13. Further engineering work

Extend this exercise by importing findings from appropriate scanners or platform APIs, adding weighted risk and exception workflows, recording evidence links and reviewer identities, scheduling re-assessments, and publishing trend reports. Keep credentials outside source code and use a least-privilege database role for operational deployments.

## 14. Expected outcome

After completing Day 109, you should be able to explain **Application Security**, implement a reproducible assessment in five technologies, interpret the result, identify limitations in the model, and convert a failed finding into an actionable engineering task.
