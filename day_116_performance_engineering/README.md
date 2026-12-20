# Performance Benchmark and Bottleneck Assessment

## 1. Overview

Day 116 covers **Performance Engineering**. This folder provides a complete assessment in Python 3, JavaScript on Node.js, C++17, Java 17, and PostgreSQL.

A repeatable performance scorecard that combines service-level measurements with engineering process controls.

## 2. Learning objectives

- Understand and apply latency percentiles.
- Understand and apply throughput.
- Understand and apply concurrency.
- Understand and apply load testing.
- Understand and apply stress testing.
- Understand and apply CPU and memory profiling.
- Understand and apply database bottlenecks.
- Understand and apply performance regression.
- Convert an engineering requirement into a measurable threshold or verifiable control.
- Validate evidence before calculating a decision.
- Keep business rules consistent across languages.
- Store check-level results and query an auditable database report.
- Explain the limitations of a scorecard before using it in a production decision.

## 3. Problem and scenario

Performance engineering measures the behavior of a system under representative load. Looking only at averages can hide tail latency and unstable behavior. Useful engineering decisions combine percentile latency, throughput, error rate, reproducible tests, profiling, and regression controls.

**Scenario:** A search API is evaluated against its service performance budget. The assessment reviews p95 and p99 response times, throughput, error rate, load-test evidence, profiler use, and a regression baseline.

This is an educational assessment with static sample data. It does not connect to a live production environment.

## 4. Assessment rules

Metric rules compare an observed value with a target using `<`, `<=`, `==`, `>=`, or `>`. Controls document whether a practice has been verified.

| Check | Sample value | Result | Rationale |
|---|---:|---|---|
| p95_latency_ms | 240 <= 250 | PASS | The 95th percentile should remain within the user-facing latency budget. |
| p99_latency_ms | 510 <= 500 | FAIL | The 99th percentile reveals slow outliers that averages can conceal. |
| error_rate_pct | 0.4 <= 1 | PASS | The request failure rate should remain below the defined performance test ceiling. |
| throughput_requests_per_second | 1200 >= 1000 | PASS | Sustained throughput should meet the workload's forecast demand. |
| representative_load_profile_defined | evidence check | PASS | Use realistic request mixes, concurrency, data sizes, and dependency behavior. |
| baseline_benchmark_saved | evidence check | PASS | Retain a comparable baseline so regressions are measurable. |
| cpu_and_memory_profiling_completed | evidence check | FAIL | Use profilers and resource metrics to identify the actual bottleneck before optimizing. |
| performance_regression_check_automated | evidence check | PASS | Run a consistent performance check for important changes. |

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
| `day_116_performance_engineering.py` | Python validation, evaluation, and JSON output. |
| `day_116_performance_engineering.js` | Node.js version of the same scoring model. |
| `day_116_performance_engineering.cpp` | C++17 version with typed rule and control structures. |
| `day_116_performance_engineering.java` | Java 17 version using records and collections. |
| `day_116_performance_engineering.sql` | PostgreSQL tables, constraints, function, sample rows, and view. |
| `README.md` | Concepts, usage, exercises, and limitations. |

## 7. Run instructions

Python 3.9+:
```bash
python day_116_performance_engineering.py
```

Node.js 18+:
```bash
node day_116_performance_engineering.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_performance_engineering.cpp -o assessment
./assessment
```

Windows PowerShell:
```powershell
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_performance_engineering.cpp -o assessment.exe
.\assessment.exe
```

Java 17:
```bash
javac day_116_performance_engineering.java
java Day116PerformanceEngineering
```

PostgreSQL 14+:
```bash
psql -U postgres -d learning_db -f day_116_performance_engineering.sql
```

View the summary and individual failed checks:
```sql
SELECT * FROM day_116_performance_engineering.report;
SELECT check_name, passed, rationale FROM day_116_performance_engineering.checks ORDER BY check_name;
```

The sample SQL uses an upsert keyed by the assessment subject and check name. Running the script again refreshes the sample instead of duplicating it.

## 8. Expected sample result

The sample passes **6 of 8 checks**, a score of **75.00%**, and a decision of **ACTION_REQUIRED**. The four CLI implementations and SQL report should agree on the counts and score.

- **p99_latency_ms:** The 99th percentile reveals slow outliers that averages can conceal.
- **cpu_and_memory_profiling_completed:** Use profilers and resource metrics to identify the actual bottleneck before optimizing.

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

The evaluator uses a sample benchmark snapshot. It does not generate load, profile a process, or guarantee that the test environment represents production traffic.

A real review should record the evidence source, timestamp, reviewer, owner, risk acceptance, and remediation deadline. Do not use aggregate scores to conceal a critical reliability, performance, or architecture defect.

## 13. Further work

Integrate trusted measurement sources, preserve evidence links, add severity weights and exception approvals, track trends, and schedule periodic reassessments. Keep credentials out of source code and use least-privilege access for any future integrations.

## 14. Expected outcome

After Day 116, you should be able to explain performance engineering, implement a consistent evaluator in five technologies, interpret failed checks, and identify which conclusions require additional production evidence.
