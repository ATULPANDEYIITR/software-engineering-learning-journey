#!/usr/bin/env python3
"""
Identity Access and Secret Lifecycle Auditor

Topic: Secrets and Identity
Purpose: Apply least privilege, strong authentication, credential rotation, and auditable identity lifecycle controls.

This standalone reference implementation scores evidence-based checks.
It is an educational assessment tool, not an automated security guarantee.
Run: python day_110_secrets_identity.py
"""

from __future__ import annotations

import json
import math
import sys
from typing import Any

CONFIG: dict[str, Any] = json.loads(r'''{
    "day": 110,
    "slug": "secrets_identity",
    "title": "Secrets and Identity",
    "project": "Identity Access and Secret Lifecycle Auditor",
    "objective": "Apply least privilege, strong authentication, credential rotation, and auditable identity lifecycle controls.",
    "problem": "Long-lived credentials, excessive permissions, inactive identities, and poorly controlled service accounts create paths for unauthorized access. Secrets and identities require ownership, expiry, rotation, revocation, and evidence of access review.",
    "scenario": "A platform team audits production service identities and application secrets. The assessment checks secret age, rotation policy, stale accounts, multifactor authentication, least privilege, audit trails, and revocation testing.",
    "description": "An identity and secret hygiene audit with lifecycle thresholds and control evidence.",
    "rules": [
        {
            "name": "oldest_active_secret_age_days",
            "observed": 74,
            "operator": "<=",
            "target": 60,
            "rationale": "Production secrets should be rotated within the approved maximum age for their risk class."
        },
        {
            "name": "secret_rotation_sla_days",
            "observed": 30,
            "operator": "<=",
            "target": 30,
            "rationale": "The configured rotation interval must not exceed the approved rotation service level."
        },
        {
            "name": "stale_privileged_identities",
            "observed": 2,
            "operator": "==",
            "target": 0,
            "rationale": "Unused privileged identities must be disabled or removed after ownership verification."
        }
    ],
    "controls": [
        {
            "name": "multifactor_authentication_enabled",
            "passed": true,
            "rationale": "Require strong multifactor authentication for human privileged access."
        },
        {
            "name": "least_privilege_roles_reviewed",
            "passed": false,
            "rationale": "Remove broad roles and grant only the permissions needed for a defined task."
        },
        {
            "name": "secret_store_used",
            "passed": true,
            "rationale": "Keep credentials in a managed secret store rather than source code or plain configuration."
        },
        {
            "name": "identity_activity_audited",
            "passed": true,
            "rationale": "Record access, role changes, secret retrieval, and administrative actions."
        },
        {
            "name": "revocation_and_rotation_tested",
            "passed": true,
            "rationale": "Demonstrate that compromised credentials can be rotated and revoked without unsafe downtime."
        }
    ],
    "focus": [
        "identity lifecycle",
        "IAM roles and policies",
        "least privilege",
        "MFA",
        "service identities",
        "secret stores",
        "rotation",
        "revocation",
        "audit evidence"
    ],
    "limitations": "This assessment does not connect to an identity provider or secret manager. Real deployments must verify settings using provider APIs and controlled tests."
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
