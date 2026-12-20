#!/usr/bin/env python3
"""Cloud-Native Service Readiness and Resilience Evaluator. Topic: Cloud-Native Engineering. Run: python day_113_cloud_native_engineering.py."""
import json, math, sys

CONFIG = json.loads(r'''{"day":113,"slug":"cloud_native_engineering","title":"Cloud-Native Engineering","project":"Cloud-Native Service Readiness and Resilience Evaluator","objective":"Assess managed services, elasticity, resilience, observability, and cloud operating trade-offs.","problem":"Cloud-native systems use managed platform capabilities and automation to operate reliably at changing demand. Moving an application to a cloud provider alone does not make it cloud-native; service boundaries, failure handling, data protection, observability, and cost controls still need deliberate engineering.","scenario":"An order-processing service is reviewed for multi-zone resilience, autoscaling, dependency recovery, observability, managed data services, and monthly cost guardrails.","description":"A service-readiness model that evaluates cloud-native operational capabilities alongside measurable elasticity and recovery targets.","rules":[["maximum_autoscaling_instances",8,">=",5,"The configured scale range should support forecast peak demand with headroom."],["dependency_recovery_seconds",42,"<=",60,"The service should recover from a transient dependency failure within the agreed budget."],["monthly_cost_estimate",12800,"<=",15000,"The design should remain within the approved cost envelope under the stated workload."],["availability_zones_used",2,">=",2,"Critical components should span independent failure zones where supported."]],"controls":[["managed_database_backup_and_restore_verified",true,"Confirm managed backup retention and perform restoration exercises."],["autoscaling_signal_is_meaningful",true,"Scale on suitable workload signals rather than CPU alone when CPU is not the limiting resource."],["timeouts_retries_and_backoff_configured",true,"Use bounded timeouts, capped retries, and backoff to avoid retry storms."],["logs_metrics_and_traces_correlated",true,"Use consistent service identity and trace context across dependencies."],["data_residency_and_region_constraints_reviewed",false,"Validate data location, cross-region transfer, and service availability obligations."]],"focus":["managed cloud services","autoscaling","multi-zone design","cloud identity","observability","resilience patterns","data residency","cost governance"],"limitations":"Cloud-provider features and prices vary. The sample values are planning inputs and must be replaced with provider-specific measurements, contractual terms, and workload tests."}''')
OPS = {"<", "<=", "==", ">=", ">"}

def validate(config):
    if not isinstance(config.get("subject"), str) or not config["subject"].strip():
        raise ValueError("A non-empty assessment subject is required.")
    if not config.get("rules") or not config.get("controls"):
        raise ValueError("At least one metric and one control are required.")
    for name, observed, operator, target, _ in config["rules"]:
        if operator not in OPS:
            raise ValueError(f"{name}: unsupported comparison operator.")
        for value in (observed, target):
            if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
                raise ValueError(f"{name}: values must be finite numbers.")
    for name, passed, _ in config["controls"]:
        if type(passed) is not bool:
            raise ValueError(f"{name}: control result must be boolean.")

def compare(a, operator, b):
    return {"<":a<b, "<=":a<=b, "==":a==b, ">=":a>=b, ">":a>b}[operator]

def evaluate(config):
    validate(config)
    findings, actions = [], []
    for name, observed, operator, target, rationale in config["rules"]:
        passed = compare(observed, operator, target)
        findings.append({"name":name, "type":"metric", "passed":passed,
                         "observed":observed, "operator":operator, "target":target,
                         "rationale":rationale})
        if not passed:
            actions.append(f"Remediate {name}: {rationale}")
    for name, passed, rationale in config["controls"]:
        findings.append({"name":name, "type":"control", "passed":passed, "rationale":rationale})
        if not passed:
            actions.append(f"Implement or verify {name}: {rationale}")
    total = len(findings)
    passed_count = sum(item["passed"] for item in findings)
    score = round(100 * passed_count / total, 2)
    return {"topic":config["title"], "subject":"Production platform review",
            "score_percent":score, "passed_checks":passed_count, "total_checks":total,
            "status":"PASS" if passed_count == total else "ACTION_REQUIRED",
            "maturity":"STRONG" if score >= 90 else "DEVELOPING" if score >= 75 else "AT_RISK",
            "findings":findings, "recommended_actions":actions,
            "limitations":config["limitations"]}

if __name__ == "__main__":
    try:
        result = evaluate(CONFIG)
        print(json.dumps(result, indent=4))
        sys.exit(0 if result["status"] == "PASS" else 2)
    except (ValueError, TypeError, KeyError) as error:
        print(f"Assessment error: {error}", file=sys.stderr)
        sys.exit(1)
