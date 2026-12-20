#!/usr/bin/env python3
"""Kubernetes Workload Deployment Readiness Evaluator. Topic: Container Orchestration. Run: python day_112_container_orchestration.py."""
import json, math, sys

CONFIG = json.loads(r'''{"day":112,"slug":"container_orchestration","title":"Container Orchestration","project":"Kubernetes Workload Deployment Readiness Evaluator","objective":"Evaluate Kubernetes workload configuration for availability, resource management, and cluster security.","problem":"Orchestrators schedule containers across nodes and manage service discovery, scaling, health, and rollout. A workload can still fail when replicas are insufficient, resource requests are missing, probes are absent, or network and identity permissions are too broad.","scenario":"A customer API is deployed to a Kubernetes cluster. The release review examines replicas, unavailable pods, resource-limit coverage, readiness probes, RBAC, network policy, and disruption protection.","description":"A Kubernetes deployment-readiness evaluator using workload metrics and cluster-control evidence.","rules":[["desired_replicas",3,">=",3,"The workload should have the minimum number of replicas required by its availability design."],["unavailable_replicas",0,"==",0,"The rollout should not leave replicas unavailable at the assessment point."],["containers_with_resource_limits_pct",92,">=",100,"All production containers should have resource limits to constrain noisy-neighbour effects."],["readiness_probe_coverage_pct",100,">=",100,"Traffic should be sent only to pods that have passed readiness checks."]],"controls":[["service_accounts_use_least_privilege",true,"Avoid default or broadly privileged service accounts."],["network_policies_restrict_traffic",false,"Define allowed ingress and egress paths between namespaces and workloads."],["pod_security_context_configured",true,"Set non-root execution and drop unnecessary Linux capabilities."],["pod_disruption_budget_defined",true,"Protect minimum service capacity during voluntary disruptions."],["rolling_update_and_rollback_tested",true,"Verify rollout health checks and a tested rollback path."]],"focus":["Kubernetes control plane","pods and deployments","services","readiness and liveness probes","resource requests and limits","RBAC","network policies","pod disruption budgets"],"limitations":"This is a configuration review model, not a Kubernetes API client. Cluster state, admission policies, and effective permissions must be verified against the live cluster."}''')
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
