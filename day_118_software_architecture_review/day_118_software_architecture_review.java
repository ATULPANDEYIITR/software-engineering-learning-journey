// Architecture Quality and Decision Review Scorecard | Software Architecture Review
// javac day_118_software_architecture_review.java && java Day118SoftwareArchitectureReview
import java.util.*;
import java.util.Locale;
class Day118SoftwareArchitectureReview{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String o,double b){return switch(o){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("modularity_review_score",4,">=",4,"The design should have clear boundaries and manageable dependency direction."),
new Rule("peak_capacity_headroom_pct",30,">=",25,"Capacity planning should leave an agreed margin above expected peak demand."),
new Rule("unmitigated_critical_single_points",1,"==",0,"Critical single points of failure must be removed or formally accepted with compensating controls."),
new Rule("architecture_decision_record_coverage_pct",90,">=",90,"Material architectural decisions should have a recorded context, choice, and consequences.")
 );
 List<Control>controls=List.of(
new Control("quality_attributes_prioritized",true,"Rank availability, security, performance, cost, and maintainability for the actual workload."),
new Control("security_and_threat_model_reviewed",true,"Include trust boundaries, sensitive data, and threat mitigations in the review."),
new Control("migration_and_rollback_path_documented",false,"Document a staged migration, compatibility plan, and safe rollback approach."),
new Control("operational_ownership_defined",true,"Assign responsibility for alerts, upgrades, incident response, and service lifecycle.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Rules and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric values must be finite.");boolean ok=test(r.value(),r.op(),r.target());total++;if(ok)passed++;findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));if(!ok)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Software Architecture Review");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
