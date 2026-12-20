"use strict";
/* Container Image and Runtime Configuration Assessor. Topic: Containerization. Run: node day_111_containerization.js. */
const CONFIG = {"day":111,"slug":"containerization","title":"Containerization","project":"Container Image and Runtime Configuration Assessor","objective":"Package services reproducibly and evaluate image and runtime controls before deployment.","problem":"A container packages an application with its runtime dependencies, but a poorly constructed image can include unnecessary packages, run with excessive privilege, expose secrets, or lack health checks. Image provenance and runtime configuration must be treated as part of the software supply chain.","scenario":"A Node.js service image is being prepared for release. The review checks vulnerability counts, image freshness, pinned identity, non-root execution, read-only filesystem configuration, and health-check evidence.","description":"A container release assessment combining image measurements with runtime-hardening controls.","rules":[["critical_vulnerabilities",0,"==",0,"No unresolved critical image vulnerability should be accepted by the standard release gate."],["high_vulnerabilities",2,"==",0,"High-severity findings need remediation or formally approved, time-bound exceptions."],["image_age_days",12,"<=",30,"Images should be rebuilt regularly to incorporate base-image and package updates."],["image_layers_mb",185,"<=",250,"A sensible image-size budget reduces transfer time and unnecessary software."]],"controls":[["base_image_pinned_by_digest",true,"Use an immutable image digest so builds do not silently change when a tag moves."],["container_runs_as_non_root",true,"Avoid running application processes with root privileges."],["read_only_root_filesystem_enabled",true,"Make the root filesystem read-only where the workload permits it."],["health_check_defined",true,"Expose a meaningful health signal for runtime supervision."],["secrets_excluded_from_image",false,"Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments."]],"focus":["container images","layers and registries","Dockerfile design","multi-stage builds","non-root execution","read-only filesystems","health checks","image provenance"],"limitations":"The evaluator does not build or scan an image. Vulnerability counts and runtime settings must come from a trusted image scanner and runtime inspection."};
const OPS = new Set(["<", "<=", "==", ">=", ">"]);
function validate(config) {
    if (typeof config.subject !== "string" || !config.subject.trim()) throw new TypeError("Subject is required.");
    if (!config.rules.length || !config.controls.length) throw new TypeError("Metrics and controls are required.");
    for (const [name, observed, operator, target] of config.rules) {
        if (!OPS.has(operator)) throw new TypeError(name + ": unsupported operator.");
        if (![observed,target].every(Number.isFinite)) throw new TypeError(name + ": values must be finite numbers.");
    }
    for (const [name, passed] of config.controls) if (typeof passed !== "boolean") throw new TypeError(name + ": result must be boolean.");
}
function compare(a, op, b) {
    switch(op) { case "<":return a<b; case "<=":return a<=b; case "==":return a===b;
        case ">=":return a>=b; case ">":return a>b; default:throw new TypeError("Unsupported operator."); }
}
function evaluate(config) {
    validate(config);
    const findings=[], actions=[];
    for (const [name, observed, operator, target, rationale] of config.rules) {
        const passed=compare(observed,operator,target);
        findings.push({name,type:"metric",passed,observed,operator,target,rationale});
        if(!passed) actions.push("Remediate "+name+": "+rationale);
    }
    for (const [name,passed,rationale] of config.controls) {
        findings.push({name,type:"control",passed,rationale});
        if(!passed) actions.push("Implement or verify "+name+": "+rationale);
    }
    const total=findings.length, passed=findings.filter(x=>x.passed).length;
    const score=Number((100*passed/total).toFixed(2));
    return {topic:config.title,subject:"Production platform review",score_percent:score,
        passed_checks:passed,total_checks:total,status:passed===total?"PASS":"ACTION_REQUIRED",
        maturity:score>=90?"STRONG":score>=75?"DEVELOPING":"AT_RISK",
        findings,recommended_actions:actions,limitations:config.limitations};
}
if(require.main===module) {
    try { const result=evaluate(CONFIG); console.log(JSON.stringify(result,null,4)); if(result.status!=="PASS") process.exitCode=2; }
    catch(error) { console.error("Assessment error:",error.message); process.exitCode=1; }
}
module.exports={evaluate,compare,validate};
