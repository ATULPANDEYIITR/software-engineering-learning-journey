// SLI SLO SLA and Error Budget Evaluator | Reliability Engineering
// javac day_117_reliability_engineering.java && java Day117ReliabilityEngineering
import java.util.*;
import java.util.Locale;
class Day117ReliabilityEngineering{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String o,double b){return switch(o){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("observed_availability_pct",99.92,">=",99.9,"Measured availability should meet or exceed the service-level objective for the selected window."),
new Rule("error_budget_remaining_pct",18,">=",10,"The remaining error budget should stay above the escalation threshold."),
new Rule("mean_time_to_recovery_minutes",22,"<=",30,"Recovery time should remain within the operational recovery target."),
new Rule("critical_alert_coverage_pct",92,">=",95,"Critical user-impacting failure modes should have actionable alert coverage.")
 );
 List<Control>controls=List.of(
new Control("service_level_indicators_documented",true,"Define the exact good-event and total-event measurements."),
new Control("slo_owner_and_review_cadence_assigned",true,"Assign an owner and review objectives using service evidence."),
new Control("error_budget_policy_defined",true,"Document how release pace changes when the budget is consumed."),
new Control("burn_rate_alerts_configured",false,"Alert on fast budget consumption before the full window target is breached."),
new Control("incident_reviews_track_corrective_actions",true,"Use blameless learning reviews and track corrective actions to completion.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Rules and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric values must be finite.");boolean ok=test(r.value(),r.op(),r.target());total++;if(ok)passed++;findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));if(!ok)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Reliability Engineering");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
