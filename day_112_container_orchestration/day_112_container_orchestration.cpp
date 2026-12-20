// Kubernetes Workload Deployment Readiness Evaluator | Container Orchestration
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_container_orchestration.cpp -o assessment
// Run: ./assessment
#include <cmath>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Rule { string name; double observed; string op; double target; string rationale; };
struct Control { string name; bool passed; string rationale; };
bool compareValue(double a,const string& op,double b) {
    if(op=="<") return a<b;
    if(op=="<=") return a<=b;
    if(op=="==") return a==b;
    if(op==">=") return a>=b;
    if(op==">") return a>b;
    throw invalid_argument("Unsupported comparison operator.");
}
int main() {
 try {
    const vector<Rule> rules={
        {"desired_replicas",3,">=",3,"The workload should have the minimum number of replicas required by its availability design."},
        {"unavailable_replicas",0,"==",0,"The rollout should not leave replicas unavailable at the assessment point."},
        {"containers_with_resource_limits_pct",92,">=",100,"All production containers should have resource limits to constrain noisy-neighbour effects."},
        {"readiness_probe_coverage_pct",100,">=",100,"Traffic should be sent only to pods that have passed readiness checks."}
    };
    const vector<Control> controls={
        {"service_accounts_use_least_privilege",true,"Avoid default or broadly privileged service accounts."},
        {"network_policies_restrict_traffic",false,"Define allowed ingress and egress paths between namespaces and workloads."},
        {"pod_security_context_configured",true,"Set non-root execution and drop unnecessary Linux capabilities."},
        {"pod_disruption_budget_defined",true,"Protect minimum service capacity during voluntary disruptions."},
        {"rolling_update_and_rollback_tested",true,"Verify rollout health checks and a tested rollback path."}
    };
    if(rules.empty()||controls.empty()) throw invalid_argument("Rules and controls are required.");
    vector<string> findings, actions; int passed=0,total=0;
    for(const auto& r:rules) {
        if(!isfinite(r.observed)||!isfinite(r.target)) throw invalid_argument("Metric values must be finite.");
        bool ok=compareValue(r.observed,r.op,r.target); ++total; if(ok) ++passed;
        ostringstream line; line<<r.name<<": "<<(ok?"PASS":"FAIL")<<" | "<<r.observed<<" "<<r.op<<" "<<r.target<<" | "<<r.rationale;
        findings.push_back(line.str()); if(!ok) actions.push_back("Remediate "+r.name+": "+r.rationale);
    }
    for(const auto& c:controls) { ++total; if(c.passed) ++passed;
        findings.push_back(c.name+": "+(c.passed?"PASS":"FAIL")+" | "+c.rationale);
        if(!c.passed) actions.push_back("Implement or verify "+c.name+": "+c.rationale);
    }
    double score=100.0*passed/total; string status=passed==total?"PASS":"ACTION_REQUIRED";
    cout<<"Container Orchestration\nSubject: Production platform review\nScore: "<<fixed<<setprecision(2)<<score
        <<"% ("<<passed<<"/"<<total<<")\nStatus: "<<status<<"\nFindings:\n";
    for(const auto& item:findings) cout<<" - "<<item<<"\n";
    cout<<"Recommended actions:\n"; for(const auto& item:actions) cout<<" - "<<item<<"\n";
    return status=="PASS"?0:2;
 } catch(const exception& e) { cerr<<"Assessment error: "<<e.what()<<'\n'; return 1; }
}
