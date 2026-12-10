#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <limits>
#include <map>
#include <numeric>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

enum class RequirementType {
    Functional,
    NonFunctional,
    Constraint
};

enum class Priority {
    Must,
    Should,
    Could
};

enum class Risk {
    Low,
    Medium,
    High
};

enum class Decision {
    Feasible,
    Infeasible
};

string toString(RequirementType type) {
    switch (type) {
        case RequirementType::Functional: return "Functional";
        case RequirementType::NonFunctional: return "Non-functional";
        case RequirementType::Constraint: return "Constraint";
    }
    throw logic_error("Unknown requirement type");
}

string toString(Priority priority) {
    switch (priority) {
        case Priority::Must: return "Must";
        case Priority::Should: return "Should";
        case Priority::Could: return "Could";
    }
    throw logic_error("Unknown priority");
}

struct Requirement {
    string id;
    string description;
    RequirementType type;
    Priority priority;
    string measurableTarget;
    string acceptanceCriteria;

    void validate() const {
        if (id.empty() || description.empty() ||
            measurableTarget.empty() || acceptanceCriteria.empty()) {
            throw invalid_argument("Incomplete requirement");
        }
    }
};

struct Constraint {
    string name;
    string description;
    bool mandatory;
    Risk risk;
};

struct Workload {
    uint64_t dailyUsers;
    uint64_t requestsPerUser;
    double peakMultiplier;
    uint64_t requestBytes;
    uint64_t responseBytes;
    uint64_t storageBytesPerUser;
    uint64_t replicationFactor;
    double annualGrowthRate;
    double availabilityTarget;

    void validate() const {
        if (dailyUsers == 0 || requestsPerUser == 0 ||
            requestBytes == 0 || responseBytes == 0 ||
            storageBytesPerUser == 0 || replicationFactor == 0) {
            throw invalid_argument("Workload integer values must be positive");
        }

        if (!isfinite(peakMultiplier) || peakMultiplier < 1.0) {
            throw invalid_argument("Peak multiplier must be >= 1");
        }

        if (!isfinite(annualGrowthRate) ||
            annualGrowthRate < 0 || annualGrowthRate > 5) {
            throw invalid_argument("Invalid growth rate");
        }

        if (!isfinite(availabilityTarget) ||
            availabilityTarget <= 0 || availabilityTarget >= 1) {
            throw invalid_argument("Invalid availability target");
        }

        if (dailyUsers >
            numeric_limits<uint64_t>::max() / requestsPerUser) {
            throw overflow_error("Daily request calculation overflow");
        }
    }
};

struct Capacity {
    uint64_t dailyRequests;
    double averageRps;
    double peakRps;
    double inboundBytesPerSecond;
    double outboundBytesPerSecond;
    long double annualStorageBytes;
    long double threeYearStorageBytes;
    long double replicatedStorageBytes;
    double monthlyDowntimeMinutes;
};

class RequirementRegistry {
private:
    map<string, Requirement> requirements;
    vector<Constraint> constraints;

public:
    void addRequirement(const Requirement& requirement) {
        requirement.validate();

        if (requirements.count(requirement.id)) {
            throw invalid_argument("Duplicate requirement: " + requirement.id);
        }

        requirements.emplace(requirement.id, requirement);
    }

    void addConstraint(const Constraint& constraint) {
        if (constraint.name.empty() || constraint.description.empty()) {
            throw invalid_argument("Invalid constraint");
        }

        auto duplicate = find_if(
            constraints.begin(),
            constraints.end(),
            [&](const Constraint& existing) {
                return existing.name == constraint.name;
            }
        );

        if (duplicate != constraints.end()) {
            throw invalid_argument("Duplicate constraint");
        }

        constraints.push_back(constraint);
    }

    void validateCoverage() const {
        set<RequirementType> categories;

        for (const auto& entry : requirements) {
            categories.insert(entry.second.type);
        }

        if (categories.size() != 3) {
            throw invalid_argument(
                "Functional, non-functional, and constraint "
                "requirements must all be represented"
            );
        }
    }

    map<string, size_t> coverage() const {
        map<string, size_t> result{
            {"Functional", 0},
            {"Non-functional", 0},
            {"Constraint", 0}
        };

        for (const auto& entry : requirements) {
            ++result[toString(entry.second.type)];
        }

        return result;
    }

    void print() const {
        for (const auto& entry : requirements) {
            const auto& requirement = entry.second;

            cout << requirement.id << " | "
                 << toString(requirement.type) << " | "
                 << toString(requirement.priority) << " | "
                 << requirement.description << " | Target: "
                 << requirement.measurableTarget << '\n';
        }
    }
};

Capacity estimateCapacity(const Workload& workload) {
    workload.validate();

    const uint64_t dailyRequests =
        workload.dailyUsers * workload.requestsPerUser;

    const double averageRps =
        static_cast<double>(dailyRequests) / 86400.0;

    const double peakRps =
        averageRps * workload.peakMultiplier;

    const long double annualStorage =
        static_cast<long double>(workload.dailyUsers) *
        workload.storageBytesPerUser * 365.0L;

    long double projectedStorage = 0;
    long double growthMultiplier = 1;

    for (int year = 0; year < 3; ++year) {
        projectedStorage += annualStorage * growthMultiplier;
        growthMultiplier *= (1 + workload.annualGrowthRate);
    }

    const long double replicatedStorage =
        projectedStorage * workload.replicationFactor;

    const double downtime =
        30.0 * 24.0 * 60.0 *
        (1.0 - workload.availabilityTarget);

    return {
        dailyRequests,
        averageRps,
        peakRps,
        peakRps * workload.requestBytes,
        peakRps * workload.responseBytes,
        annualStorage,
        projectedStorage,
        replicatedStorage,
        downtime
    };
}

struct CostModel {
    double computeHours;
    double computeHourlyRate;
    double storageGb;
    double storageRate;
    double networkGb;
    double networkRate;

    double monthlyCost() const {
        vector<double> values{
            computeHours,
            computeHourlyRate,
            storageGb,
            storageRate,
            networkGb,
            networkRate
        };

        for (double value : values) {
            if (!isfinite(value) || value < 0) {
                throw invalid_argument("Invalid cost input");
            }
        }

        return computeHours * computeHourlyRate +
               storageGb * storageRate +
               networkGb * networkRate;
    }
};

struct ProjectEstimate {
    map<string, double> taskHours;
    double contingencyRate;

    double baseHours() const {
        if (taskHours.empty()) {
            throw invalid_argument("No project tasks supplied");
        }

        double total = 0;

        for (const auto& task : taskHours) {
            if (task.first.empty() ||
                !isfinite(task.second) || task.second < 0) {
                throw invalid_argument("Invalid task estimate");
            }
            total += task.second;
        }

        return total;
    }

    double totalHours() const {
        if (!isfinite(contingencyRate) ||
            contingencyRate < 0 || contingencyRate > 1) {
            throw invalid_argument("Invalid contingency rate");
        }

        return baseHours() * (1 + contingencyRate);
    }
};

struct FeasibilityLimits {
    double maximumPeakRps;
    double maximumMonthlyCost;
    double maximumP95LatencyMs;
};

struct Measurements {
    double peakRps;
    double monthlyCost;
    double p95LatencyMs;
};

struct FeasibilityResult {
    Decision decision;
    vector<string> violations;
};

class FeasibilityEngine {
private:
    FeasibilityLimits limits;

public:
    explicit FeasibilityEngine(FeasibilityLimits limits)
        : limits(limits) {
        if (limits.maximumPeakRps <= 0 ||
            limits.maximumMonthlyCost <= 0 ||
            limits.maximumP95LatencyMs <= 0) {
            throw invalid_argument("Feasibility limits must be positive");
        }
    }

    FeasibilityResult evaluate(const Measurements& measurements) const {
        if (!isfinite(measurements.peakRps) ||
            !isfinite(measurements.monthlyCost) ||
            !isfinite(measurements.p95LatencyMs) ||
            measurements.peakRps < 0 ||
            measurements.monthlyCost < 0 ||
            measurements.p95LatencyMs < 0) {
            throw invalid_argument("Invalid system measurements");
        }

        vector<string> violations;

        if (measurements.peakRps > limits.maximumPeakRps) {
            violations.push_back("Peak traffic exceeds capacity");
        }

        if (measurements.monthlyCost > limits.maximumMonthlyCost) {
            violations.push_back("Monthly cost exceeds budget");
        }

        if (measurements.p95LatencyMs > limits.maximumP95LatencyMs) {
            violations.push_back("P95 latency exceeds target");
        }

        return {
            violations.empty() ? Decision::Feasible : Decision::Infeasible,
            violations
        };
    }
};

double nearestRankPercentile(
    vector<double> values,
    double percentage
) {
    if (values.empty()) {
        throw invalid_argument("Empty percentile input");
    }

    if (!isfinite(percentage) || percentage < 0 || percentage > 100) {
        throw invalid_argument("Invalid percentile");
    }

    for (double value : values) {
        if (!isfinite(value)) {
            throw invalid_argument("Non-finite measurement");
        }
    }

    sort(values.begin(), values.end());

    size_t index = static_cast<size_t>(
        ceil(percentage / 100.0 * values.size())
    );

    index = max<size_t>(1, index);
    return values[index - 1];
}

class ProjectDependencyGraph {
private:
    map<string, set<string>> dependencies;

    void visit(
        const string& task,
        set<string>& visiting,
        set<string>& visited,
        vector<string>& order
    ) const {
        if (visiting.count(task)) {
            throw invalid_argument("Project dependency cycle detected");
        }

        if (visited.count(task)) return;

        visiting.insert(task);

        for (const string& dependency : dependencies.at(task)) {
            if (!dependencies.count(dependency)) {
                throw invalid_argument(
                    "Unknown dependency: " + dependency
                );
            }

            visit(dependency, visiting, visited, order);
        }

        visiting.erase(task);
        visited.insert(task);
        order.push_back(task);
    }

public:
    void addTask(
        const string& task,
        const set<string>& prerequisites = {}
    ) {
        if (task.empty() || dependencies.count(task)) {
            throw invalid_argument("Invalid or duplicate project task");
        }

        dependencies.emplace(task, prerequisites);
    }

    vector<string> executionOrder() const {
        set<string> visiting;
        set<string> visited;
        vector<string> order;

        for (const auto& entry : dependencies) {
            visit(entry.first, visiting, visited, order);
        }

        return order;
    }
};

void runTests() {
    Workload workload{
        100000, 20, 4.0, 2000, 8000,
        50000, 3, 0.25, 0.9995
    };

    Capacity capacity = estimateCapacity(workload);

    if (capacity.dailyRequests != 2000000) {
        throw runtime_error("Daily request test failed");
    }

    if (capacity.peakRps <= capacity.averageRps) {
        throw runtime_error("Peak traffic test failed");
    }

    if (abs(nearestRankPercentile({10, 20, 30, 40}, 95) - 40) > 1e-9) {
        throw runtime_error("Percentile test failed");
    }

    ProjectEstimate estimate{
        {{"design", 100}},
        0.20
    };

    if (abs(estimate.totalHours() - 120) > 1e-9) {
        throw runtime_error("Effort estimate test failed");
    }

    FeasibilityEngine engine({2000, 1000, 200});
    auto result = engine.evaluate({1000, 500, 150});

    if (result.decision != Decision::Feasible) {
        throw runtime_error("Feasibility test failed");
    }

    ProjectDependencyGraph graph;
    graph.addTask("requirements");
    graph.addTask("architecture", {"requirements"});
    graph.addTask("implementation", {"architecture"});
    graph.addTask("testing", {"implementation"});

    auto order = graph.executionOrder();

    if (order.front() != "requirements") {
        throw runtime_error("Dependency order test failed");
    }

    cout << "All C++17 tests passed.\n";
}

int main() {
    try {
        runTests();

        RequirementRegistry registry;

        registry.addRequirement({
            "FR-001",
            "Submit customer orders",
            RequirementType::Functional,
            Priority::Must,
            "10,000 orders per day",
            "Every accepted order receives a unique identifier"
        });

        registry.addRequirement({
            "FR-002",
            "Retrieve order status",
            RequirementType::Functional,
            Priority::Must,
            "5,000 read requests per second",
            "Authorized customers can retrieve their orders"
        });

        registry.addRequirement({
            "NFR-001",
            "API response latency",
            RequirementType::NonFunctional,
            Priority::Must,
            "P95 <= 200 ms",
            "Measured P95 stays below 200 ms at peak load"
        });

        registry.addRequirement({
            "NFR-002",
            "Service availability",
            RequirementType::NonFunctional,
            Priority::Must,
            "99.95%",
            "Monthly availability meets the target"
        });

        registry.addRequirement({
            "CON-001",
            "Regional data residency",
            RequirementType::Constraint,
            Priority::Must,
            "Approved production regions",
            "Deployment satisfies regional policy"
        });

        registry.addRequirement({
            "CON-002",
            "Data protection",
            RequirementType::Constraint,
            Priority::Must,
            "Encryption at rest and in transit",
            "Security assessment confirms encryption"
        });

        registry.addConstraint({
            "CLOUD_REGION",
            "Production data remains in approved regions",
            true,
            Risk::High
        });

        registry.validateCoverage();

        cout << "\nREQUIREMENTS REGISTER\n";
        registry.print();

        Workload workload{
            100000,
            20,
            4.0,
            2000,
            8000,
            50000,
            3,
            0.25,
            0.9995
        };

        Capacity capacity = estimateCapacity(workload);

        CostModel cost{
            2000,
            0.12,
            2000,
            0.02,
            5000,
            0.05
        };

        ProjectEstimate project{
            {
                {"Requirements", 80},
                {"Architecture", 120},
                {"Implementation", 400},
                {"Testing", 140},
                {"Deployment", 60}
            },
            0.20
        };

        FeasibilityEngine feasibility({
            2000,
            1000,
            200
        });

        FeasibilityResult decision = feasibility.evaluate({
            capacity.peakRps,
            cost.monthlyCost(),
            180
        });

        ProjectDependencyGraph graph;
        graph.addTask("Requirements");
        graph.addTask("Architecture", {"Requirements"});
        graph.addTask("Implementation", {"Architecture"});
        graph.addTask("Testing", {"Implementation"});
        graph.addTask("Deployment", {"Testing"});

        cout << fixed << setprecision(2);

        cout << "\nCAPACITY ESTIMATION\n";
        cout << "Daily requests: "
             << capacity.dailyRequests << '\n';
        cout << "Average RPS: "
             << capacity.averageRps << '\n';
        cout << "Peak RPS: "
             << capacity.peakRps << '\n';
        cout << "Inbound MB/s: "
             << capacity.inboundBytesPerSecond / 1048576.0 << '\n';
        cout << "Outbound MB/s: "
             << capacity.outboundBytesPerSecond / 1048576.0 << '\n';
        cout << "Annual storage GB: "
             << static_cast<double>(
                 capacity.annualStorageBytes / 1e9L
             ) << '\n';
        cout << "Three-year replicated storage GB: "
             << static_cast<double>(
                 capacity.replicatedStorageBytes / 1e9L
             ) << '\n';
        cout << "Monthly downtime budget: "
             << capacity.monthlyDowntimeMinutes << " minutes\n";

        cout << "\nPROJECT ESTIMATION\n";
        cout << "Base hours: " << project.baseHours() << '\n';
        cout << "Total hours with contingency: "
             << project.totalHours() << '\n';

        cout << "\nCOST ESTIMATION\n";
        cout << "Monthly cost: $"
             << cost.monthlyCost() << '\n';

        cout << "\nFEASIBILITY\n";
        cout << (
            decision.decision == Decision::Feasible
                ? "FEASIBLE"
                : "INFEASIBLE"
        ) << '\n';

        for (const string& violation : decision.violations) {
            cout << "Violation: " << violation << '\n';
        }

        cout << "\nPROJECT EXECUTION ORDER\n";
        for (const string& task : graph.executionOrder()) {
            cout << task << '\n';
        }

        return 0;

    } catch (const exception& error) {
        cerr << "System design assessment failed: "
             << error.what() << '\n';
        return 1;
    }
}
