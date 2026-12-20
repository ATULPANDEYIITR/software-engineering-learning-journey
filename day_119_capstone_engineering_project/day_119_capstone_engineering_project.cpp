// Production-Grade Service Platform Capstone Evaluator | Capstone Engineering Project
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_capstone_engineering_project.cpp -o assessment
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
 vector<Rule>rules={
{"automated_test_coverage_pct",91,">=",85,"Core business logic and important failure paths should have meaningful automated tests."},
{"api_p95_latency_ms",220,"<=",250,"The service should meet its user-facing latency budget under representative load."},
{"measured_availability_pct",99.95,">=",99.9,"The service should meet its defined availability objective in the test window."},
{"open_critical_vulnerabilities",0,"==",0,"Unresolved critical vulnerabilities must block release or require a formal emergency exception."},
{"days_since_restore_exercise",25,"<=",30,"A recent restore exercise provides evidence that backup procedures work."}
 };
 vector<Control>controls={
{"requirements_and_acceptance_criteria_traceable",true,"Connect user and system requirements to acceptance criteria and test evidence."},
{"architecture_and_data_flows_documented",true,"Document service boundaries, dependencies, data ownership, and trust boundaries."},
{"ci_pipeline_runs_required_checks",true,"Run builds, tests, and security checks consistently before release."},
{"deployment_rollback_proven",false,"Demonstrate a safe rollback or roll-forward path with data compatibility considered."},
{"monitoring_alerts_and_runbooks_ready",true,"Provide actionable alerts, service dashboards, and operator runbooks."},
{"privacy_and_data_retention_reviewed",true,"Review sensitive data handling, retention, access, and deletion requirements."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Rules and controls are required.");
 vector<string>findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric values must be finite.");bool ok=test(r.value,r.op,r.target);total++;if(ok)passed++;ostringstream s;s<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;findings.push_back(s.str());if(!ok)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){total++;if(c.passed)passed++;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Capstone Engineering Project\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
