#!/usr/bin/env python3
"""
Threat Model and Secure Design Risk Evaluator

Topic: Security Engineering
Purpose: Identify assets, trust boundaries, threat scenarios, and security design gaps before implementation.

This standalone reference implementation scores evidence-based checks.
It is an educational assessment tool, not an automated security guarantee.
Run: python day_108_security_engineering.py
"""

from __future__ import annotations

import json
import math
import sys
from typing import Any

CONFIG: dict[str, Any] = json.loads(r'''{
    "day": 108,
    "slug": "security_engineering",
    "title": "Security Engineering",
    "project": "Threat Model and Secure Design Risk Evaluator",
    "objective": "Identify assets, trust boundaries, threat scenarios, and security design gaps before implementation.",
    "problem": "A production service may expose valuable data and operations through users, APIs, background workers, databases, and third-party integrations. Security engineering makes these assets and trust boundaries explicit, ranks threats, and assigns testable mitigations before an incident occurs.",
    "scenario": "A payment and customer-profile platform is being reviewed. The assessment checks threat-model coverage, risk exposure, review freshness, mitigation ownership, and abuse-case testing.",
    "description": "A structured threat-model assessment with likelihood-impact risk scoring, control verification, and remediation tracking.",
    "rules": [
        {
            "name": "highest_residual_risk_score",
            "observed": 12,
            "operator": "<=",
            "target": 9,
            "rationale": "Likelihood multiplied by impact must remain within the agreed risk appetite after mitigations."
        },
        {
            "name": "threat_model_scope_coverage_pct",
            "observed": 96,
            "operator": ">=",
            "target": 90,
            "rationale": "Critical assets, entry points, data flows, and trust boundaries should be represented in the model."
        },
        {
            "name": "days_since_threat_model_review",
            "observed": 45,
            "operator": "<=",
            "target": 30,
            "rationale": "A material architecture or threat change should trigger a timely model review."
        }
    ],
    "controls": [
        {
            "name": "critical_assets_classified",
            "passed": true,
            "rationale": "Identify sensitive data, privileged actions, and business-critical services."
        },
        {
            "name": "trust_boundaries_documented",
            "passed": true,
            "rationale": "Document where identity, privilege, network, or data ownership changes."
        },
        {
            "name": "mitigation_owner_assigned",
            "passed": false,
            "rationale": "Every high-risk threat needs an accountable owner, due date, and verification evidence."
        },
        {
            "name": "abuse_cases_tested",
            "passed": true,
            "rationale": "Test misuse and attacker-oriented scenarios, not only normal user journeys."
        }
    ],
    "focus": [
        "asset inventory",
        "data-flow diagrams",
        "trust boundaries",
        "STRIDE-style threat discovery",
        "likelihood and impact",
        "mitigation ownership",
        "security review cadence"
    ],
    "limitations": "Risk scores are prioritization aids, not precise probabilities. A numeric score cannot replace expert review, penetration testing, or incident evidence."
}''')
VALID_OPERATORS = {"<", "<=", "==", ">=", ">"}


def validate_config(config: dict[str, Any]) -> None:
    """Reject malformed assessment data before calculating a result."""
    if not isinstance(config.get("subject"), str) or not config["subject"].strip():
        raise ValueError("Assessment subject must be a non-empty string.")
    if not isinstance(config.get("rules"), list) or not config["rules"]:
        raise ValueError("At least one measurable rule is required.")
    if not isinstance(config.get("controls"), list) or not config["controls"]:
        raise ValueError("At least one control check is required.")

    for rule in config["rules"]:
        if rule.get("operator") not in VALID_OPERATORS:
            raise ValueError(f"Unsupported operator in rule: {rule.get('name')}")
        for field in ("observed", "target"):
            value = rule.get(field)
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise TypeError(f"{rule.get('name')}: {field} must be numeric.")
            if not math.isfinite(float(value)):
                raise ValueError(f"{rule.get('name')}: {field} must be finite.")

    for control in config["controls"]:
        if not isinstance(control.get("passed"), bool):
            raise TypeError(f"{control.get('name')}: passed must be boolean.")


def compare(observed: float, operator: str, target: float) -> bool:
    """Apply an explicitly allow-listed numeric comparison."""
    operations = {
        "<": observed < target,
        "<=": observed <= target,
        "==": observed == target,
        ">=": observed >= target,
        ">": observed > target,
    }
    if operator not in operations:
        raise ValueError(f"Unsupported comparison operator: {operator}")
    return operations[operator]


def evaluate(config: dict[str, Any]) -> dict[str, Any]:
    """Evaluate every metric and control and retain a human-readable trail."""
    validate_config(config)
    findings: list[dict[str, Any]] = []
    recommendations: list[str] = []

    for rule in config["rules"]:
        passed = compare(float(rule["observed"]), rule["operator"], float(rule["target"]))
        findings.append({
            "name": rule["name"],
            "type": "metric",
            "passed": passed,
            "observed": rule["observed"],
            "operator": rule["operator"],
            "target": rule["target"],
            "rationale": rule["rationale"],
        })
        if not passed:
            recommendations.append(f"Remediate {rule['name']}: {rule['rationale']}")

    for control in config["controls"]:
        passed = control["passed"]
        findings.append({
            "name": control["name"],
            "type": "control",
            "passed": passed,
            "rationale": control["rationale"],
        })
        if not passed:
            recommendations.append(f"Implement or verify {control['name']}: {control['rationale']}")

    total = len(findings)
    passed_count = sum(1 for item in findings if item["passed"])
    score = round((passed_count / total) * 100, 2) if total else 0.0
    status = "PASS" if passed_count == total else "ACTION_REQUIRED"
    maturity = "STRONG" if score >= 90 else "DEVELOPING" if score >= 75 else "AT_RISK"

    return {
        "topic": config["title"],
        "subject": config["subject"],
        "score_percent": score,
        "passed_checks": passed_count,
        "total_checks": total,
        "status": status,
        "maturity": maturity,
        "findings": findings,
        "recommended_actions": recommendations,
        "limitations": config["limitations"],
    }


def main() -> int:
    try:
        result = evaluate(CONFIG)
        print(json.dumps(result, indent=4))
        return 0 if result["status"] == "PASS" else 2
    except (ValueError, TypeError, KeyError) as error:
        print(f"Assessment error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
