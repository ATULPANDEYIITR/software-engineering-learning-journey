// Container Image and Runtime Configuration Assessor | Containerization
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_containerization.cpp -o assessment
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
        {"critical_vulnerabilities",0,"==",0,"No unresolved critical image vulnerability should be accepted by the standard release gate."},
        {"high_vulnerabilities",2,"==",0,"High-severity findings need remediation or formally approved, time-bound exceptions."},
        {"image_age_days",12,"<=",30,"Images should be rebuilt regularly to incorporate base-image and package updates."},
        {"image_layers_mb",185,"<=",250,"A sensible image-size budget reduces transfer time and unnecessary software."}
    };
    const vector<Control> controls={
        {"base_image_pinned_by_digest",true,"Use an immutable image digest so builds do not silently change when a tag moves."},
        {"container_runs_as_non_root",true,"Avoid running application processes with root privileges."},
        {"read_only_root_filesystem_enabled",true,"Make the root filesystem read-only where the workload permits it."},
        {"health_check_defined",true,"Expose a meaningful health signal for runtime supervision."},
        {"secrets_excluded_from_image",false,"Inject secrets at runtime from an approved secret store and keep them out of layers and build arguments."}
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
    cout<<"Containerization\nSubject: Production platform review\nScore: "<<fixed<<setprecision(2)<<score
        <<"% ("<<passed<<"/"<<total<<")\nStatus: "<<status<<"\nFindings:\n";
    for(const auto& item:findings) cout<<" - "<<item<<"\n";
    cout<<"Recommended actions:\n"; for(const auto& item:actions) cout<<" - "<<item<<"\n";
    return status=="PASS"?0:2;
 } catch(const exception& e) { cerr<<"Assessment error: "<<e.what()<<'\n'; return 1; }
}
