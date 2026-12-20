// 120-Day Software Engineering Portfolio and Mastery Evaluator | Software Engineering Mastery
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_software_engineering_mastery.cpp -o assessment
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
{"portfolio_engineering_artifacts",12,">=",10,"The portfolio should contain several complete, documented examples rather than only isolated notes."},
{"independent_language_implementations",5,">=",5,"Demonstrate that core ideas can be expressed in multiple programming and data technologies."},
{"documented_architecture_decisions",5,">=",4,"Show decision context, considered alternatives, trade-offs, and consequences."},
{"validated_failure_and_edge_cases",10,">=",8,"Demonstrate input validation, error handling, boundary tests, and failure-path reasoning."},
{"technical_presentation_minutes",12,">=",10,"Explain one complete system clearly within a realistic technical presentation window."}
 };
 vector<Control>controls={
{"requirements_to_tests_traceability_demonstrated",true,"Show how requirements connect to design, implementation, and verification."},
{"code_quality_and_review_evidence_available",true,"Provide readable code, focused changes, review notes, and refactoring examples."},
{"security_and_privacy_boundaries_explained",true,"Explain identity, authorization, secrets, input trust, and data protection decisions."},
{"deployment_monitoring_and_recovery_explained",true,"Explain how the system is deployed, observed, restored, and improved."},
{"trade_offs_and_failure_modes_communicated",true,"Discuss alternatives, constraints, operational failure modes, and residual risk."},
{"personal_learning_gaps_and_next_steps_documented",false,"Record evidence-backed gaps and a prioritized plan for continued practice."}
 };
 if(rules.empty()||controls.empty())throw invalid_argument("Rules and controls are required.");
 vector<string>findings,actions;int passed=0,total=0;
 for(const auto&r:rules){if(!isfinite(r.value)||!isfinite(r.target))throw invalid_argument("Metric values must be finite.");bool ok=test(r.value,r.op,r.target);total++;if(ok)passed++;ostringstream s;s<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.value<<" "<<r.op<<" "<<r.target<<" | "<<r.reason;findings.push_back(s.str());if(!ok)actions.push_back("Remediate "+r.name+": "+r.reason);}
 for(const auto&c:controls){total++;if(c.passed)passed++;findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.reason);if(!c.passed)actions.push_back("Implement or verify "+c.name+": "+c.reason);}
 double score=100.0*passed/total;cout<<"Software Engineering Mastery\nScore: "<<fixed<<setprecision(2)<<score<<"% ("<<passed<<"/"<<total<<")\nStatus: "<<(passed==total?"PASS":"ACTION_REQUIRED")<<"\nFindings:\n";
 for(const auto&s:findings)cout<<" - "<<s<<"\n";cout<<"Actions:\n";for(const auto&s:actions)cout<<" - "<<s<<"\n";
 return passed==total?0:2;
 }catch(const exception&e){cerr<<"Assessment error: "<<e.what()<<'\n';return 1;}}
