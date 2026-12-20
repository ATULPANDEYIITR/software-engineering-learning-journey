#!/usr/bin/env python3
"""Production-Grade Service Platform Capstone Evaluator | Capstone Engineering Project | python day_119_capstone_engineering_project.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":119,"slug":"capstone_engineering_project","title":"Capstone Engineering Project","project":"Production-Grade Service Platform Capstone Evaluator","objective":"Bring requirements, architecture, implementation, testing, security, deployment, and operations together in one reviewable engineering deliverable.","problem":"A capstone should demonstrate an end-to-end engineering lifecycle rather than a collection of disconnected code samples. A production-style system needs a clear problem statement, service and data boundaries, tested APIs, reliable persistence, secure configuration, automated delivery, observability, rollback, and operational documentation.","scenario":"A multi-service order-processing platform is prepared for a controlled production release. The release assessment checks test coverage, API latency, availability, critical vulnerabilities, recovery testing, CI, deployment rollback, telemetry, and operational documentation.","description":"An end-to-end capstone release-readiness scorecard for a production-style distributed application.","rules":[["automated_test_coverage_pct",91,">=",85,"Core business logic and important failure paths should have meaningful automated tests."],["api_p95_latency_ms",220,"<=",250,"The service should meet its user-facing latency budget under representative load."],["measured_availability_pct",99.95,">=",99.9,"The service should meet its defined availability objective in the test window."],["open_critical_vulnerabilities",0,"==",0,"Unresolved critical vulnerabilities must block release or require a formal emergency exception."],["days_since_restore_exercise",25,"<=",30,"A recent restore exercise provides evidence that backup procedures work."]],"controls":[["requirements_and_acceptance_criteria_traceable",true,"Connect user and system requirements to acceptance criteria and test evidence."],["architecture_and_data_flows_documented",true,"Document service boundaries, dependencies, data ownership, and trust boundaries."],["ci_pipeline_runs_required_checks",true,"Run builds, tests, and security checks consistently before release."],["deployment_rollback_proven",false,"Demonstrate a safe rollback or roll-forward path with data compatibility considered."],["monitoring_alerts_and_runbooks_ready",true,"Provide actionable alerts, service dashboards, and operator runbooks."],["privacy_and_data_retention_reviewed",true,"Review sensitive data handling, retention, access, and deletion requirements."]],"focus":["problem framing and requirements","architecture and service boundaries","API and database engineering","automated testing","security review","CI/CD delivery","container and cloud deployment","observability and runbooks","rollback and recovery"],"limitations":"A scorecard cannot validate an entire application. The sample does not deploy services, run tests, scan artifacts, or measure a live system. Replace all sample values with reproducible evidence from the actual capstone."}''')
def evaluate(config):
    if not config["subject"].strip() or not config["rules"] or not config["controls"]:
        raise ValueError("Subject, metric rules, and controls are required.")
    findings=[];actions=[]
    for name,a,op,b,reason in config["rules"]:
        if op not in {"<","<=","==",">=",">"} or any(isinstance(x,bool) or not isinstance(x,(int,float)) or not math.isfinite(x) for x in (a,b)):
            raise ValueError(f"Invalid metric evidence: {name}")
        passed={"<":a<b,"<=":a<=b,"==":a==b,">=":a>=b,">":a>b}[op]
        findings.append({"name":name,"type":"metric","passed":passed,"observed":a,"operator":op,"target":b,"rationale":reason})
        if not passed: actions.append(f"Remediate {name}: {reason}")
    for name,passed,reason in config["controls"]:
        if type(passed) is not bool: raise ValueError(f"Control result must be boolean: {name}")
        findings.append({"name":name,"type":"control","passed":passed,"rationale":reason})
        if not passed: actions.append(f"Implement or verify {name}: {reason}")
    total=len(findings);count=sum(x["passed"] for x in findings);score=round(100*count/total,2)
    return {"topic":config["title"],"subject":"Portfolio and capstone review","score_percent":score,
      "passed_checks":count,"total_checks":total,"status":"PASS" if count==total else "ACTION_REQUIRED",
      "findings":findings,"recommended_actions":actions,"limitations":config["limitations"]}
if __name__=="__main__":
    try:
        r=evaluate(CONFIG);print(json.dumps(r,indent=4));sys.exit(0 if r["status"]=="PASS" else 2)
    except (ValueError,TypeError,KeyError) as e:
        print(f"Assessment error: {e}",file=sys.stderr);sys.exit(1)
