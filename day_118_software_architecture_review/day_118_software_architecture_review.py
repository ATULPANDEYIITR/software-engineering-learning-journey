#!/usr/bin/env python3
"""Architecture Quality and Decision Review Scorecard | Software Architecture Review | python day_118_software_architecture_review.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":118,"slug":"software_architecture_review","title":"Software Architecture Review","project":"Architecture Quality and Decision Review Scorecard","objective":"Review architecture against quality attributes, constraints, risks, and documented trade-offs.","problem":"An architecture review tests whether a system structure supports its business and technical requirements. It should consider quality attributes, boundaries, data ownership, failure modes, security, operations, and migration risk rather than treating one diagram or technology choice as proof of quality.","scenario":"A team reviews a service-oriented order platform before expanding to more regions. Reviewers score modularity, capacity headroom, single points of failure, ADR coverage, security, operational ownership, and migration readiness.","description":"A review scorecard that records measurable architecture indicators and evidence-backed review controls.","rules":[["modularity_review_score",4,">=",4,"The design should have clear boundaries and manageable dependency direction."],["peak_capacity_headroom_pct",30,">=",25,"Capacity planning should leave an agreed margin above expected peak demand."],["unmitigated_critical_single_points",1,"==",0,"Critical single points of failure must be removed or formally accepted with compensating controls."],["architecture_decision_record_coverage_pct",90,">=",90,"Material architectural decisions should have a recorded context, choice, and consequences."]],"controls":[["quality_attributes_prioritized",true,"Rank availability, security, performance, cost, and maintainability for the actual workload."],["security_and_threat_model_reviewed",true,"Include trust boundaries, sensitive data, and threat mitigations in the review."],["migration_and_rollback_path_documented",false,"Document a staged migration, compatibility plan, and safe rollback approach."],["operational_ownership_defined",true,"Assign responsibility for alerts, upgrades, incident response, and service lifecycle."]],"focus":["architecture drivers","quality attributes","trade-off analysis","ADRs","failure-mode analysis","security boundaries","evolution and migration","operational ownership"],"limitations":"Architecture scores are reviewer judgments and depend on evidence quality. A high score does not prove that the design meets real load, security, or availability needs."}''')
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
