#!/usr/bin/env python3
"""120-Day Software Engineering Portfolio and Mastery Evaluator | Software Engineering Mastery | python day_120_software_engineering_mastery.py"""
import json, math, sys
CONFIG=json.loads(r'''{"day":120,"slug":"software_engineering_mastery","title":"Software Engineering Mastery","project":"120-Day Software Engineering Portfolio and Mastery Evaluator","objective":"Review end-to-end engineering capability, portfolio evidence, architecture communication, and technical interview readiness.","problem":"Engineering mastery is demonstrated by the ability to frame a problem, choose and explain trade-offs, build maintainable software, test failure paths, secure and operate a system, and communicate decisions. Completing topics is not enough; each skill should be supported by working examples and clear evidence.","scenario":"A learner completes a 120-day software engineering journey and prepares a portfolio review. The final assessment checks project evidence, language implementations, architecture decisions, validation coverage, production thinking, security, operations, and technical communication.","description":"A final portfolio scorecard that turns a broad learning roadmap into evidence-backed mastery criteria and a prioritized improvement plan.","rules":[["portfolio_engineering_artifacts",12,">=",10,"The portfolio should contain several complete, documented examples rather than only isolated notes."],["independent_language_implementations",5,">=",5,"Demonstrate that core ideas can be expressed in multiple programming and data technologies."],["documented_architecture_decisions",5,">=",4,"Show decision context, considered alternatives, trade-offs, and consequences."],["validated_failure_and_edge_cases",10,">=",8,"Demonstrate input validation, error handling, boundary tests, and failure-path reasoning."],["technical_presentation_minutes",12,">=",10,"Explain one complete system clearly within a realistic technical presentation window."]],"controls":[["requirements_to_tests_traceability_demonstrated",true,"Show how requirements connect to design, implementation, and verification."],["code_quality_and_review_evidence_available",true,"Provide readable code, focused changes, review notes, and refactoring examples."],["security_and_privacy_boundaries_explained",true,"Explain identity, authorization, secrets, input trust, and data protection decisions."],["deployment_monitoring_and_recovery_explained",true,"Explain how the system is deployed, observed, restored, and improved."],["trade_offs_and_failure_modes_communicated",true,"Discuss alternatives, constraints, operational failure modes, and residual risk."],["personal_learning_gaps_and_next_steps_documented",false,"Record evidence-backed gaps and a prioritized plan for continued practice."]],"focus":["engineering fundamentals","programming and data structures","software design principles","architecture and system design","testing and quality","security engineering","delivery and DevOps","distributed systems and reliability","portfolio development","architecture presentation","technical interviews"],"limitations":"A numeric score cannot certify professional mastery. Reviewers should inspect actual repositories, run the code, discuss design choices, and validate that the learner can adapt principles to unfamiliar problems."}''')
def evaluate(config):
    if not config["subject"].strip() or not config["rules"] or not config["controls"]:
        raise ValueError("Subject, metric rules, and controls are required.")
    findings=[];actions=[]
    for name,a,op,b,reason in config["rules"]:
        if op not in {"<","<=","==",">=",">"} or any(isinstance(x,bool) or not isinstance(x,(int,float)) or not math.isfinite(x) for x in (a,b)):
            raise ValueError(f"Invalid metric evidence: {name}")
        passed={"<":a<b,"<=":a<=b,"==":a==b,">=":a>=b,">":a>b}[op]
        findings.append({"name":name,"type":"metric","passed":passed,"observed":a,"operator":op,"target":b,"rationale":reason})
        if not passed: actions.append(f"Remediate {name}: {reason}")
    for name,passed,reason in config["controls"]:
        if type(passed) is not bool: raise ValueError(f"Control result must be boolean: {name}")
        findings.append({"name":name,"type":"control","passed":passed,"rationale":reason})
        if not passed: actions.append(f"Implement or verify {name}: {reason}")
    total=len(findings);count=sum(x["passed"] for x in findings);score=round(100*count/total,2)
    return {"topic":config["title"],"subject":"Portfolio and capstone review","score_percent":score,
      "passed_checks":count,"total_checks":total,"status":"PASS" if count==total else "ACTION_REQUIRED",
      "findings":findings,"recommended_actions":actions,"limitations":config["limitations"]}
if __name__=="__main__":
    try:
        r=evaluate(CONFIG);print(json.dumps(r,indent=4));sys.exit(0 if r["status"]=="PASS" else 2)
    except (ValueError,TypeError,KeyError) as e:
        print(f"Assessment error: {e}",file=sys.stderr);sys.exit(1)
