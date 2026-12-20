// DevSecOps Pipeline Security Gate Evaluator | DevSecOps
// g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_devsecops.cpp -o assessment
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
{"unresolved_critical_security_findings",0,"==",0,"Critical security findings must block a release unless an approved emergency exception exists."},
{"automated_test_pass_pct",98,">=",95,"The build should meet the agreed automated test pass threshold."},
{"unresolved_high_dependency_vulnerabilities",2,"==",0,"High-risk vulnerable dependencies require remediation or a documented exception."},
{"build_provenance_coverage_pct",100,">=",100,"Released artifacts should be traceable to a controlled source revision and build process."}
 };
 vector<Control> controls={
{"static_application_security_testing_enabled",true,"Run and triage static application security testing in the pipeline."},
{"secret_scanning_enabled",true,"Detect credentials before they enter repository history or artifacts."},
{"software_bill_of_materials_generated",true,"Generate and retain an SBOM for each release artifact."},
{"release_artifacts_signed_and_verified",false,"Sign build outputs and verify signatures before deployment."},
{"branch_protection_and_required_reviews_enabled",true,"Require controlled review and status checks before protected branch changes."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Metrics and controls are required.");
 vector<string> findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric must be finite.");
 bool good=test(r.value,r.op,r.target);++total;if(good)++passed;
 ostringstream line;line<<r.name<<": "<<(good?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;
 findings.push_back(line.str());if(!good)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){++total;if(c.passed)++passed;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);
 if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"DevSecOps\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
