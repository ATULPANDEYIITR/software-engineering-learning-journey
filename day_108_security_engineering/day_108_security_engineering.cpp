// Threat Model and Secure Design Risk Evaluator
// Topic: Security Engineering
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_security_engineering.cpp -o assessment
// Run: ./assessment
//
// This is an evidence-based learning exercise. A passing score is not a
// guarantee that a real system is secure or production-ready.

#include <cmath>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

struct Rule {
    string name;
    double observed;
    string operation;
    double target;
    string rationale;
};

struct Control {
    string name;
    bool passed;
    string rationale;
};

string jsonEscape(const string& value) {
    string output;
    for (char ch : value) {
        switch (ch) {
            case '\\': output += "\\\\"; break;
            case '"': output += "\\\""; break;
            case '\n': output += "\\n"; break;
            case '\r': output += "\\r"; break;
            case '\t': output += "\\t"; break;
            default:
                if (static_cast<unsigned char>(ch) >= 32) output += ch;
        }
    }
    return output;
}

bool compareValue(double observed, const string& operation, double target) {
    if (operation == "<") return observed < target;
    if (operation == "<=") return observed <= target;
    if (operation == "==") return observed == target;
    if (operation == ">=") return observed >= target;
    if (operation == ">") return observed > target;
    throw invalid_argument("Unsupported comparison operator: " + operation);
}

void printStringArray(const vector<string>& values) {
    cout << "[";
    for (size_t index = 0; index < values.size(); ++index) {
        if (index != 0) cout << ", ";
        cout << "\"" << jsonEscape(values[index]) << "\"";
    }
    cout << "]";
}

int main() {
    try {
        const string topic = "Security Engineering";
        const string subject = "Production platform review";

        const vector<Rule> rules = {
        {"highest_residual_risk_score", 12, "<=", 9, "Likelihood multiplied by impact must remain within the agreed risk appetite after mitigations."},
        {"threat_model_scope_coverage_pct", 96, ">=", 90, "Critical assets, entry points, data flows, and trust boundaries should be represented in the model."},
        {"days_since_threat_model_review", 45, "<=", 30, "A material architecture or threat change should trigger a timely model review."}
        };
        const vector<Control> controls = {
        {"critical_assets_classified", true, "Identify sensitive data, privileged actions, and business-critical services."},
        {"trust_boundaries_documented", true, "Document where identity, privilege, network, or data ownership changes."},
        {"mitigation_owner_assigned", false, "Every high-risk threat needs an accountable owner, due date, and verification evidence."},
        {"abuse_cases_tested", true, "Test misuse and attacker-oriented scenarios, not only normal user journeys."}
        };

        if (rules.empty() || controls.empty()) {
            throw invalid_argument("Rules and controls must not be empty.");
        }

        vector<string> findings;
        vector<string> recommendations;
        int passedCount = 0;
        int totalCount = 0;

        for (const Rule& rule : rules) {
            if (!isfinite(rule.observed) || !isfinite(rule.target)) {
                throw invalid_argument("Rule values must be finite numbers.");
            }
            bool passed = compareValue(rule.observed, rule.operation, rule.target);
            ++totalCount;
            if (passed) ++passedCount;

            ostringstream message;
            message << rule.name << ": " << (passed ? "PASS" : "FAIL")
                    << " | observed " << rule.observed << " " << rule.operation
                    << " target " << rule.target << " | " << rule.rationale;
            findings.push_back(message.str());

            if (!passed) {
                recommendations.push_back("Remediate " + rule.name + ": " + rule.rationale);
            }
        }

        for (const Control& control : controls) {
            ++totalCount;
            if (control.passed) ++passedCount;

            findings.push_back(control.name + ": " +
                (control.passed ? "PASS" : "FAIL") + " | " + control.rationale);

            if (!control.passed) {
                recommendations.push_back("Implement or verify " +
                    control.name + ": " + control.rationale);
            }
        }

        const double score = totalCount == 0
            ? 0.0
            : (static_cast<double>(passedCount) / totalCount) * 100.0;
        const string status = passedCount == totalCount ? "PASS" : "ACTION_REQUIRED";
        const string maturity = score >= 90.0 ? "STRONG"
            : score >= 75.0 ? "DEVELOPING" : "AT_RISK";

        cout << "{\n"
             << "  \"topic\": \"" << jsonEscape(topic) << "\",\n"
             << "  \"subject\": \"" << jsonEscape(subject) << "\",\n"
             << "  \"score_percent\": " << fixed << setprecision(2) << score << ",\n"
             << "  \"passed_checks\": " << passedCount << ",\n"
             << "  \"total_checks\": " << totalCount << ",\n"
             << "  \"status\": \"" << status << "\",\n"
             << "  \"maturity\": \"" << maturity << "\",\n"
             << "  \"findings\": ";
        printStringArray(findings);
        cout << ",\n  \"recommended_actions\": ";
        printStringArray(recommendations);
        cout << "\n}\n";

        return status == "PASS" ? 0 : 2;
    } catch (const exception& error) {
        cerr << "Assessment error: " << error.what() << '\n';
        return 1;
    }
}
