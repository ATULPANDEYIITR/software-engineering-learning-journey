// Production-Grade Service Platform Capstone Evaluator | Capstone Engineering Project
// javac day_119_capstone_engineering_project.java && java Day119CapstoneEngineeringProject
import java.util.*;
import java.util.Locale;
class Day119CapstoneEngineeringProject{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String o,double b){return switch(o){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("automated_test_coverage_pct",91,">=",85,"Core business logic and important failure paths should have meaningful automated tests."),
new Rule("api_p95_latency_ms",220,"<=",250,"The service should meet its user-facing latency budget under representative load."),
new Rule("measured_availability_pct",99.95,">=",99.9,"The service should meet its defined availability objective in the test window."),
new Rule("open_critical_vulnerabilities",0,"==",0,"Unresolved critical vulnerabilities must block release or require a formal emergency exception."),
new Rule("days_since_restore_exercise",25,"<=",30,"A recent restore exercise provides evidence that backup procedures work.")
 );
 List<Control>controls=List.of(
new Control("requirements_and_acceptance_criteria_traceable",true,"Connect user and system requirements to acceptance criteria and test evidence."),
new Control("architecture_and_data_flows_documented",true,"Document service boundaries, dependencies, data ownership, and trust boundaries."),
new Control("ci_pipeline_runs_required_checks",true,"Run builds, tests, and security checks consistently before release."),
new Control("deployment_rollback_proven",false,"Demonstrate a safe rollback or roll-forward path with data compatibility considered."),
new Control("monitoring_alerts_and_runbooks_ready",true,"Provide actionable alerts, service dashboards, and operator runbooks."),
new Control("privacy_and_data_retention_reviewed",true,"Review sensitive data handling, retention, access, and deletion requirements.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Rules and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric values must be finite.");boolean ok=test(r.value(),r.op(),r.target());total++;if(ok)passed++;findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));if(!ok)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Capstone Engineering Project");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
