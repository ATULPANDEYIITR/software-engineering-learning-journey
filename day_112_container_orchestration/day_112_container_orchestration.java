// Kubernetes Workload Deployment Readiness Evaluator | Container Orchestration
// Compile: javac day_112_container_orchestration.java
// Run: java Day112ContainerOrchestration
import java.util.*;
import java.util.Locale;
class Day112ContainerOrchestration {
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
            new Rule("desired_replicas",3,">=",3,"The workload should have the minimum number of replicas required by its availability design."),
            new Rule("unavailable_replicas",0,"==",0,"The rollout should not leave replicas unavailable at the assessment point."),
            new Rule("containers_with_resource_limits_pct",92,">=",100,"All production containers should have resource limits to constrain noisy-neighbour effects."),
            new Rule("readiness_probe_coverage_pct",100,">=",100,"Traffic should be sent only to pods that have passed readiness checks.")
        );
        List<Control> controls=List.of(
            new Control("service_accounts_use_least_privilege",true,"Avoid default or broadly privileged service accounts."),
            new Control("network_policies_restrict_traffic",false,"Define allowed ingress and egress paths between namespaces and workloads."),
            new Control("pod_security_context_configured",true,"Set non-root execution and drop unnecessary Linux capabilities."),
            new Control("pod_disruption_budget_defined",true,"Protect minimum service capacity during voluntary disruptions."),
            new Control("rolling_update_and_rollback_tested",true,"Verify rollout health checks and a tested rollback path.")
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
        System.out.println("Container Orchestration"); System.out.println("Subject: Production platform review");
        System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total); System.out.println("Status: "+status);
        System.out.println("Findings:"); findings.forEach(x->System.out.println(" - "+x));
        System.out.println("Recommended actions:"); actions.forEach(x->System.out.println(" - "+x));
        if(!status.equals("PASS")) System.exit(2);
      } catch(IllegalArgumentException e) { System.err.println("Assessment error: "+e.getMessage()); System.exit(1); }
    }
}
