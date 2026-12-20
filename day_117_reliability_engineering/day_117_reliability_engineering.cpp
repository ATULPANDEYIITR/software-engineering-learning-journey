// SLI SLO SLA and Error Budget Evaluator | Reliability Engineering
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_reliability_engineering.cpp -o assessment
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
{"observed_availability_pct",99.92,">=",99.9,"Measured availability should meet or exceed the service-level objective for the selected window."},
{"error_budget_remaining_pct",18,">=",10,"The remaining error budget should stay above the escalation threshold."},
{"mean_time_to_recovery_minutes",22,"<=",30,"Recovery time should remain within the operational recovery target."},
{"critical_alert_coverage_pct",92,">=",95,"Critical user-impacting failure modes should have actionable alert coverage."}
 };
 vector<Control> controls={
{"service_level_indicators_documented",true,"Define the exact good-event and total-event measurements."},
{"slo_owner_and_review_cadence_assigned",true,"Assign an owner and review objectives using service evidence."},
{"error_budget_policy_defined",true,"Document how release pace changes when the budget is consumed."},
{"burn_rate_alerts_configured",false,"Alert on fast budget consumption before the full window target is breached."},
{"incident_reviews_track_corrective_actions",true,"Use blameless learning reviews and track corrective actions to completion."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Rules and controls are required.");
 vector<string> findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric values must be finite.");
 bool ok=test(r.value,r.op,r.target);total++;if(ok)passed++;ostringstream s;s<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;findings.push_back(s.str());if(!ok)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){total++;if(c.passed)passed++;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Reliability Engineering\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
