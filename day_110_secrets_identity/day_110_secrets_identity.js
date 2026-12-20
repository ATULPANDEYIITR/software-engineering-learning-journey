"use strict";

/*
 * Identity Access and Secret Lifecycle Auditor
 * Topic: Secrets and Identity
 * Run: node day_110_secrets_identity.js
 *
 * The assessment is evidence-based and educational. A PASS means that the
 * supplied checks pass; it is not proof that the system has no weaknesses.
 */

const CONFIG = {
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
