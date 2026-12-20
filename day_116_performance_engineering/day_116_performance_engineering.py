#!/usr/bin/env python3
"""Performance Benchmark and Bottleneck Assessment | Performance Engineering | python day_116_performance_engineering.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":116,"slug":"performance_engineering","title":"Performance Engineering","project":"Performance Benchmark and Bottleneck Assessment","objective":"Measure user-perceived latency, throughput, and error behavior and use profiling to locate bottlenecks.","problem":"Performance engineering measures the behavior of a system under representative load. Looking only at averages can hide tail latency and unstable behavior. Useful engineering decisions combine percentile latency, throughput, error rate, reproducible tests, profiling, and regression controls.","scenario":"A search API is evaluated against its service performance budget. The assessment reviews p95 and p99 response times, throughput, error rate, load-test evidence, profiler use, and a regression baseline.","description":"A repeatable performance scorecard that combines service-level measurements with engineering process controls.","rules":[["p95_latency_ms",240,"<=",250,"The 95th percentile should remain within the user-facing latency budget."],["p99_latency_ms",510,"<=",500,"The 99th percentile reveals slow outliers that averages can conceal."],["error_rate_pct",0.4,"<=",1,"The request failure rate should remain below the defined performance test ceiling."],["throughput_requests_per_second",1200,">=",1000,"Sustained throughput should meet the workload's forecast demand."]],"controls":[["representative_load_profile_defined",true,"Use realistic request mixes, concurrency, data sizes, and dependency behavior."],["baseline_benchmark_saved",true,"Retain a comparable baseline so regressions are measurable."],["cpu_and_memory_profiling_completed",false,"Use profilers and resource metrics to identify the actual bottleneck before optimizing."],["performance_regression_check_automated",true,"Run a consistent performance check for important changes."]],"focus":["latency percentiles","throughput","concurrency","load testing","stress testing","CPU and memory profiling","database bottlenecks","performance regression"],"limitations":"The evaluator uses a sample benchmark snapshot. It does not generate load, profile a process, or guarantee that the test environment represents production traffic."}''')
def evaluate(config):
    if not config["subject"].strip() or not config["rules"] or not config["controls"]:
        raise ValueError("Assessment subject, rules, and controls are required.")
    findings=[];actions=[]
    for name,a,op,b,reason in config["rules"]:
        if op not in {"<","<=","==",">=",">"} or any(isinstance(v,bool) or not isinstance(v,(int,float)) or not math.isfinite(v) for v in (a,b)):
            raise ValueError(f"Invalid metric evidence: {name}")
        passed={"<":a<b,"<=":a<=b,"==":a==b,">=":a>=b,">":a>b}[op]
        findings.append({"name":name,"type":"metric","passed":passed,"observed":a,"operator":op,"target":b,"rationale":reason})
        if not passed: actions.append(f"Remediate {name}: {reason}")
    for name,passed,reason in config["controls"]:
        if type(passed) is not bool: raise ValueError(f"Control result must be boolean: {name}")
        findings.append({"name":name,"type":"control","passed":passed,"rationale":reason})
        if not passed: actions.append(f"Implement or verify {name}: {reason}")
    total=len(findings);count=sum(x["passed"] for x in findings);score=round(100*count/total,2)
    return {"topic":config["title"],"subject":"Production platform review","score_percent":score,
      "passed_checks":count,"total_checks":total,"status":"PASS" if count==total else "ACTION_REQUIRED",
      "findings":findings,"recommended_actions":actions,"limitations":config["limitations"]}
if __name__=="__main__":
    try:
        result=evaluate(CONFIG);print(json.dumps(result,indent=4));sys.exit(0 if result["status"]=="PASS" else 2)
    except (ValueError,TypeError,KeyError) as error:
        print(f"Assessment error: {error}",file=sys.stderr);sys.exit(1)
