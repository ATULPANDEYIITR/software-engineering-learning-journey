// Architecture Quality and Decision Review Scorecard | Software Architecture Review
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_software_architecture_review.cpp -o assessment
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
{"modularity_review_score",4,">=",4,"The design should have clear boundaries and manageable dependency direction."},
{"peak_capacity_headroom_pct",30,">=",25,"Capacity planning should leave an agreed margin above expected peak demand."},
{"unmitigated_critical_single_points",1,"==",0,"Critical single points of failure must be removed or formally accepted with compensating controls."},
{"architecture_decision_record_coverage_pct",90,">=",90,"Material architectural decisions should have a recorded context, choice, and consequences."}
 };
 vector<Control> controls={
{"quality_attributes_prioritized",true,"Rank availability, security, performance, cost, and maintainability for the actual workload."},
{"security_and_threat_model_reviewed",true,"Include trust boundaries, sensitive data, and threat mitigations in the review."},
{"migration_and_rollback_path_documented",false,"Document a staged migration, compatibility plan, and safe rollback approach."},
{"operational_ownership_defined",true,"Assign responsibility for alerts, upgrades, incident response, and service lifecycle."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Rules and controls are required.");
 vector<string> findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric values must be finite.");
 bool ok=test(r.value,r.op,r.target);total++;if(ok)passed++;ostringstream s;s<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;findings.push_back(s.str());if(!ok)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){total++;if(c.passed)passed++;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Software Architecture Review\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
