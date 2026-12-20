#!/usr/bin/env python3
"""Container Image and Runtime Configuration Assessor. Topic: Containerization. Run: python day_111_containerization.py."""
import json, math, sys

CONFIG = json.loads(r'''{"day":111,"slug":"containerization","title":"Containerization","project":"Container Image and Runtime Configuration Assessor","objective":"Package services reproducibly and evaluate image and runtime controls before deployment.","problem":"A container packages an application with its runtime dependencies, but a poorly constructed image can include unnecessary packages, run with excessive privilege, expose secrets, or lack health checks. Image provenance and runtime configuration must be treated as part of the software supply chain.","scenario":"A Node.js service image is being prepared for release. The review checks vulnerability counts, image freshness, pinned identity, non-root execution, read-only filesystem configuration, and health-check evidence.","description":"A container release assessment combining image measurements with runtime-hardening controls.","rules":[["critical_vulnerabilities",0,"==",0,"No unresolved critical image vulnerability should be accepted by the standard release gate."],["high_vulnerabilities",2,"==",0,"High-severity findings need remediation or formally approved, time-bound exceptions."],["image_age_days",12,"<=",30,"Images should be rebuilt regularly to incorporate base-image and package updates."],["image_layers_mb",185,"<=",250,"A sensible image-size budget reduces transfer time and unnecessary software."]],"controls":[["base_image_pinned_by_digest",true,"Use an immutable image digest so builds do not silently change when a tag moves."],["container_runs_as_non_root",true,"Avoid running application processes with root privileges."],["read_only_root_filesystem_enabled",true,"Make the root filesystem read-only where the workload permits it."],["health_check_defined",true,"Expose a meaningful health signal for runtime supervision."],["secrets_excluded_from_image",false,"Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments."]],"focus":["container images","layers and registries","Dockerfile design","multi-stage builds","non-root execution","read-only filesystems","health checks","image provenance"],"limitations":"The evaluator does not build or scan an image. Vulnerability counts and runtime settings must come from a trusted image scanner and runtime inspection."}''')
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
