// Infrastructure Plan and Policy Compliance Evaluator | Infrastructure as Code
// g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_infrastructure_as_code.cpp -o assessment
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
bool test(double a,const string& op,double b){
 if(op=="<")return a<b;if(op=="<=")return a<=b;if(op=="==")return a==b;
 if(op==">=")return a>=b;if(op==">")return a>b;throw invalid_argument("Invalid operator.");
}
int main(){try{
 vector<Rule> rules={
{"public_storage_resources",1,"==",0,"Public storage resources should be explicitly approved and protected by access policy."},
{"unencrypted_resources",0,"==",0,"Data stores and communication paths must use the required encryption controls."},
{"unapproved_changes",1,"==",0,"Every infrastructure change must be linked to an authorized review and change record."},
{"drifted_resources",3,"==",0,"Unexpected live changes should be reconciled before the next deployment."}
 };
 vector<Control> controls={
{"plan_reviewed_before_apply",true,"Review the generated plan before making infrastructure changes."},
{"policy_as_code_checks_enabled",true,"Evaluate security and compliance rules automatically in the pipeline."},
{"remote_state_encrypted_and_locked",true,"Protect state confidentiality and prevent concurrent state corruption."},
{"secret_scanning_enabled_for_templates",false,"Detect embedded credentials and sensitive values before a plan is applied."},
{"module_versions_are_pinned",true,"Pin reusable module versions to make infrastructure changes reproducible."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Metrics and controls are required.");
 vector<string> findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric must be finite.");
 bool good=test(r.value,r.op,r.target);++total;if(good)++passed;
 ostringstream line;line<<r.name<<": "<<(good?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;
 findings.push_back(line.str());if(!good)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){++total;if(c.passed)++passed;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);
 if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Infrastructure as Code\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
