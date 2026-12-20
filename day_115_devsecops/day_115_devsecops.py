#!/usr/bin/env python3
"""DevSecOps Pipeline Security Gate Evaluator | DevSecOps | Run: python day_115_devsecops.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":115,"slug":"devsecops","title":"DevSecOps","project":"DevSecOps Pipeline Security Gate Evaluator","objective":"Integrate security checks into development and delivery pipelines without treating scanning as a substitute for engineering review.","problem":"DevSecOps integrates security into planning, coding, building, testing, and release. A pipeline is not secure merely because scanners run; findings need severity thresholds, ownership, remediation, artifact integrity, and release decisions that are enforced consistently.","scenario":"A release pipeline is assessed before production deployment. It records critical findings, test pass percentage, open dependency vulnerabilities, and whether SAST, secret scanning, SBOM creation, artifact signing, and protected-branch approvals are enforced.","description":"A pipeline release gate that combines security and quality metrics with verifiable supply-chain controls.","rules":[["unresolved_critical_security_findings",0,"==",0,"Critical security findings must block a release unless an approved emergency exception exists."],["automated_test_pass_pct",98,">=",95,"The build should meet the agreed automated test pass threshold."],["unresolved_high_dependency_vulnerabilities",2,"==",0,"High-risk vulnerable dependencies require remediation or a documented exception."],["build_provenance_coverage_pct",100,">=",100,"Released artifacts should be traceable to a controlled source revision and build process."]],"controls":[["static_application_security_testing_enabled",true,"Run and triage static application security testing in the pipeline."],["secret_scanning_enabled",true,"Detect credentials before they enter repository history or artifacts."],["software_bill_of_materials_generated",true,"Generate and retain an SBOM for each release artifact."],["release_artifacts_signed_and_verified",false,"Sign build outputs and verify signatures before deployment."],["branch_protection_and_required_reviews_enabled",true,"Require controlled review and status checks before protected branch changes."]],"focus":["shift-left security","SAST","DAST","software composition analysis","secret scanning","SBOM","artifact signing","policy gates","security exceptions"],"limitations":"The evaluator records reported pipeline evidence; it does not execute scanners or attest an artifact. Tool coverage, false positives, severity policy, and signing-key custody require separate review."}''')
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
