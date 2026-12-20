// Cloud-Native Service Readiness and Resilience Evaluator | Cloud-Native Engineering
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_cloud_native_engineering.cpp -o assessment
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
        {"maximum_autoscaling_instances",8,">=",5,"The configured scale range should support forecast peak demand with headroom."},
        {"dependency_recovery_seconds",42,"<=",60,"The service should recover from a transient dependency failure within the agreed budget."},
        {"monthly_cost_estimate",12800,"<=",15000,"The design should remain within the approved cost envelope under the stated workload."},
        {"availability_zones_used",2,">=",2,"Critical components should span independent failure zones where supported."}
    };
    const vector<Control> controls={
        {"managed_database_backup_and_restore_verified",true,"Confirm managed backup retention and perform restoration exercises."},
        {"autoscaling_signal_is_meaningful",true,"Scale on suitable workload signals rather than CPU alone when CPU is not the limiting resource."},
        {"timeouts_retries_and_backoff_configured",true,"Use bounded timeouts, capped retries, and backoff to avoid retry storms."},
        {"logs_metrics_and_traces_correlated",true,"Use consistent service identity and trace context across dependencies."},
        {"data_residency_and_region_constraints_reviewed",false,"Validate data location, cross-region transfer, and service availability obligations."}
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
    cout<<"Cloud-Native Engineering\nSubject: Production platform review\nScore: "<<fixed<<setprecision(2)<<score
        <<"% ("<<passed<<"/"<<total<<")\nStatus: "<<status<<"\nFindings:\n";
    for(const auto& item:findings) cout<<" - "<<item<<"\n";
    cout<<"Recommended actions:\n"; for(const auto& item:actions) cout<<" - "<<item<<"\n";
    return status=="PASS"?0:2;
 } catch(const exception& e) { cerr<<"Assessment error: "<<e.what()<<'\n'; return 1; }
}
