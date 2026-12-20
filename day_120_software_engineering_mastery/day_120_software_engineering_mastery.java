// 120-Day Software Engineering Portfolio and Mastery Evaluator | Software Engineering Mastery
// javac day_120_software_engineering_mastery.java && java Day120SoftwareEngineeringMastery
import java.util.*;
import java.util.Locale;
class Day120SoftwareEngineeringMastery{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String o,double b){return switch(o){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("portfolio_engineering_artifacts",12,">=",10,"The portfolio should contain several complete, documented examples rather than only isolated notes."),
new Rule("independent_language_implementations",5,">=",5,"Demonstrate that core ideas can be expressed in multiple programming and data technologies."),
new Rule("documented_architecture_decisions",5,">=",4,"Show decision context, considered alternatives, trade-offs, and consequences."),
new Rule("validated_failure_and_edge_cases",10,">=",8,"Demonstrate input validation, error handling, boundary tests, and failure-path reasoning."),
new Rule("technical_presentation_minutes",12,">=",10,"Explain one complete system clearly within a realistic technical presentation window.")
 );
 List<Control>controls=List.of(
new Control("requirements_to_tests_traceability_demonstrated",true,"Show how requirements connect to design, implementation, and verification."),
new Control("code_quality_and_review_evidence_available",true,"Provide readable code, focused changes, review notes, and refactoring examples."),
new Control("security_and_privacy_boundaries_explained",true,"Explain identity, authorization, secrets, input trust, and data protection decisions."),
new Control("deployment_monitoring_and_recovery_explained",true,"Explain how the system is deployed, observed, restored, and improved."),
new Control("trade_offs_and_failure_modes_communicated",true,"Discuss alternatives, constraints, operational failure modes, and residual risk."),
new Control("personal_learning_gaps_and_next_steps_documented",false,"Record evidence-backed gaps and a prioritized plan for continued practice.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Rules and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric values must be finite.");boolean ok=test(r.value(),r.op(),r.target());total++;if(ok)passed++;findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));if(!ok)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Software Engineering Mastery");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
