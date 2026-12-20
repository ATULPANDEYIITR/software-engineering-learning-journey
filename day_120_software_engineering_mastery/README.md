# 120-Day Software Engineering Portfolio and Mastery Evaluator

## 1. Project overview

Day 120 is the final stage of the 120-day software engineering learning journey. It studies **Software Engineering Mastery** through five independent implementations: Python 3, JavaScript, C++17, Java 17, and PostgreSQL.

A final portfolio scorecard that turns a broad learning roadmap into evidence-backed mastery criteria and a prioritized improvement plan.

## 2. Learning objectives

- Demonstrate engineering fundamentals.
- Demonstrate programming and data structures.
- Demonstrate software design principles.
- Demonstrate architecture and system design.
- Demonstrate testing and quality.
- Demonstrate security engineering.
- Demonstrate delivery and DevOps.
- Demonstrate distributed systems and reliability.
- Demonstrate portfolio development.
- Demonstrate architecture presentation.
- Demonstrate technical interviews.
- Combine individual engineering skills into a coherent end-to-end outcome.
- Translate requirements into evidence and acceptance criteria.
- Evaluate quality with measurable tests and reviewable controls.
- Explain design trade-offs, risks, and operational constraints.
- Present engineering work clearly to reviewers and interviewers.

## 3. Problem and sample scenario

Engineering mastery is demonstrated by the ability to frame a problem, choose and explain trade-offs, build maintainable software, test failure paths, secure and operate a system, and communicate decisions. Completing topics is not enough; each skill should be supported by working examples and clear evidence.

**Scenario:** A learner completes a 120-day software engineering journey and prepares a portfolio review. The final assessment checks project evidence, language implementations, architecture decisions, validation coverage, production thinking, security, operations, and technical communication.

The supplied values are training data. A real capstone or portfolio review must use repository links, executed tests, architecture records, deployment evidence, and reviewer discussion.

## 4. Evaluation framework

Metric rules compare an observed result with a target. Control checks record whether an engineering practice is supported by evidence.

| Check | Sample | Result | Explanation |
|---|---:|---|---|
| portfolio_engineering_artifacts | 12 >= 10 | PASS | The portfolio should contain several complete, documented examples rather than only isolated notes. |
| independent_language_implementations | 5 >= 5 | PASS | Demonstrate that core ideas can be expressed in multiple programming and data technologies. |
| documented_architecture_decisions | 5 >= 4 | PASS | Show decision context, considered alternatives, trade-offs, and consequences. |
| validated_failure_and_edge_cases | 10 >= 8 | PASS | Demonstrate input validation, error handling, boundary tests, and failure-path reasoning. |
| technical_presentation_minutes | 12 >= 10 | PASS | Explain one complete system clearly within a realistic technical presentation window. |
| requirements_to_tests_traceability_demonstrated | evidence check | PASS | Show how requirements connect to design, implementation, and verification. |
| code_quality_and_review_evidence_available | evidence check | PASS | Provide readable code, focused changes, review notes, and refactoring examples. |
| security_and_privacy_boundaries_explained | evidence check | PASS | Explain identity, authorization, secrets, input trust, and data protection decisions. |
| deployment_monitoring_and_recovery_explained | evidence check | PASS | Explain how the system is deployed, observed, restored, and improved. |
| trade_offs_and_failure_modes_communicated | evidence check | PASS | Discuss alternatives, constraints, operational failure modes, and residual risk. |
| personal_learning_gaps_and_next_steps_documented | evidence check | FAIL | Record evidence-backed gaps and a prioritized plan for continued practice. |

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
| `day_120_software_engineering_mastery.py` | Python evaluation and JSON output. |
| `day_120_software_engineering_mastery.js` | Node.js implementation of the same checks. |
| `day_120_software_engineering_mastery.cpp` | C++17 implementation with typed metric and control structures. |
| `day_120_software_engineering_mastery.java` | Java 17 implementation using records. |
| `day_120_software_engineering_mastery.sql` | PostgreSQL schema, evidence rows, constraints, function, and view. |
| `README.md` | Final-day concepts, commands, review guidance, and exercises. |

## 7. Run instructions

Python 3.9+:
```bash
python day_120_software_engineering_mastery.py
```

Node.js 18+:
```bash
node day_120_software_engineering_mastery.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_software_engineering_mastery.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_software_engineering_mastery.cpp -o assessment.exe
.\assessment.exe
```

Java 17:
```bash
javac day_120_software_engineering_mastery.java
java Day120SoftwareEngineeringMastery
```

PostgreSQL 14+:
```bash
psql -U postgres -d learning_db -f day_120_software_engineering_mastery.sql
```

Inspect the final scorecard:
```sql
SELECT * FROM day_120_software_engineering_mastery.report;
SELECT check_name, passed, rationale FROM day_120_software_engineering_mastery.checks ORDER BY check_name;
```

## 8. Expected result

The sample passes **10 of 11 checks**, with a score of **90.91%** and status **ACTION_REQUIRED**. The four command-line implementations and SQL report should return matching counts and scores.

- **personal_learning_gaps_and_next_steps_documented:** Record evidence-backed gaps and a prioritized plan for continued practice.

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

A numeric score cannot certify professional mastery. Reviewers should inspect actual repositories, run the code, discuss design choices, and validate that the learner can adapt principles to unfamiliar problems.

Reviewers should inspect actual code and repository history, execute the examples, challenge assumptions, and ask the learner to adapt the design to a new constraint. A completed roadmap is evidence of structured practice, not proof of mastery by itself.

## 13. Suggested next steps

Turn the strongest exercises into maintained portfolio projects. Improve the weakest assessment findings, add automated tests and CI checks, keep architecture decision records current, and rehearse a short system-design presentation. Continue learning by building, measuring, reviewing, and documenting real systems.

## 14. Expected outcome

After Day 120, you should be able to present a connected software engineering portfolio, explain the journey from requirements to operations, defend architecture trade-offs, discuss failure handling and security, and identify the next skills to improve.
