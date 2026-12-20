"use strict";
/* Infrastructure Plan and Policy Compliance Evaluator | Infrastructure as Code | node day_114_infrastructure_as_code.js */
const CONFIG={"day":114,"slug":"infrastructure_as_code","title":"Infrastructure as Code","project":"Infrastructure Plan and Policy Compliance Evaluator","objective":"Manage infrastructure through versioned, reviewable declarations and enforce policy before provisioning.","problem":"Infrastructure as Code (IaC) makes infrastructure repeatable, reviewable, and testable. A plan can still create public storage, omit encryption, grant broad administration rights, contain secrets, or drift from the approved declaration. Policy checks should run before changes are applied.","scenario":"A Terraform-style infrastructure plan for a production environment is reviewed. The assessment checks public exposure, encryption, unapproved changes, drift, peer review, state protection, and secret scanning.","description":"A pre-apply infrastructure plan assessment that reports policy violations and control gaps.","rules":[["public_storage_resources",1,"==",0,"Public storage resources should be explicitly approved and protected by access policy."],["unencrypted_resources",0,"==",0,"Data stores and communication paths must use the required encryption controls."],["unapproved_changes",1,"==",0,"Every infrastructure change must be linked to an authorized review and change record."],["drifted_resources",3,"==",0,"Unexpected live changes should be reconciled before the next deployment."]],"controls":[["plan_reviewed_before_apply",true,"Review the generated plan before making infrastructure changes."],["policy_as_code_checks_enabled",true,"Evaluate security and compliance rules automatically in the pipeline."],["remote_state_encrypted_and_locked",true,"Protect state confidentiality and prevent concurrent state corruption."],["secret_scanning_enabled_for_templates",false,"Detect embedded credentials and sensitive values before a plan is applied."],["module_versions_are_pinned",true,"Pin reusable module versions to make infrastructure changes reproducible."]],"focus":["declarative infrastructure","Terraform plan and apply","state files","state locking","policy as code","drift detection","module version pinning","change review"],"limitations":"This assessment uses sample plan findings. It does not parse HCL, contact a cloud provider, or apply infrastructure. Validate the actual plan, provider configuration, and state backend before deployment."}, OPS=new Set(["<","<=","==",">=",">"]);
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
