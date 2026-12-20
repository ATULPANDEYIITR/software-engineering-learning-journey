// Container Image and Runtime Configuration Assessor | Containerization
// Compile: javac day_111_containerization.java
// Run: java Day111Containerization
import java.util.*;
import java.util.Locale;
class Day111Containerization {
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
            new Rule("critical_vulnerabilities",0,"==",0,"No unresolved critical image vulnerability should be accepted by the standard release gate."),
            new Rule("high_vulnerabilities",2,"==",0,"High-severity findings need remediation or formally approved, time-bound exceptions."),
            new Rule("image_age_days",12,"<=",30,"Images should be rebuilt regularly to incorporate base-image and package updates."),
            new Rule("image_layers_mb",185,"<=",250,"A sensible image-size budget reduces transfer time and unnecessary software.")
        );
        List<Control> controls=List.of(
            new Control("base_image_pinned_by_digest",true,"Use an immutable image digest so builds do not silently change when a tag moves."),
            new Control("container_runs_as_non_root",true,"Avoid running application processes with root privileges."),
            new Control("read_only_root_filesystem_enabled",true,"Make the root filesystem read-only where the workload permits it."),
            new Control("health_check_defined",true,"Expose a meaningful health signal for runtime supervision."),
            new Control("secrets_excluded_from_image",false,"Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments.")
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
        System.out.println("Containerization"); System.out.println("Subject: Production platform review");
        System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total); System.out.println("Status: "+status);
        System.out.println("Findings:"); findings.forEach(x->System.out.println(" - "+x));
        System.out.println("Recommended actions:"); actions.forEach(x->System.out.println(" - "+x));
        if(!status.equals("PASS")) System.exit(2);
      } catch(IllegalArgumentException e) { System.err.println("Assessment error: "+e.getMessage()); System.exit(1); }
    }
}
