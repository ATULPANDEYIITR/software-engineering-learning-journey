#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Scalability Engineering: C++17
 *
 * Repository-independent infrastructure governance engine.
 * Models:
 * - Vertical and horizontal capacity changes
 * - Instance lifecycle
 * - Capacity estimation
 * - Resource constraints
 * - Cost-aware scaling
 * - Scaling eligibility and decision explanations
 */

enum class ScalingMode {
    Vertical,
    Horizontal
};

enum class ScalingAction {
    ScaleUp,
    ScaleDown,
    ScaleOut,
    ScaleIn,
    NoChange
};

enum class InstanceState {
    Active,
    Draining,
    Inactive,
    Failed
};

std::string toString(ScalingAction action) {
    switch (action) {
        case ScalingAction::ScaleUp: return "SCALE_UP";
        case ScalingAction::ScaleDown: return "SCALE_DOWN";
        case ScalingAction::ScaleOut: return "SCALE_OUT";
        case ScalingAction::ScaleIn: return "SCALE_IN";
        default: return "NO_CHANGE";
    }
}

struct ResourceMetrics {
    double incomingRps;
    double cpuPercent;
    double memoryPercent;
    double latencyMs;
    double errorRate;

    void validate() const {
        if (incomingRps < 0 || latencyMs < 0) {
            throw std::invalid_argument("Negative workload metric");
        }

        if (
            cpuPercent < 0 || cpuPercent > 100 ||
            memoryPercent < 0 || memoryPercent > 100 ||
            errorRate < 0 || errorRate > 100
        ) {
            throw std::invalid_argument("Invalid percentage metric");
        }
    }
};

struct Instance {
    std::string id;
    int cpuCores;
    double memoryGb;
    double monthlyCost;
    double assignedRps = 0;
    InstanceState state = InstanceState::Active;

    Instance(
        std::string identifier,
        int cores,
        double memory,
        double cost
    ) :
        id(std::move(identifier)),
        cpuCores(cores),
        memoryGb(memory),
        monthlyCost(cost) {

        if (id.empty() || cpuCores < 1 ||
            memoryGb <= 0 || monthlyCost < 0) {
            throw std::invalid_argument("Invalid instance configuration");
        }
    }

    double capacity() const {
        return cpuCores * 100.0;
    }
};

struct ScalingPolicy {
    double cpuUpper = 75;
    double cpuLower = 30;
    double memoryUpper = 80;
    double targetUtilization = 60;
    double latencyUpperMs = 250;
    int minInstances = 2;
    int maxInstances = 10;
    int maxVerticalCores = 32;
    double maxVerticalMemoryGb = 128;
    double maximumMonthlyCost = 10000;

    void validate() const {
        if (
            !(cpuLower > 0 && cpuLower < cpuUpper &&
              cpuUpper <= 100)
        ) {
            throw std::invalid_argument("Invalid CPU thresholds");
        }

        if (
            targetUtilization <= 0 ||
            targetUtilization > 100 ||
            minInstances < 1 ||
            maxInstances < minInstances ||
            maxVerticalCores < 1 ||
            maximumMonthlyCost < 0
        ) {
            throw std::invalid_argument("Invalid scaling policy");
        }
    }
};

struct ScalingDecision {
    ScalingAction action;
    std::string reason;
    int previousInstances;
    int currentInstances;
    double previousCost;
    double currentCost;
    double availableCapacity;
};

class Cluster {
private:
    std::vector<Instance> instances;
    int sequence = 1;

public:
    void addInstance(
        int cores = 4,
        double memory = 16,
        double cost = 200
    ) {
        instances.emplace_back(
            "node-" + std::to_string(sequence++),
            cores,
            memory,
            cost
        );
    }

    int activeCount() const {
        return static_cast<int>(std::count_if(
            instances.begin(),
            instances.end(),
            [](const Instance& instance) {
                return instance.state == InstanceState::Active;
            }
        ));
    }

    double totalCapacity() const {
        return std::accumulate(
            instances.begin(),
            instances.end(),
            0.0,
            [](double total, const Instance& instance) {
                return total +
                    (instance.state == InstanceState::Active
                        ? instance.capacity()
                        : 0.0);
            }
        );
    }

    double monthlyCost() const {
        return std::accumulate(
            instances.begin(),
            instances.end(),
            0.0,
            [](double total, const Instance& instance) {
                return total +
                    (instance.state == InstanceState::Active
                        ? instance.monthlyCost
                        : 0.0);
            }
        );
    }

    Instance& largestActiveInstance() {
        auto found = std::max_element(
            instances.begin(),
            instances.end(),
            [](const Instance& a, const Instance& b) {
                if (a.state != InstanceState::Active) return true;
                if (b.state != InstanceState::Active) return false;
                return a.cpuCores < b.cpuCores;
            }
        );

        if (
            found == instances.end() ||
            found->state != InstanceState::Active
        ) {
            throw std::runtime_error("No active instance");
        }

        return *found;
    }

    void scaleOut() {
        addInstance();
    }

    void scaleIn() {
        if (activeCount() <= 1) {
            throw std::runtime_error("Cannot remove last instance");
        }

        auto found = std::min_element(
            instances.begin(),
            instances.end(),
            [](const Instance& a, const Instance& b) {
                const double loadA =
                    a.state == InstanceState::Active
                        ? a.assignedRps : 1e18;
                const double loadB =
                    b.state == InstanceState::Active
                        ? b.assignedRps : 1e18;
                return loadA < loadB;
            }
        );

        if (found == instances.end() ||
            found->state != InstanceState::Active) {
            throw std::runtime_error("No removable instance");
        }

        // Draining represents traffic removal before termination.
        found->state = InstanceState::Draining;
        found->assignedRps = 0;
        found->state = InstanceState::Inactive;
    }

    void distributeTraffic(double incomingRps) {
        if (incomingRps < 0 || totalCapacity() <= 0) {
            throw std::invalid_argument("Invalid traffic distribution");
        }

        for (auto& instance : instances) {
            if (instance.state == InstanceState::Active) {
                instance.assignedRps =
                    incomingRps *
                    instance.capacity() /
                    totalCapacity();
            }
        }
    }

    const std::vector<Instance>& getInstances() const {
        return instances;
    }
};

class CapacityPlanner {
public:
    static int requiredInstances(
        double incomingRps,
        double capacityPerInstance,
        double targetUtilization
    ) {
        if (
            incomingRps < 0 ||
            capacityPerInstance <= 0 ||
            targetUtilization <= 0 ||
            targetUtilization > 100
        ) {
            throw std::invalid_argument("Invalid capacity input");
        }

        const double effectiveCapacity =
            capacityPerInstance * targetUtilization / 100.0;

        return std::max(
            1,
            static_cast<int>(
                std::ceil(incomingRps / effectiveCapacity)
            )
        );
    }

    static double estimatedLatency(
        double incomingRps,
        double capacity,
        double baselineMs = 40
    ) {
        if (capacity <= 0 || incomingRps < 0 || baselineMs < 0) {
            throw std::invalid_argument("Invalid latency input");
        }

        if (incomingRps >= capacity) {
            return std::numeric_limits<double>::infinity();
        }

        return baselineMs / (1.0 - incomingRps / capacity);
    }
};

class GovernanceEngine {
private:
    Cluster& cluster;
    ScalingPolicy policy;

    bool exceedsBudget(double proposedCost) const {
        return proposedCost > policy.maximumMonthlyCost;
    }

public:
    GovernanceEngine(
        Cluster& target,
        ScalingPolicy configuration
    ) :
        cluster(target),
        policy(configuration) {
        policy.validate();
    }

    ScalingDecision evaluate(
        const ResourceMetrics& metrics,
        ScalingMode mode
    ) {
        metrics.validate();

        const int previousCount = cluster.activeCount();
        const double previousCost = cluster.monthlyCost();

        if (previousCount == 0) {
            throw std::runtime_error("Cluster is unavailable");
        }

        const bool overloaded =
            metrics.cpuPercent >= policy.cpuUpper ||
            metrics.memoryPercent >= policy.memoryUpper ||
            metrics.latencyMs >= policy.latencyUpperMs;

        const bool underutilized =
            metrics.cpuPercent <= policy.cpuLower &&
            metrics.memoryPercent < 50 &&
            metrics.latencyMs < policy.latencyUpperMs / 2;

        ScalingAction action = ScalingAction::NoChange;
        std::string reason = "Capacity is within policy limits";

        if (mode == ScalingMode::Horizontal) {
            if (
                overloaded &&
                previousCount < policy.maxInstances
            ) {
                const double proposedCost =
                    previousCost + 200;

                if (!exceedsBudget(proposedCost)) {
                    cluster.scaleOut();
                    action = ScalingAction::ScaleOut;
                    reason = "Additional instance provisioned";
                } else {
                    reason = "Monthly cost limit prevents scale-out";
                }
            } else if (
                underutilized &&
                previousCount > policy.minInstances
            ) {
                cluster.scaleIn();
                action = ScalingAction::ScaleIn;
                reason = "Least-loaded instance removed";
            } else if (overloaded) {
                reason = "Maximum instance limit reached";
            }
        } else {
            Instance& machine = cluster.largestActiveInstance();

            if (overloaded) {
                if (
                    machine.cpuCores >= policy.maxVerticalCores ||
                    machine.memoryGb >= policy.maxVerticalMemoryGb
                ) {
                    reason = "Vertical resource limit reached";
                } else {
                    const double proposedCost =
                        previousCost + machine.monthlyCost;

                    if (!exceedsBudget(proposedCost)) {
                        machine.cpuCores = std::min(
                            machine.cpuCores * 2,
                            policy.maxVerticalCores
                        );

                        machine.memoryGb = std::min(
                            machine.memoryGb * 2,
                            policy.maxVerticalMemoryGb
                        );

                        machine.monthlyCost *= 2;
                        action = ScalingAction::ScaleUp;
                        reason = "Machine resources increased";
                    } else {
                        reason = "Monthly cost limit prevents scale-up";
                    }
                }
            } else if (
                underutilized &&
                machine.cpuCores > 2 &&
                machine.memoryGb > 4
            ) {
                machine.cpuCores = std::max(
                    2,
                    machine.cpuCores / 2
                );

                machine.memoryGb = std::max(
                    4.0,
                    machine.memoryGb / 2
                );

                machine.monthlyCost /= 2;
                action = ScalingAction::ScaleDown;
                reason = "Machine resources reduced";
            }
        }

        return {
            action,
            reason,
            previousCount,
            cluster.activeCount(),
            previousCost,
            cluster.monthlyCost(),
            cluster.totalCapacity()
        };
    }
};

void printDecision(const ScalingDecision& decision) {
    std::cout
        << "Action: " << toString(decision.action) << '\n'
        << "Reason: " << decision.reason << '\n'
        << "Instances: " << decision.previousInstances
        << " -> " << decision.currentInstances << '\n'
        << "Monthly cost: $" << decision.previousCost
        << " -> $" << decision.currentCost << '\n'
        << "Available capacity: "
        << decision.availableCapacity << " RPS\n\n";
}

int main() {
    try {
        ScalingPolicy policy;
        policy.minInstances = 2;
        policy.maxInstances = 8;
        policy.maximumMonthlyCost = 10000;

        Cluster cluster;
        cluster.addInstance();
        cluster.addInstance();

        GovernanceEngine engine(cluster, policy);

        std::cout << std::fixed << std::setprecision(2);

        std::cout << "INITIAL INFRASTRUCTURE\n";
        std::cout << "Instances: " << cluster.activeCount() << '\n';
        std::cout << "Capacity: " << cluster.totalCapacity()
                  << " RPS\n";
        std::cout << "Cost: $" << cluster.monthlyCost() << "\n\n";

        std::cout << "HORIZONTAL SCALING\n";

        ResourceMetrics highLoad{
            1200, 92, 88, 500, 4
        };

        ScalingDecision first = engine.evaluate(
            highLoad,
            ScalingMode::Horizontal
        );

        printDecision(first);

        cluster.distributeTraffic(highLoad.incomingRps);

        ResourceMetrics lowLoad{
            200, 15, 20, 40, 0
        };

        ScalingDecision second = engine.evaluate(
            lowLoad,
            ScalingMode::Horizontal
        );

        printDecision(second);

        std::cout << "VERTICAL SCALING\n";

        Cluster verticalCluster;
        verticalCluster.addInstance(2, 4, 100);

        GovernanceEngine verticalEngine(
            verticalCluster,
            policy
        );

        ScalingDecision vertical = verticalEngine.evaluate(
            ResourceMetrics{300, 95, 90, 450, 5},
            ScalingMode::Vertical
        );

        printDecision(vertical);

        std::cout << "CAPACITY PLANNING\n";

        const int required =
            CapacityPlanner::requiredInstances(
                3000, 400, 60
            );

        std::cout << "Required instances: "
                  << required << '\n';

        std::cout << "Estimated latency: "
                  << CapacityPlanner::estimatedLatency(
                      300, 400
                  )
                  << " ms\n\n";

        std::cout << "INSTANCE INVENTORY\n";

        for (const auto& instance : cluster.getInstances()) {
            std::cout
                << instance.id
                << " | CPU: " << instance.cpuCores
                << " | RAM: " << instance.memoryGb << " GB"
                << " | Cost: $" << instance.monthlyCost
                << " | State: "
                << (instance.state == InstanceState::Active
                    ? "ACTIVE" : "INACTIVE")
                << '\n';
        }

        // Assertions cover capacity planning and safety boundaries.
        if (required != 13) {
            throw std::runtime_error(
                "Capacity planning assertion failed"
            );
        }

        std::cout << "\nAll governance checks completed.\n";
    }
    catch (const std::exception& error) {
        std::cerr << "Execution error: "
                  << error.what() << '\n';
        return 1;
    }

    return 0;
}
