"use strict";
/* Architecture Quality and Decision Review Scorecard | Software Architecture Review | node day_118_software_architecture_review.js */
const CONFIG={"day":118,"slug":"software_architecture_review","title":"Software Architecture Review","project":"Architecture Quality and Decision Review Scorecard","objective":"Review architecture against quality attributes, constraints, risks, and documented trade-offs.","problem":"An architecture review tests whether a system structure supports its business and technical requirements. It should consider quality attributes, boundaries, data ownership, failure modes, security, operations, and migration risk rather than treating one diagram or technology choice as proof of quality.","scenario":"A team reviews a service-oriented order platform before expanding to more regions. Reviewers score modularity, capacity headroom, single points of failure, ADR coverage, security, operational ownership, and migration readiness.","description":"A review scorecard that records measurable architecture indicators and evidence-backed review controls.","rules":[["modularity_review_score",4,">=",4,"The design should have clear boundaries and manageable dependency direction."],["peak_capacity_headroom_pct",30,">=",25,"Capacity planning should leave an agreed margin above expected peak demand."],["unmitigated_critical_single_points",1,"==",0,"Critical single points of failure must be removed or formally accepted with compensating controls."],["architecture_decision_record_coverage_pct",90,">=",90,"Material architectural decisions should have a recorded context, choice, and consequences."]],"controls":[["quality_attributes_prioritized",true,"Rank availability, security, performance, cost, and maintainability for the actual workload."],["security_and_threat_model_reviewed",true,"Include trust boundaries, sensitive data, and threat mitigations in the review."],["migration_and_rollback_path_documented",false,"Document a staged migration, compatibility plan, and safe rollback approach."],["operational_ownership_defined",true,"Assign responsibility for alerts, upgrades, incident response, and service lifecycle."]],"focus":["architecture drivers","quality attributes","trade-off analysis","ADRs","failure-mode analysis","security boundaries","evolution and migration","operational ownership"],"limitations":"Architecture scores are reviewer judgments and depend on evidence quality. A high score does not prove that the design meets real load, security, or availability needs."},OPS=new Set(["<","<=","==",">=",">"]);
function evaluate(config){
 if(!config.subject.trim()||!config.rules.length||!config.controls.length)throw new TypeError("Subject, metrics, and controls are required.");
 const findings=[],actions=[];
 for(const [name,a,op,b,rationale] of config.rules){
  if(!OPS.has(op)||![a,b].every(x=>typeof x==="number"&&Number.isFinite(x)))throw new TypeError("Invalid metric: "+name);
  const passed=op==="<"?a<b:op==="<="?a<=b:op==="=="?a===b:op===">="?a>=b:a>b;
  findings.push({name,type:"metric",passed,observed:a,operator:op,target:b,rationale});
  if(!passed)actions.push("Remediate "+name+": "+rationale);
 }
 for(const [name,passed,rationale] of config.controls){
  if(typeof passed!=="boolean")throw new TypeError("Control must be boolean: "+name);
  findings.push({name,type:"control",passed,rationale});if(!passed)actions.push("Implement or verify "+name+": "+rationale);
 }
 const total=findings.length,count=findings.filter(x=>x.passed).length;
 return {topic:config.title,subject:"Production platform review",score_percent:Number((100*count/total).toFixed(2)),
  passed_checks:count,total_checks:total,status:count===total?"PASS":"ACTION_REQUIRED",
  findings,recommended_actions:actions,limitations:config.limitations};
}
if(require.main===module){try{const r=evaluate(CONFIG);console.log(JSON.stringify(r,null,4));if(r.status!=="PASS")process.exitCode=2;}
 catch(e){console.error("Assessment error:",e.message);process.exitCode=1;}}
module.exports={evaluate};
