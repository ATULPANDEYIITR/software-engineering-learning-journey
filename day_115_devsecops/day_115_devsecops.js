"use strict";
/* DevSecOps Pipeline Security Gate Evaluator | DevSecOps | node day_115_devsecops.js */
const CONFIG={"day":115,"slug":"devsecops","title":"DevSecOps","project":"DevSecOps Pipeline Security Gate Evaluator","objective":"Integrate security checks into development and delivery pipelines without treating scanning as a substitute for engineering review.","problem":"DevSecOps integrates security into planning, coding, building, testing, and release. A pipeline is not secure merely because scanners run; findings need severity thresholds, ownership, remediation, artifact integrity, and release decisions that are enforced consistently.","scenario":"A release pipeline is assessed before production deployment. It records critical findings, test pass percentage, open dependency vulnerabilities, and whether SAST, secret scanning, SBOM creation, artifact signing, and protected-branch approvals are enforced.","description":"A pipeline release gate that combines security and quality metrics with verifiable supply-chain controls.","rules":[["unresolved_critical_security_findings",0,"==",0,"Critical security findings must block a release unless an approved emergency exception exists."],["automated_test_pass_pct",98,">=",95,"The build should meet the agreed automated test pass threshold."],["unresolved_high_dependency_vulnerabilities",2,"==",0,"High-risk vulnerable dependencies require remediation or a documented exception."],["build_provenance_coverage_pct",100,">=",100,"Released artifacts should be traceable to a controlled source revision and build process."]],"controls":[["static_application_security_testing_enabled",true,"Run and triage static application security testing in the pipeline."],["secret_scanning_enabled",true,"Detect credentials before they enter repository history or artifacts."],["software_bill_of_materials_generated",true,"Generate and retain an SBOM for each release artifact."],["release_artifacts_signed_and_verified",false,"Sign build outputs and verify signatures before deployment."],["branch_protection_and_required_reviews_enabled",true,"Require controlled review and status checks before protected branch changes."]],"focus":["shift-left security","SAST","DAST","software composition analysis","secret scanning","SBOM","artifact signing","policy gates","security exceptions"],"limitations":"The evaluator records reported pipeline evidence; it does not execute scanners or attest an artifact. Tool coverage, false positives, severity policy, and signing-key custody require separate review."}, OPS=new Set(["<","<=","==",">=",">"]);
function evaluate(config){
 if(!config.subject.trim()||!config.rules.length||!config.controls.length) throw new TypeError("Subject, metrics, and controls are required.");
 const findings=[],actions=[];
 for(const [name,a,op,b,rationale] of config.rules){
  if(!OPS.has(op)||![a,b].every(x=>typeof x==="number"&&Number.isFinite(x))) throw new TypeError("Invalid metric evidence: "+name);
  const passed=op==="<"?a<b:op==="<="?a<=b:op==="=="?a===b:op===">="?a>=b:a>b;
  findings.push({name,type:"metric",passed,observed:a,operator:op,target:b,rationale});
  if(!passed) actions.push("Remediate "+name+": "+rationale);
 }
 for(const [name,passed,rationale] of config.controls){
  if(typeof passed!=="boolean") throw new TypeError("Control must be boolean: "+name);
  findings.push({name,type:"control",passed,rationale});
  if(!passed) actions.push("Implement or verify "+name+": "+rationale);
 }
 const total=findings.length,count=findings.filter(x=>x.passed).length,score=Number((100*count/total).toFixed(2));
 return {topic:config.title,subject:"Production platform review",score_percent:score,passed_checks:count,total_checks:total,
  status:count===total?"PASS":"ACTION_REQUIRED",findings,recommended_actions:actions,limitations:config.limitations};
}
if(require.main===module){try{const r=evaluate(CONFIG);console.log(JSON.stringify(r,null,4));if(r.status!=="PASS")process.exitCode=2;}
 catch(e){console.error("Assessment error:",e.message);process.exitCode=1;}}
module.exports={evaluate};
