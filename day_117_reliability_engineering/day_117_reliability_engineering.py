#!/usr/bin/env python3
"""SLI SLO SLA and Error Budget Evaluator | Reliability Engineering | python day_117_reliability_engineering.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":117,"slug":"reliability_engineering","title":"Reliability Engineering","project":"SLI SLO SLA and Error Budget Evaluator","objective":"Define measurable reliability indicators, objectives, service commitments, and error-budget actions.","problem":"Reliability engineering replaces vague availability claims with measurable indicators and explicit objectives. An SLI measures observed service behavior, an SLO defines the internal target, and an SLA expresses an external commitment. Error budgets make the reliability-versus-change trade-off visible.","scenario":"A customer-facing API has a monthly availability objective and an error-budget policy. The assessment checks actual availability, budget remaining, recovery time, alert coverage, ownership, and incident learning.","description":"A reliability scorecard that evaluates service objectives and signals and highlights when error-budget action is required.","rules":[["observed_availability_pct",99.92,">=",99.9,"Measured availability should meet or exceed the service-level objective for the selected window."],["error_budget_remaining_pct",18,">=",10,"The remaining error budget should stay above the escalation threshold."],["mean_time_to_recovery_minutes",22,"<=",30,"Recovery time should remain within the operational recovery target."],["critical_alert_coverage_pct",92,">=",95,"Critical user-impacting failure modes should have actionable alert coverage."]],"controls":[["service_level_indicators_documented",true,"Define the exact good-event and total-event measurements."],["slo_owner_and_review_cadence_assigned",true,"Assign an owner and review objectives using service evidence."],["error_budget_policy_defined",true,"Document how release pace changes when the budget is consumed."],["burn_rate_alerts_configured",false,"Alert on fast budget consumption before the full window target is breached."],["incident_reviews_track_corrective_actions",true,"Use blameless learning reviews and track corrective actions to completion."]],"focus":["SLI","SLO","SLA","availability measurement","latency and error indicators","error budgets","burn-rate alerts","incident learning"],"limitations":"Availability and error-budget calculations depend on the exact SLI definition, time window, exclusions, and event aggregation. This example does not establish a legal SLA or contractual entitlement."}''')
def evaluate(config):
    if not config["subject"].strip() or not config["rules"] or not config["controls"]:
        raise ValueError("Assessment subject, rules, and controls are required.")
    findings=[];actions=[]
    for name,a,op,b,reason in config["rules"]:
        if op not in {"<","<=","==",">=",">"} or any(isinstance(v,bool) or not isinstance(v,(int,float)) or not math.isfinite(v) for v in (a,b)):
            raise ValueError(f"Invalid metric evidence: {name}")
        passed={"<":a<b,"<=":a<=b,"==":a==b,">=":a>=b,">":a>b}[op]
        findings.append({"name":name,"type":"metric","passed":passed,"observed":a,"operator":op,"target":b,"rationale":reason})
        if not passed: actions.append(f"Remediate {name}: {reason}")
    for name,passed,reason in config["controls"]:
        if type(passed) is not bool: raise ValueError(f"Control result must be boolean: {name}")
        findings.append({"name":name,"type":"control","passed":passed,"rationale":reason})
        if not passed: actions.append(f"Implement or verify {name}: {reason}")
    total=len(findings);count=sum(x["passed"] for x in findings);score=round(100*count/total,2)
    return {"topic":config["title"],"subject":"Production platform review","score_percent":score,
      "passed_checks":count,"total_checks":total,"status":"PASS" if count==total else "ACTION_REQUIRED",
      "findings":findings,"recommended_actions":actions,"limitations":config["limitations"]}
if __name__=="__main__":
    try:
        result=evaluate(CONFIG);print(json.dumps(result,indent=4));sys.exit(0 if result["status"]=="PASS" else 2)
    except (ValueError,TypeError,KeyError) as error:
        print(f"Assessment error: {error}",file=sys.stderr);sys.exit(1)
