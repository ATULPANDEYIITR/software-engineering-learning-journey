// Cloud-Native Service Readiness and Resilience Evaluator | Cloud-Native Engineering
// Compile: javac day_113_cloud_native_engineering.java
// Run: java Day113CloudNativeEngineering
import java.util.*;
import java.util.Locale;
class Day113CloudNativeEngineering {
    record Rule(String name,double observed,String operator,double target,String rationale) {}
    record Control(String name,boolean passed,String rationale) {}
    static boolean compare(double a,String op,double b) {
        return switch(op) { case "<" -> a<b; case "<=" -> a<=b; case "==" -> a==b;
            case ">=" -> a>=b; case ">" -> a>b;
            default -> throw new IllegalArgumentException("Unsupported comparison operator."); };
    }
    public static void main(String[] args) {
      try {
        List<Rule> rules=List.of(
            new Rule("maximum_autoscaling_instances",8,">=",5,"The configured scale range should support forecast peak demand with headroom."),
            new Rule("dependency_recovery_seconds",42,"<=",60,"The service should recover from a transient dependency failure within the agreed budget."),
            new Rule("monthly_cost_estimate",12800,"<=",15000,"The design should remain within the approved cost envelope under the stated workload."),
            new Rule("availability_zones_used",2,">=",2,"Critical components should span independent failure zones where supported.")
        );
        List<Control> controls=List.of(
            new Control("managed_database_backup_and_restore_verified",true,"Confirm managed backup retention and perform restoration exercises."),
            new Control("autoscaling_signal_is_meaningful",true,"Scale on suitable workload signals rather than CPU alone when CPU is not the limiting resource."),
            new Control("timeouts_retries_and_backoff_configured",true,"Use bounded timeouts, capped retries, and backoff to avoid retry storms."),
            new Control("logs_metrics_and_traces_correlated",true,"Use consistent service identity and trace context across dependencies."),
            new Control("data_residency_and_region_constraints_reviewed",false,"Validate data location, cross-region transfer, and service availability obligations.")
        );
        if(rules.isEmpty()||controls.isEmpty()) throw new IllegalArgumentException("Rules and controls are required.");
        List<String> findings=new ArrayList<>(),actions=new ArrayList<>(); int passed=0,total=0;
        for(Rule r:rules) {
            if(!Double.isFinite(r.observed())||!Double.isFinite(r.target())) throw new IllegalArgumentException("Metric values must be finite.");
            boolean ok=compare(r.observed(),r.operator(),r.target()); total++; if(ok)passed++;
            findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.observed(),r.operator(),r.target(),r.rationale()));
            if(!ok)actions.add("Remediate "+r.name()+": "+r.rationale());
        }
        for(Control c:controls) { total++; if(c.passed())passed++;
            findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.rationale());
            if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.rationale());
        }
        double score=100.0*passed/total; String status=passed==total?"PASS":"ACTION_REQUIRED";
        System.out.println("Cloud-Native Engineering"); System.out.println("Subject: Production platform review");
        System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total); System.out.println("Status: "+status);
        System.out.println("Findings:"); findings.forEach(x->System.out.println(" - "+x));
        System.out.println("Recommended actions:"); actions.forEach(x->System.out.println(" - "+x));
        if(!status.equals("PASS")) System.exit(2);
      } catch(IllegalArgumentException e) { System.err.println("Assessment error: "+e.getMessage()); System.exit(1); }
    }
}
