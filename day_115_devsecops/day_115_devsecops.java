// DevSecOps Pipeline Security Gate Evaluator | DevSecOps
// javac day_115_devsecops.java && java Day115Devsecops
import java.util.*;
import java.util.Locale;
class Day115Devsecops{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String op,double b){return switch(op){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("unresolved_critical_security_findings",0,"==",0,"Critical security findings must block a release unless an approved emergency exception exists."),
new Rule("automated_test_pass_pct",98,">=",95,"The build should meet the agreed automated test pass threshold."),
new Rule("unresolved_high_dependency_vulnerabilities",2,"==",0,"High-risk vulnerable dependencies require remediation or a documented exception."),
new Rule("build_provenance_coverage_pct",100,">=",100,"Released artifacts should be traceable to a controlled source revision and build process.")
 );
 List<Control>controls=List.of(
new Control("static_application_security_testing_enabled",true,"Run and triage static application security testing in the pipeline."),
new Control("secret_scanning_enabled",true,"Detect credentials before they enter repository history or artifacts."),
new Control("software_bill_of_materials_generated",true,"Generate and retain an SBOM for each release artifact."),
new Control("release_artifacts_signed_and_verified",false,"Sign build outputs and verify signatures before deployment."),
new Control("branch_protection_and_required_reviews_enabled",true,"Require controlled review and status checks before protected branch changes.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Metrics and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric must be finite.");
 boolean good=test(r.value(),r.op(),r.target());total++;if(good)passed++;
 findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),good?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));
 if(!good)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("DevSecOps");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);
 System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));
 System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
