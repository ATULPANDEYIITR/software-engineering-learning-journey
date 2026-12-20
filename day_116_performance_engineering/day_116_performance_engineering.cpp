// Performance Benchmark and Bottleneck Assessment | Performance Engineering
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_performance_engineering.cpp -o assessment
#include <cmath>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Rule{string name;double value;string op;double target;string reason;};
struct Control{string name;bool passed;string reason;};
bool test(double a,const string&o,double b){if(o=="<")return a<b;if(o=="<=")return a<=b;if(o=="==")return a==b;if(o==">=")return a>=b;if(o==">")return a>b;throw invalid_argument("Invalid operator.");}
int main(){try{
 vector<Rule> rules={
{"p95_latency_ms",240,"<=",250,"The 95th percentile should remain within the user-facing latency budget."},
{"p99_latency_ms",510,"<=",500,"The 99th percentile reveals slow outliers that averages can conceal."},
{"error_rate_pct",0.4,"<=",1,"The request failure rate should remain below the defined performance test ceiling."},
{"throughput_requests_per_second",1200,">=",1000,"Sustained throughput should meet the workload's forecast demand."}
 };
 vector<Control> controls={
{"representative_load_profile_defined",true,"Use realistic request mixes, concurrency, data sizes, and dependency behavior."},
{"baseline_benchmark_saved",true,"Retain a comparable baseline so regressions are measurable."},
{"cpu_and_memory_profiling_completed",false,"Use profilers and resource metrics to identify the actual bottleneck before optimizing."},
{"performance_regression_check_automated",true,"Run a consistent performance check for important changes."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Rules and controls are required.");
 vector<string> findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric values must be finite.");
 bool ok=test(r.value,r.op,r.target);total++;if(ok)passed++;ostringstream s;s<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;findings.push_back(s.str());if(!ok)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){total++;if(c.passed)passed++;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Performance Engineering\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
