# Production-Grade Service Platform Capstone Evaluator

## 1. Project overview

Day 119 is the final stage of the 120-day software engineering learning journey. It studies **Capstone Engineering Project** through five independent implementations: Python 3, JavaScript, C++17, Java 17, and PostgreSQL.

An end-to-end capstone release-readiness scorecard for a production-style distributed application.

## 2. Learning objectives

- Demonstrate problem framing and requirements.
- Demonstrate architecture and service boundaries.
- Demonstrate API and database engineering.
- Demonstrate automated testing.
- Demonstrate security review.
- Demonstrate CI/CD delivery.
- Demonstrate container and cloud deployment.
- Demonstrate observability and runbooks.
- Demonstrate rollback and recovery.
- Combine individual engineering skills into a coherent end-to-end outcome.
- Translate requirements into evidence and acceptance criteria.
- Evaluate quality with measurable tests and reviewable controls.
- Explain design trade-offs, risks, and operational constraints.
- Present engineering work clearly to reviewers and interviewers.

## 3. Problem and sample scenario

A capstone should demonstrate an end-to-end engineering lifecycle rather than a collection of disconnected code samples. A production-style system needs a clear problem statement, service and data boundaries, tested APIs, reliable persistence, secure configuration, automated delivery, observability, rollback, and operational documentation.

**Scenario:** A multi-service order-processing platform is prepared for a controlled production release. The release assessment checks test coverage, API latency, availability, critical vulnerabilities, recovery testing, CI, deployment rollback, telemetry, and operational documentation.

The supplied values are training data. A real capstone or portfolio review must use repository links, executed tests, architecture records, deployment evidence, and reviewer discussion.

## 4. Evaluation framework

Metric rules compare an observed result with a target. Control checks record whether an engineering practice is supported by evidence.

| Check | Sample | Result | Explanation |
|---|---:|---|---|
| automated_test_coverage_pct | 91 >= 85 | PASS | Core business logic and important failure paths should have meaningful automated tests. |
| api_p95_latency_ms | 220 <= 250 | PASS | The service should meet its user-facing latency budget under representative load. |
| measured_availability_pct | 99.95 >= 99.9 | PASS | The service should meet its defined availability objective in the test window. |
| open_critical_vulnerabilities | 0 == 0 | PASS | Unresolved critical vulnerabilities must block release or require a formal emergency exception. |
| days_since_restore_exercise | 25 <= 30 | PASS | A recent restore exercise provides evidence that backup procedures work. |
| requirements_and_acceptance_criteria_traceable | evidence check | PASS | Connect user and system requirements to acceptance criteria and test evidence. |
| architecture_and_data_flows_documented | evidence check | PASS | Document service boundaries, dependencies, data ownership, and trust boundaries. |
| ci_pipeline_runs_required_checks | evidence check | PASS | Run builds, tests, and security checks consistently before release. |
| deployment_rollback_proven | evidence check | FAIL | Demonstrate a safe rollback or roll-forward path with data compatibility considered. |
| monitoring_alerts_and_runbooks_ready | evidence check | PASS | Provide actionable alerts, service dashboards, and operator runbooks. |
| privacy_and_data_retention_reviewed | evidence check | PASS | Review sensitive data handling, retention, access, and deletion requirements. |

The score is the percentage of checks passed. PASS requires every check to pass; otherwise the assessment returns ACTION_REQUIRED. This percentage is a review aid, not a professional certification or an automatic hiring decision.

## 5. End-to-end engineering lifecycle

```text
Problem framing and requirements
              |
              v
Architecture and design decisions
              |
              v
Implementation and data engineering
              |
              v
Testing, security, and quality review
              |
              v
Build, deploy, and release controls
              |
              v
Monitoring, recovery, and operations
              |
              v
Portfolio presentation and improvement
```

The application implementations use only language-standard features. The SQL implementation stores check-level evidence and generates a portfolio/capstone summary.

## 6. File inventory

| File | Purpose |
|---|---|
| `day_119_capstone_engineering_project.py` | Python evaluation and JSON output. |
| `day_119_capstone_engineering_project.js` | Node.js implementation of the same checks. |
| `day_119_capstone_engineering_project.cpp` | C++17 implementation with typed metric and control structures. |
| `day_119_capstone_engineering_project.java` | Java 17 implementation using records. |
| `day_119_capstone_engineering_project.sql` | PostgreSQL schema, evidence rows, constraints, function, and view. |
| `README.md` | Final-day concepts, commands, review guidance, and exercises. |

## 7. Run instructions

Python 3.9+:
```bash
python day_119_capstone_engineering_project.py
```

Node.js 18+:
```bash
node day_119_capstone_engineering_project.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_capstone_engineering_project.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_capstone_engineering_project.cpp -o assessment.exe
.\assessment.exe
```

Java 17:
```bash
javac day_119_capstone_engineering_project.java
java Day119CapstoneEngineeringProject
```

PostgreSQL 14+:
```bash
psql -U postgres -d learning_db -f day_119_capstone_engineering_project.sql
```

Inspect the final scorecard:
```sql
SELECT * FROM day_119_capstone_engineering_project.report;
SELECT check_name, passed, rationale FROM day_119_capstone_engineering_project.checks ORDER BY check_name;
```

## 8. Expected result

The sample passes **10 of 11 checks**, with a score of **90.91%** and status **ACTION_REQUIRED**. The four command-line implementations and SQL report should return matching counts and scores.

- **deployment_rollback_proven:** Demonstrate a safe rollback or roll-forward path with data compatibility considered.

## 9. Validation and exit codes

The programs validate that a subject is present, metric and control collections are not empty, numeric values are finite, comparison operators are supported, and control results are explicit booleans. SQL constraints enforce the equivalent evidence shape and verify that the stored result agrees with each metric comparison.

Exit codes: 0 = PASS, 2 = ACTION_REQUIRED, and 1 = invalid input or execution error.

## 10. Portfolio review checklist

Use this final day to prepare evidence for each stage of the engineering lifecycle:

1. **Problem and requirements:** state the user problem, scope, functional requirements, non-functional requirements, and acceptance criteria.
2. **Architecture:** present the system context, components, data flows, trust boundaries, and important architecture decisions.
3. **Implementation:** show readable code, modular boundaries, validation, error handling, and meaningful tests.
4. **Security and quality:** explain identity, authorization, secrets, dependency risks, testing strategy, and code review.
5. **Delivery and operations:** demonstrate the build pipeline, deployment method, monitoring, alerting, backup, rollback, and incident runbooks.
6. **Communication:** explain trade-offs, failure modes, residual risks, lessons learned, and next improvements.

## 11. Complexity

For (m) metric rules and (c) control checks, the evaluator runs in (O(m+c)) time and uses (O(m+c)) space to retain findings. The portfolio review itself is qualitative and depends on the depth and quality of the evidence.

## 12. Limitations

A scorecard cannot validate an entire application. The sample does not deploy services, run tests, scan artifacts, or measure a live system. Replace all sample values with reproducible evidence from the actual capstone.

Reviewers should inspect actual code and repository history, execute the examples, challenge assumptions, and ask the learner to adapt the design to a new constraint. A completed roadmap is evidence of structured practice, not proof of mastery by itself.

## 13. Suggested next steps

Turn the strongest exercises into maintained portfolio projects. Improve the weakest assessment findings, add automated tests and CI checks, keep architecture decision records current, and rehearse a short system-design presentation. Continue learning by building, measuring, reviewing, and documenting real systems.

## 14. Expected outcome

After Day 119, you should be able to present a connected software engineering portfolio, explain the journey from requirements to operations, defend architecture trade-offs, discuss failure handling and security, and identify the next skills to improve.
