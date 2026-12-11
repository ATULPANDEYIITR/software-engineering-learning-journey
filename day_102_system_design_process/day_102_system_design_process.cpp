#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

/*
 * SYSTEM DESIGN PROCESS
 *
 * Repository-independent system requirements and governance engine.
 * Implements:
 * - Functional and non-functional requirement modeling
 * - Dependency graph validation
 * - MoSCoW prioritization
 * - Quality attribute evaluation
 * - Capacity planning using Little's Law
 * - Availability budgets
 * - Architecture decisions
 * - Risk assessment
 * - Design readiness and implementation gates
 *
 * Standard: C++17
 * Dependencies: Standard Library only
 */

// ============================================================
// ENUMERATIONS
// ============================================================

enum class RequirementType {
    Functional,
    NonFunctional
};

enum class Priority {
    Must,
    Should,
    Could,
    Wont
};

enum class Status {
    Proposed,
    Approved,
    Implemented,
    Verified,
    Rejected
};

enum class QualityAttribute {
    Performance,
    Availability,
    Security,
    Scalability,
    Reliability,
    Maintainability,
    Observability
};

enum class RiskLevel {
    Low,
    Medium,
    High,
    Critical
};

string toString(RequirementType value) {
    return value == RequirementType::Functional
        ? "Functional"
        : "Non-functional";
}

string toString(Priority value) {
    switch (value) {
        case Priority::Must: return "Must";
        case Priority::Should: return "Should";
        case Priority::Could: return "Could";
        case Priority::Wont: return "Won't";
    }

    throw logic_error("Unknown priority.");
}

string toString(Status value) {
    switch (value) {
        case Status::Proposed: return "Proposed";
        case Status::Approved: return "Approved";
        case Status::Implemented: return "Implemented";
        case Status::Verified: return "Verified";
        case Status::Rejected: return "Rejected";
    }

    throw logic_error("Unknown status.");
}

string toString(QualityAttribute value) {
    switch (value) {
        case QualityAttribute::Performance: return "Performance";
        case QualityAttribute::Availability: return "Availability";
        case QualityAttribute::Security: return "Security";
        case QualityAttribute::Scalability: return "Scalability";
        case QualityAttribute::Reliability: return "Reliability";
        case QualityAttribute::Maintainability: return "Maintainability";
        case QualityAttribute::Observability: return "Observability";
    }

    throw logic_error("Unknown quality attribute.");
}

// ============================================================
// DOMAIN EXCEPTIONS
// ============================================================

class DesignException : public runtime_error {
public:
    explicit DesignException(const string& message)
        : runtime_error(message) {}
};

class ValidationException : public DesignException {
public:
    explicit ValidationException(const string& message)
        : DesignException(message) {}
};

class ConflictException : public DesignException {
public:
    explicit ConflictException(const string& message)
        : DesignException(message) {}
};

// ============================================================
// VALIDATION
// ============================================================

void requireText(
    const string& value,
    const string& field,
    size_t minimumLength = 1
) {
    if (value.size() < minimumLength ||
        value.find_first_not_of(" \t\n\r") == string::npos) {
        throw ValidationException(field + " is invalid.");
    }
}

void requirePositive(double value, const string& field) {
    if (!isfinite(value) || value <= 0) {
        throw ValidationException(field + " must be positive.");
    }
}

// ============================================================
// REQUIREMENT DOMAIN MODEL
// ============================================================

struct Requirement {
    string id;
    string title;
    string description;

    RequirementType type;
    Priority priority;
    Status status = Status::Proposed;

    QualityAttribute qualityAttribute =
        QualityAttribute::Performance;

    bool hasQualityAttribute = false;

    string measurableTarget;
    vector<string> acceptanceCriteria;
    set<string> dependencies;

    double effort = 1.0;

    void validate() const {
        requireText(id, "Requirement ID");
        requireText(title, "Requirement title");
        requireText(description, "Description", 10);

        requirePositive(effort, "Estimated effort");

        if (acceptanceCriteria.empty()) {
            throw ValidationException(
                id + ": acceptance criteria are required."
            );
        }

        for (const auto& criterion : acceptanceCriteria) {
            requireText(criterion, "Acceptance criterion");
        }

        if (type == RequirementType::NonFunctional) {
            if (!hasQualityAttribute) {
                throw ValidationException(
                    id + ": non-functional requirement needs a quality attribute."
                );
            }

            requireText(measurableTarget, "Measurable target");
        }

        if (type == RequirementType::Functional && hasQualityAttribute) {
            throw ValidationException(
                id + ": functional requirement cannot use an NFR attribute."
            );
        }
    }

    void transition(Status next) {
        bool allowed = false;

        switch (status) {
            case Status::Proposed:
                allowed = next == Status::Approved ||
                          next == Status::Rejected;
                break;

            case Status::Approved:
                allowed = next == Status::Implemented ||
                          next == Status::Rejected;
                break;

            case Status::Implemented:
                allowed = next == Status::Verified ||
                          next == Status::Approved;
                break;

            case Status::Verified:
                allowed = false;
                break;

            case Status::Rejected:
                allowed = next == Status::Proposed;
                break;
        }

        if (!allowed) {
            throw ConflictException(
                "Invalid requirement state transition: " +
                toString(status) + " -> " + toString(next)
            );
        }

        status = next;
    }
};

// ============================================================
// REQUIREMENT REGISTRY
// ============================================================

class RequirementRegistry {
private:
    map<string, Requirement> requirements;

public:
    void add(const Requirement& requirement) {
        requirement.validate();

        if (requirements.count(requirement.id)) {
            throw ConflictException(
                "Duplicate requirement: " + requirement.id
            );
        }

        requirements.emplace(requirement.id, requirement);
    }

    Requirement& get(const string& id) {
        auto it = requirements.find(id);

        if (it == requirements.end()) {
            throw ValidationException("Unknown requirement: " + id);
        }

        return it->second;
    }

    const map<string, Requirement>& all() const {
        return requirements;
    }

    vector<Requirement> filter(
        RequirementType type,
        Priority priority
    ) const {
        vector<Requirement> result;

        for (const auto& [id, requirement] : requirements) {
            if (requirement.type == type &&
                requirement.priority == priority) {
                result.push_back(requirement);
            }
        }

        return result;
    }

    // DFS uses three states to identify missing dependencies and cycles.
    void validateDependencies() const {
        enum class VisitState {
            Unvisited,
            Visiting,
            Visited
        };

        map<string, VisitState> state;

        for (const auto& [id, requirement] : requirements) {
            state[id] = VisitState::Unvisited;
        }

        function<void(const string&)> visit =
            [&](const string& id) {
                if (state[id] == VisitState::Visiting) {
                    throw ConflictException(
                        "Circular dependency at " + id
                    );
                }

                if (state[id] == VisitState::Visited) {
                    return;
                }

                state[id] = VisitState::Visiting;

                const auto& requirement = requirements.at(id);

                for (const auto& dependency : requirement.dependencies) {
                    if (!requirements.count(dependency)) {
                        throw ValidationException(
                            id + " depends on missing requirement " + dependency
                        );
                    }

                    visit(dependency);
                }

                state[id] = VisitState::Visited;
            };

        for (const auto& [id, requirement] : requirements) {
            visit(id);
        }
    }

    void approveAll() {
        for (auto& [id, requirement] : requirements) {
            requirement.transition(Status::Approved);
        }
    }
};

// ============================================================
// QUALITY EVALUATION
// ============================================================

struct QualityMeasurement {
    QualityAttribute attribute;
    double target;
    double actual;
    string unit;
    bool higherIsBetter;

    bool evaluate() const {
        if (!isfinite(target) || !isfinite(actual) ||
            target < 0 || actual < 0) {
            throw ValidationException("Invalid quality measurement.");
        }

        return higherIsBetter
            ? actual >= target
            : actual <= target;
    }
};

struct QualityReport {
    vector<QualityMeasurement> measurements;
    size_t passed = 0;
    size_t failed = 0;

    bool isSuccessful() const {
        return failed == 0 && !measurements.empty();
    }
};

QualityReport evaluateQuality(
    const vector<QualityMeasurement>& measurements
) {
    QualityReport report;
    report.measurements = measurements;

    for (const auto& measurement : measurements) {
        if (measurement.evaluate()) {
            report.passed++;
        } else {
            report.failed++;
        }
    }

    return report;
}

// ============================================================
// CAPACITY PLANNING
// ============================================================

struct CapacityInput {
    long long dailyUsers;
    long long requestsPerUser;
    double peakMultiplier;
    double averageLatencyMs;
    double targetUtilization;
};

struct CapacityResult {
    long long dailyRequests;
    double averageRps;
    double peakRps;
    long long estimatedConcurrency;
    long long recommendedConcurrency;
};

CapacityResult calculateCapacity(const CapacityInput& input) {
    if (input.dailyUsers <= 0 || input.requestsPerUser <= 0) {
        throw ValidationException("User and request counts must be positive.");
    }

    requirePositive(input.peakMultiplier, "Peak multiplier");
    requirePositive(input.averageLatencyMs, "Average latency");

    if (input.peakMultiplier < 1 ||
        input.targetUtilization <= 0 ||
        input.targetUtilization > 1) {
        throw ValidationException("Invalid capacity planning parameters.");
    }

    const long long dailyRequests =
        input.dailyUsers * input.requestsPerUser;

    const double averageRps =
        static_cast<double>(dailyRequests) / 86400.0;

    const double peakRps =
        averageRps * input.peakMultiplier;

    // Little's Law estimates concurrent requests at the peak arrival rate.
    const double concurrency =
        peakRps * input.averageLatencyMs / 1000.0;

    return {
        dailyRequests,
        averageRps,
        peakRps,
        static_cast<long long>(ceil(concurrency)),
        static_cast<long long>(
            ceil(concurrency / input.targetUtilization)
        )
    };
}

// ============================================================
// AVAILABILITY
// ============================================================

double downtimeBudget(double availability, int days) {
    if (!isfinite(availability) ||
        availability < 0 ||
        availability > 100 ||
        days <= 0) {
        throw ValidationException("Invalid availability parameters.");
    }

    return days * 24.0 * 60.0 * (1 - availability / 100.0);
}

double calculateAvailability(
    double totalMinutes,
    double downtimeMinutes
) {
    requirePositive(totalMinutes, "Total minutes");

    if (!isfinite(downtimeMinutes) ||
        downtimeMinutes < 0 ||
        downtimeMinutes > totalMinutes) {
        throw ValidationException("Invalid downtime.");
    }

    return 100.0 * (1.0 - downtimeMinutes / totalMinutes);
}

// ============================================================
// ARCHITECTURE DECISION RECORD
// ============================================================

struct ArchitectureDecision {
    string id;
    string title;
    string context;
    string decision;
    vector<string> consequences;
    vector<string> alternatives;
    set<string> relatedRequirements;

    void validate() const {
        requireText(id, "Decision ID");
        requireText(title, "Decision title");
        requireText(context, "Decision context", 10);
        requireText(decision, "Decision");

        if (consequences.empty()) {
            throw ValidationException(
                "Architecture decision needs documented consequences."
            );
        }
    }
};

// ============================================================
// RISK MODEL
// ============================================================

struct Risk {
    string id;
    string description;
    int probability;
    int impact;
    string mitigation;

    int score() const {
        if (probability < 1 || probability > 5 ||
            impact < 1 || impact > 5) {
            throw ValidationException("Risk scores must be between 1 and 5.");
        }

        return probability * impact;
    }

    RiskLevel level() const {
        int value = score();

        if (value >= 20) return RiskLevel::Critical;
        if (value >= 15) return RiskLevel::High;
        if (value >= 8) return RiskLevel::Medium;

        return RiskLevel::Low;
    }
};

// ============================================================
// DESIGN GOVERNANCE ENGINE
// ============================================================

struct DesignReport {
    size_t totalRequirements;
    size_t functionalRequirements;
    size_t nonFunctionalRequirements;
    size_t approvedRequirements;
    bool qualityPassed;
    bool decisionsValid;
    bool ready;
};

class DesignGovernanceEngine {
public:
    DesignReport evaluate(
        const RequirementRegistry& registry,
        const QualityReport& quality,
        const vector<ArchitectureDecision>& decisions
    ) const {
        registry.validateDependencies();

        if (registry.all().empty()) {
            throw ValidationException(
                "Cannot assess an empty requirement register."
            );
        }

        size_t functional = 0;
        size_t nonFunctional = 0;
        size_t approved = 0;

        for (const auto& [id, requirement] : registry.all()) {
            if (requirement.type == RequirementType::Functional) {
                functional++;
            } else {
                nonFunctional++;
            }

            if (requirement.status == Status::Approved ||
                requirement.status == Status::Implemented ||
                requirement.status == Status::Verified) {
                approved++;
            }
        }

        bool decisionsValid = !decisions.empty();

        for (const auto& decision : decisions) {
            decision.validate();

            for (const auto& requirement : decision.relatedRequirements) {
                if (!registry.all().count(requirement)) {
                    throw ValidationException(
                        "Architecture decision references unknown requirement."
                    );
                }
            }
        }

        bool qualityPassed = quality.isSuccessful();

        return {
            registry.all().size(),
            functional,
            nonFunctional,
            approved,
            qualityPassed,
            decisionsValid,
            approved == registry.all().size() &&
                qualityPassed &&
                decisionsValid
        };
    }
};

// ============================================================
// DEMONSTRATION
// ============================================================

Requirement makeFunctional(
    string id,
    string title,
    string description,
    Priority priority,
    vector<string> criteria,
    set<string> dependencies = {}
) {
    Requirement requirement;

    requirement.id = move(id);
    requirement.title = move(title);
    requirement.description = move(description);
    requirement.type = RequirementType::Functional;
    requirement.priority = priority;
    requirement.acceptanceCriteria = move(criteria);
    requirement.dependencies = move(dependencies);

    return requirement;
}

Requirement makeNonFunctional(
    string id,
    string title,
    string description,
    Priority priority,
    QualityAttribute attribute,
    string target,
    vector<string> criteria
) {
    Requirement requirement;

    requirement.id = move(id);
    requirement.title = move(title);
    requirement.description = move(description);
    requirement.type = RequirementType::NonFunctional;
    requirement.priority = priority;
    requirement.hasQualityAttribute = true;
    requirement.qualityAttribute = attribute;
    requirement.measurableTarget = move(target);
    requirement.acceptanceCriteria = move(criteria);

    return requirement;
}

void runTests() {
    if (abs(downtimeBudget(99.9, 30) - 43.2) > 0.001) {
        throw DesignException("Downtime calculation test failed.");
    }

    if (abs(calculateAvailability(100, 1) - 99.0) > 0.001) {
        throw DesignException("Availability calculation test failed.");
    }

    CapacityResult capacity = calculateCapacity({
        100000, 20, 5, 200, 0.70
    });

    if (capacity.dailyRequests != 2000000 ||
        capacity.recommendedConcurrency <= 0) {
        throw DesignException("Capacity calculation test failed.");
    }

    cout << "All C++17 validation tests passed.\n";
}

int main() {
    try {
        cout << fixed << setprecision(2);

        cout << "SYSTEM DESIGN PROCESS\n";
        cout << "Functional and Non-Functional Requirements\n\n";

        runTests();

        RequirementRegistry registry;

        registry.add(makeFunctional(
            "FR-001",
            "User authentication",
            "Users must authenticate before accessing protected resources.",
            Priority::Must,
            {
                "Valid credentials create a session.",
                "Invalid credentials are rejected."
            }
        ));

        registry.add(makeFunctional(
            "FR-002",
            "Order processing",
            "Authenticated customers can submit and process orders.",
            Priority::Must,
            {
                "Valid orders are persisted.",
                "Duplicate requests do not create duplicate orders."
            },
            {"FR-001"}
        ));

        registry.add(makeFunctional(
            "FR-003",
            "Order tracking",
            "Customers can retrieve their own order status.",
            Priority::Should,
            {
                "Results are paginated.",
                "Unauthorized records are inaccessible."
            },
            {"FR-001", "FR-002"}
        ));

        registry.add(makeNonFunctional(
            "NFR-001",
            "API latency",
            "The order API must provide predictable response times.",
            Priority::Must,
            QualityAttribute::Performance,
            "p95 <= 200 ms at 1000 RPS",
            {
                "p95 latency remains within 200 ms.",
                "Peak traffic is included in load testing."
            }
        ));

        registry.add(makeNonFunctional(
            "NFR-002",
            "Availability",
            "The production service must meet its availability target.",
            Priority::Must,
            QualityAttribute::Availability,
            "Monthly availability >= 99.95%",
            {
                "Availability is measured monthly.",
                "Recovery procedures are tested."
            }
        ));

        registry.add(makeNonFunctional(
            "NFR-003",
            "Transport security",
            "External service communication must be encrypted.",
            Priority::Must,
            QualityAttribute::Security,
            "TLS 1.2 or higher",
            {
                "Unencrypted external communication is rejected.",
                "Certificate validation is enabled."
            }
        ));

        registry.add(makeNonFunctional(
            "NFR-004",
            "Horizontal scalability",
            "The service must support increasing order traffic.",
            Priority::Should,
            QualityAttribute::Scalability,
            "3x baseline workload",
            {
                "Application instances can scale horizontally.",
                "Shared state does not prevent scaling."
            }
        ));

        registry.validateDependencies();
        registry.approveAll();

        cout << "\nREQUIREMENT REGISTER\n";

        for (const auto& [id, requirement] : registry.all()) {
            cout << id << " | "
                 << toString(requirement.type) << " | "
                 << toString(requirement.priority) << " | "
                 << toString(requirement.status) << '\n';
        }

        QualityReport quality = evaluateQuality({
            {
                QualityAttribute::Performance,
                200, 185, "ms", false
            },
            {
                QualityAttribute::Availability,
                99.95, 99.97, "%", true
            },
            {
                QualityAttribute::Scalability,
                3, 3.5, "x", true
            }
        });

        cout << "\nQUALITY GATES\n";

        for (const auto& measurement : quality.measurements) {
            cout << toString(measurement.attribute)
                 << ": target=" << measurement.target
                 << measurement.unit
                 << ", actual=" << measurement.actual
                 << measurement.unit
                 << ", result="
                 << (measurement.evaluate() ? "PASS" : "FAIL")
                 << '\n';
        }

        CapacityResult capacity = calculateCapacity({
            100000, 20, 5, 200, 0.70
        });

        cout << "\nCAPACITY PLANNING\n";
        cout << "Daily requests: " << capacity.dailyRequests << '\n';
        cout << "Average RPS: " << capacity.averageRps << '\n';
        cout << "Peak RPS: " << capacity.peakRps << '\n';
        cout << "Estimated concurrency: "
             << capacity.estimatedConcurrency << '\n';
        cout << "Recommended concurrency: "
             << capacity.recommendedConcurrency << '\n';

        cout << "\nAVAILABILITY\n";
        cout << "99.95% monthly downtime budget: "
             << downtimeBudget(99.95, 30)
             << " minutes\n";

        vector<ArchitectureDecision> decisions = {
            {
                "ADR-001",
                "Stateless application services",
                "Application instances must scale independently.",
                "Use stateless application instances and centralized sessions.",
                {
                    "Independent horizontal scaling.",
                    "Centralized session infrastructure requires monitoring."
                },
                {"Local in-memory sessions"},
                {"FR-001", "NFR-004"}
            },
            {
                "ADR-002",
                "Transactional database",
                "Order processing requires durable consistent writes.",
                "Use PostgreSQL transactions and unique idempotency keys.",
                {
                    "Transactional integrity.",
                    "Database capacity monitoring is required."
                },
                {"Non-transactional persistence"},
                {"FR-002", "NFR-002"}
            }
        };

        DesignReport report = DesignGovernanceEngine().evaluate(
            registry,
            quality,
            decisions
        );

        cout << "\nDESIGN READINESS\n";
        cout << "Total requirements: " << report.totalRequirements << '\n';
        cout << "Functional: " << report.functionalRequirements << '\n';
        cout << "Non-functional: " << report.nonFunctionalRequirements << '\n';
        cout << "Approved: " << report.approvedRequirements << '\n';
        cout << "Quality passed: "
             << (report.qualityPassed ? "YES" : "NO") << '\n';
        cout << "Architecture decisions valid: "
             << (report.decisionsValid ? "YES" : "NO") << '\n';
        cout << "Design ready: "
             << (report.ready ? "YES" : "NO") << '\n';

        vector<Risk> risks = {
            {
                "R-001",
                "Database saturation under peak traffic",
                4, 5,
                "Connection pooling, load testing and capacity monitoring."
            },
            {
                "R-002",
                "Unauthorized data access",
                3, 5,
                "Authorization checks, encryption and audit logging."
            }
        };

        sort(
            risks.begin(),
            risks.end(),
            [](const Risk& a, const Risk& b) {
                return a.score() > b.score();
            }
        );

        cout << "\nRISK REGISTER\n";

        for (const auto& risk : risks) {
            cout << risk.id
                 << " | score=" << risk.score()
                 << " | " << risk.description << '\n';
        }

        // Explicitly verify a failed performance quality gate.
        QualityMeasurement failedPerformance{
            QualityAttribute::Performance,
            200, 350, "ms", false
        };

        if (failedPerformance.evaluate()) {
            throw DesignException("Performance failure test was not detected.");
        }

        cout << "\nFailure-condition test passed.\n";
        cout << "System design assessment completed.\n";

        return 0;

    } catch (const exception& error) {
        cerr << "ERROR: " << error.what() << '\n';
        return 1;
    }
}
