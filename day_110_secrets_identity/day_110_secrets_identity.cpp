// Identity Access and Secret Lifecycle Auditor
// Topic: Secrets and Identity
// Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_secrets_identity.cpp -o assessment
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
        const string topic = "Secrets and Identity";
        const string subject = "Production platform review";

        const vector<Rule> rules = {
        {"oldest_active_secret_age_days", 74, "<=", 60, "Production secrets should be rotated within the approved maximum age for their risk class."},
        {"secret_rotation_sla_days", 30, "<=", 30, "The configured rotation interval must not exceed the approved rotation service level."},
        {"stale_privileged_identities", 2, "==", 0, "Unused privileged identities must be disabled or removed after ownership verification."}
        };
        const vector<Control> controls = {
        {"multifactor_authentication_enabled", true, "Require strong multifactor authentication for human privileged access."},
        {"least_privilege_roles_reviewed", false, "Remove broad roles and grant only the permissions needed for a defined task."},
        {"secret_store_used", true, "Keep credentials in a managed secret store rather than source code or plain configuration."},
        {"identity_activity_audited", true, "Record access, role changes, secret retrieval, and administrative actions."},
        {"revocation_and_rotation_tested", true, "Demonstrate that compromised credentials can be rotated and revoked without unsafe downtime."}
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
