"use strict";

/*
 * Threat Model and Secure Design Risk Evaluator
 * Topic: Security Engineering
 * Run: node day_108_security_engineering.js
 *
 * The assessment is evidence-based and educational. A PASS means that the
 * supplied checks pass; it is not proof that the system has no weaknesses.
 */

const CONFIG = {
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
