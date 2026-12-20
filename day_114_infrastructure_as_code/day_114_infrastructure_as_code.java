// Infrastructure Plan and Policy Compliance Evaluator | Infrastructure as Code
// javac day_114_infrastructure_as_code.java && java Day114InfrastructureAsCode
import java.util.*;
import java.util.Locale;
class Day114InfrastructureAsCode{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String op,double b){return switch(op){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("public_storage_resources",1,"==",0,"Public storage resources should be explicitly approved and protected by access policy."),
new Rule("unencrypted_resources",0,"==",0,"Data stores and communication paths must use the required encryption controls."),
new Rule("unapproved_changes",1,"==",0,"Every infrastructure change must be linked to an authorized review and change record."),
new Rule("drifted_resources",3,"==",0,"Unexpected live changes should be reconciled before the next deployment.")
 );
 List<Control>controls=List.of(
new Control("plan_reviewed_before_apply",true,"Review the generated plan before making infrastructure changes."),
new Control("policy_as_code_checks_enabled",true,"Evaluate security and compliance rules automatically in the pipeline."),
new Control("remote_state_encrypted_and_locked",true,"Protect state confidentiality and prevent concurrent state corruption."),
new Control("secret_scanning_enabled_for_templates",false,"Detect embedded credentials and sensitive values before a plan is applied."),
new Control("module_versions_are_pinned",true,"Pin reusable module versions to make infrastructure changes reproducible.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Metrics and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric must be finite.");
 boolean good=test(r.value(),r.op(),r.target());total++;if(good)passed++;
 findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),good?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));
 if(!good)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Infrastructure as Code");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);
 System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));
 System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
