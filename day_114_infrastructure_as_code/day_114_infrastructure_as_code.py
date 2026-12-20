#!/usr/bin/env python3
"""Infrastructure Plan and Policy Compliance Evaluator | Infrastructure as Code | Run: python day_114_infrastructure_as_code.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":114,"slug":"infrastructure_as_code","title":"Infrastructure as Code","project":"Infrastructure Plan and Policy Compliance Evaluator","objective":"Manage infrastructure through versioned, reviewable declarations and enforce policy before provisioning.","problem":"Infrastructure as Code (IaC) makes infrastructure repeatable, reviewable, and testable. A plan can still create public storage, omit encryption, grant broad administration rights, contain secrets, or drift from the approved declaration. Policy checks should run before changes are applied.","scenario":"A Terraform-style infrastructure plan for a production environment is reviewed. The assessment checks public exposure, encryption, unapproved changes, drift, peer review, state protection, and secret scanning.","description":"A pre-apply infrastructure plan assessment that reports policy violations and control gaps.","rules":[["public_storage_resources",1,"==",0,"Public storage resources should be explicitly approved and protected by access policy."],["unencrypted_resources",0,"==",0,"Data stores and communication paths must use the required encryption controls."],["unapproved_changes",1,"==",0,"Every infrastructure change must be linked to an authorized review and change record."],["drifted_resources",3,"==",0,"Unexpected live changes should be reconciled before the next deployment."]],"controls":[["plan_reviewed_before_apply",true,"Review the generated plan before making infrastructure changes."],["policy_as_code_checks_enabled",true,"Evaluate security and compliance rules automatically in the pipeline."],["remote_state_encrypted_and_locked",true,"Protect state confidentiality and prevent concurrent state corruption."],["secret_scanning_enabled_for_templates",false,"Detect embedded credentials and sensitive values before a plan is applied."],["module_versions_are_pinned",true,"Pin reusable module versions to make infrastructure changes reproducible."]],"focus":["declarative infrastructure","Terraform plan and apply","state files","state locking","policy as code","drift detection","module version pinning","change review"],"limitations":"This assessment uses sample plan findings. It does not parse HCL, contact a cloud provider, or apply infrastructure. Validate the actual plan, provider configuration, and state backend before deployment."}''')
OPS={"<","<=","==",">=",">"}
def evaluate(config):
    if not config["subject"].strip() or not config["rules"] or not config["controls"]:
        raise ValueError("Subject, metric rules, and controls are required.")
    findings=[]; actions=[]
    for name, observed, op, target, rationale in config["rules"]:
        if op not in OPS or not all(isinstance(x,(int,float)) and not isinstance(x,bool) and math.isfinite(x) for x in (observed,target)):
            raise ValueError(f"Invalid metric evidence: {name}")
        passed={"<":observed<target,"<=":observed<=target,"==":observed==target,">=":observed>=target,">":observed>target}[op]
        findings.append({"name":name,"type":"metric","passed":passed,"observed":observed,"operator":op,"target":target,"rationale":rationale})
        if not passed: actions.append(f"Remediate {name}: {rationale}")
    for name, passed, rationale in config["controls"]:
        if type(passed) is not bool: raise ValueError(f"Control must be boolean: {name}")
        findings.append({"name":name,"type":"control","passed":passed,"rationale":rationale})
        if not passed: actions.append(f"Implement or verify {name}: {rationale}")
    total=len(findings); count=sum(x["passed"] for x in findings); score=round(100*count/total,2)
    return {"topic":config["title"],"subject":"Production platform review","score_percent":score,
            "passed_checks":count,"total_checks":total,"status":"PASS" if count==total else "ACTION_REQUIRED",
            "findings":findings,"recommended_actions":actions,"limitations":config["limitations"]}
if __name__=="__main__":
    try:
        result=evaluate(CONFIG); print(json.dumps(result,indent=4)); sys.exit(0 if result["status"]=="PASS" else 2)
    except (ValueError,TypeError,KeyError) as error:
        print(f"Assessment error: {error}",file=sys.stderr); sys.exit(1)
