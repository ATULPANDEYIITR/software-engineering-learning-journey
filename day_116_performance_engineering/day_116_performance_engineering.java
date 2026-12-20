// Performance Benchmark and Bottleneck Assessment | Performance Engineering
// javac day_116_performance_engineering.java && java Day116PerformanceEngineering
import java.util.*;
import java.util.Locale;
class Day116PerformanceEngineering{
 record Rule(String name,double value,String op,double target,String reason){}
 record Control(String name,boolean passed,String reason){}
 static boolean test(double a,String o,double b){return switch(o){case "<"->a<b;case "<="->a<=b;case "=="->a==b;case ">="->a>=b;case ">"->a>b;default->throw new IllegalArgumentException("Invalid operator.");};}
 public static void main(String[]args){try{
 List<Rule>rules=List.of(
new Rule("p95_latency_ms",240,"<=",250,"The 95th percentile should remain within the user-facing latency budget."),
new Rule("p99_latency_ms",510,"<=",500,"The 99th percentile reveals slow outliers that averages can conceal."),
new Rule("error_rate_pct",0.4,"<=",1,"The request failure rate should remain below the defined performance test ceiling."),
new Rule("throughput_requests_per_second",1200,">=",1000,"Sustained throughput should meet the workload's forecast demand.")
 );
 List<Control>controls=List.of(
new Control("representative_load_profile_defined",true,"Use realistic request mixes, concurrency, data sizes, and dependency behavior."),
new Control("baseline_benchmark_saved",true,"Retain a comparable baseline so regressions are measurable."),
new Control("cpu_and_memory_profiling_completed",false,"Use profilers and resource metrics to identify the actual bottleneck before optimizing."),
new Control("performance_regression_check_automated",true,"Run a consistent performance check for important changes.")
 );
 if(rules.isEmpty()||controls.isEmpty())throw new IllegalArgumentException("Rules and controls are required.");
 List<String>findings=new ArrayList<>(),actions=new ArrayList<>();int passed=0,total=0;
 for(Rule r:rules){if(!Double.isFinite(r.value())||!Double.isFinite(r.target()))throw new IllegalArgumentException("Metric values must be finite.");boolean ok=test(r.value(),r.op(),r.target());total++;if(ok)passed++;findings.add(String.format(Locale.ROOT,"%s: %s | %.2f %s %.2f | %s",r.name(),ok?"PASS":"FAIL",r.value(),r.op(),r.target(),r.reason()));if(!ok)actions.add("Remediate "+r.name()+": "+r.reason());}
 for(Control c:controls){total++;if(c.passed())passed++;findings.add(c.name()+": "+(c.passed()?"PASS":"FAIL")+" | "+c.reason());if(!c.passed())actions.add("Implement or verify "+c.name()+": "+c.reason());}
 double score=100.0*passed/total;System.out.println("Performance Engineering");System.out.printf(Locale.ROOT,"Score: %.2f%% (%d/%d)%n",score,passed,total);System.out.println("Status: "+(passed==total?"PASS":"ACTION_REQUIRED"));System.out.println("Findings:");findings.forEach(x->System.out.println(" - "+x));System.out.println("Actions:");actions.forEach(x->System.out.println(" - "+x));if(passed!=total)System.exit(2);
 }catch(IllegalArgumentException e){System.err.println("Assessment error: "+e.getMessage());System.exit(1);}}
}
