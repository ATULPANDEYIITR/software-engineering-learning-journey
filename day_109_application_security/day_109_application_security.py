#!/usr/bin/env python3
"""
Secure API and Application Control Evaluator

Topic: Application Security
Purpose: Evaluate application-layer protections against common weaknesses in APIs and web applications.

This standalone reference implementation scores evidence-based checks.
It is an educational assessment tool, not an automated security guarantee.
Run: python day_109_application_security.py
"""

from __future__ import annotations

import json
import math
import sys
from typing import Any

CONFIG: dict[str, Any] = json.loads(r'''{
    "day": 109,
    "slug": "application_security",
    "title": "Application Security",
    "project": "Secure API and Application Control Evaluator",
    "objective": "Evaluate application-layer protections against common weaknesses in APIs and web applications.",
    "problem": "Applications process untrusted input and expose business operations through endpoints. Missing validation, authentication, authorization, safe query handling, rate limiting, and transport protections can turn a small defect into data exposure or account compromise.",
    "scenario": "A customer API is reviewed before release. Automated checks measure unauthenticated access and validation coverage, while control checks inspect authorization, parameterized data access, transport security, and response hardening.",
    "description": "A pre-release application security gate that combines measurable API tests with secure coding control evidence.",
    "rules": [
        {
            "name": "unauthenticated_sensitive_requests_accepted",
            "observed": 1,
            "operator": "==",
            "target": 0,
            "rationale": "Sensitive endpoints must reject requests without a valid authenticated identity."
        },
        {
            "name": "validated_input_coverage_pct",
            "observed": 92,
            "operator": ">=",
            "target": 95,
            "rationale": "Validation should cover every externally controlled field, including path, query, header, and body values."
        },
        {
            "name": "rate_limit_policy_coverage_pct",
            "observed": 100,
            "operator": ">=",
            "target": 100,
            "rationale": "Abuse-prone endpoints should have documented and tested request limits."
        }
    ],
    "controls": [
        {
            "name": "authentication_enforced",
            "passed": true,
            "rationale": "Use a well-defined identity flow and reject invalid or expired credentials."
        },
        {
            "name": "object_level_authorization_enforced",
            "passed": false,
            "rationale": "Verify that each caller can access only the specific object and action they are permitted to use."
        },
        {
            "name": "parameterized_database_queries",
            "passed": true,
            "rationale": "Bind query values rather than concatenating untrusted input into SQL statements."
        },
        {
            "name": "tls_required_for_sensitive_traffic",
            "passed": true,
            "rationale": "Protect credentials and sensitive application data in transit."
        },
        {
            "name": "security_headers_and_safe_errors_configured",
            "passed": true,
            "rationale": "Avoid verbose error leakage and configure appropriate browser-facing security headers."
        }
    ],
    "focus": [
        "OWASP application risks",
        "input validation",
        "authentication",
        "object-level authorization",
        "SQL injection prevention",
        "rate limiting",
        "TLS",
        "secure error handling"
    ],
    "limitations": "The evaluator records evidence supplied by tests and reviewers. It does not scan source code, prove the absence of vulnerabilities, or replace a security test plan."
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
