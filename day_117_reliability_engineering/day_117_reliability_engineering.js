"use strict";
/* SLI SLO SLA and Error Budget Evaluator | Reliability Engineering | node day_117_reliability_engineering.js */
const CONFIG={"day":117,"slug":"reliability_engineering","title":"Reliability Engineering","project":"SLI SLO SLA and Error Budget Evaluator","objective":"Define measurable reliability indicators, objectives, service commitments, and error-budget actions.","problem":"Reliability engineering replaces vague availability claims with measurable indicators and explicit objectives. An SLI measures observed service behavior, an SLO defines the internal target, and an SLA expresses an external commitment. Error budgets make the reliability-versus-change trade-off visible.","scenario":"A customer-facing API has a monthly availability objective and an error-budget policy. The assessment checks actual availability, budget remaining, recovery time, alert coverage, ownership, and incident learning.","description":"A reliability scorecard that evaluates service objectives and signals and highlights when error-budget action is required.","rules":[["observed_availability_pct",99.92,">=",99.9,"Measured availability should meet or exceed the service-level objective for the selected window."],["error_budget_remaining_pct",18,">=",10,"The remaining error budget should stay above the escalation threshold."],["mean_time_to_recovery_minutes",22,"<=",30,"Recovery time should remain within the operational recovery target."],["critical_alert_coverage_pct",92,">=",95,"Critical user-impacting failure modes should have actionable alert coverage."]],"controls":[["service_level_indicators_documented",true,"Define the exact good-event and total-event measurements."],["slo_owner_and_review_cadence_assigned",true,"Assign an owner and review objectives using service evidence."],["error_budget_policy_defined",true,"Document how release pace changes when the budget is consumed."],["burn_rate_alerts_configured",false,"Alert on fast budget consumption before the full window target is breached."],["incident_reviews_track_corrective_actions",true,"Use blameless learning reviews and track corrective actions to completion."]],"focus":["SLI","SLO","SLA","availability measurement","latency and error indicators","error budgets","burn-rate alerts","incident learning"],"limitations":"Availability and error-budget calculations depend on the exact SLI definition, time window, exclusions, and event aggregation. This example does not establish a legal SLA or contractual entitlement."},OPS=new Set(["<","<=","==",">=",">"]);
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
