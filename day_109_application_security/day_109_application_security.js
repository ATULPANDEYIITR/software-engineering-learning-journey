"use strict";

/*
 * Secure API and Application Control Evaluator
 * Topic: Application Security
 * Run: node day_109_application_security.js
 *
 * The assessment is evidence-based and educational. A PASS means that the
 * supplied checks pass; it is not proof that the system has no weaknesses.
 */

const CONFIG = {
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
};
const VALID_OPERATORS = new Set(["<", "<=", "==", ">=", ">"]);

function validateConfig(config) {
    if (typeof config.subject !== "string" || config.subject.trim() === "") {
        throw new TypeError("Assessment subject must be a non-empty string.");
    }
    if (!Array.isArray(config.rules) || config.rules.length === 0) {
        throw new TypeError("At least one measurable rule is required.");
    }
    if (!Array.isArray(config.controls) || config.controls.length === 0) {
        throw new TypeError("At least one control check is required.");
    }

    for (const rule of config.rules) {
        if (!VALID_OPERATORS.has(rule.operator)) {
            throw new TypeError(`Unsupported operator in rule: ${rule.name}`);
        }
        for (const [field, value] of [["observed", rule.observed], ["target", rule.target]]) {
            if (typeof value !== "number" || !Number.isFinite(value)) {
                throw new TypeError(`${rule.name}: ${field} must be a finite number.`);
            }
        }
    }
    for (const control of config.controls) {
        if (typeof control.passed !== "boolean") {
            throw new TypeError(`${control.name}: passed must be boolean.`);
        }
    }
}

function compare(observed, operator, target) {
    switch (operator) {
        case "<": return observed < target;
        case "<=": return observed <= target;
        case "==": return observed === target;
        case ">=": return observed >= target;
        case ">": return observed > target;
        default: throw new TypeError(`Unsupported comparison operator: ${operator}`);
    }
}

function evaluate(config) {
    validateConfig(config);
    const findings = [];
    const recommendedActions = [];

    for (const rule of config.rules) {
        const passed = compare(rule.observed, rule.operator, rule.target);
        findings.push({
            name: rule.name,
            type: "metric",
            passed,
            observed: rule.observed,
            operator: rule.operator,
            target: rule.target,
            rationale: rule.rationale
        });
        if (!passed) {
            recommendedActions.push(`Remediate ${rule.name}: ${rule.rationale}`);
        }
    }

    for (const control of config.controls) {
        findings.push({
            name: control.name,
            type: "control",
            passed: control.passed,
            rationale: control.rationale
        });
        if (!control.passed) {
            recommendedActions.push(`Implement or verify ${control.name}: ${control.rationale}`);
        }
    }

    const total = findings.length;
    const passedChecks = findings.filter(item => item.passed).length;
    const score = total === 0 ? 0 : Number(((passedChecks / total) * 100).toFixed(2));
    return {
        topic: config.title,
        subject: config.subject,
        score_percent: score,
        passed_checks: passedChecks,
        total_checks: total,
        status: passedChecks === total ? "PASS" : "ACTION_REQUIRED",
        maturity: score >= 90 ? "STRONG" : score >= 75 ? "DEVELOPING" : "AT_RISK",
        findings,
        recommended_actions: recommendedActions,
        limitations: config.limitations
    };
}

function main() {
    try {
        const result = evaluate(CONFIG);
        console.log(JSON.stringify(result, null, 4));
        if (result.status !== "PASS") process.exitCode = 2;
    } catch (error) {
        console.error("Assessment error:", error.message);
        process.exitCode = 1;
    }
}

if (require.main === module) main();

module.exports = { evaluate, compare, validateConfig };
