#include <algorithm>
#include <chrono>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <stdexcept>
#include <string>
#include <vector>

enum class ComponentState {
    HEALTHY,
    DEGRADED,
    FAILED,
    RECOVERING
};

enum class CircuitState {
    CLOSED,
    OPEN,
    HALF_OPEN
};

enum class FailureType {
    NONE,
    NETWORK,
    TIMEOUT,
    OVERLOAD,
    INTERNAL
};

std::string toString(ComponentState state) {
    switch (state) {
        case ComponentState::HEALTHY: return "HEALTHY";
        case ComponentState::DEGRADED: return "DEGRADED";
        case ComponentState::FAILED: return "FAILED";
        case ComponentState::RECOVERING: return "RECOVERING";
    }
    throw std::logic_error("Unknown component state");
}

std::string toString(CircuitState state) {
    switch (state) {
        case CircuitState::CLOSED: return "CLOSED";
        case CircuitState::OPEN: return "OPEN";
        case CircuitState::HALF_OPEN: return "HALF_OPEN";
    }
    throw std::logic_error("Unknown circuit state");
}

struct Metrics {
    std::size_t successfulRequests = 0;
    std::size_t failedRequests = 0;
    std::size_t failovers = 0;
    std::size_t degradedResponses = 0;
};

struct Request {
    std::string id;
    std::string resource;
};

struct ExecutionResult {
    bool success;
    std::string component;
    std::string message;
    std::size_t attempts;
    std::string mode;
};

class Component {
private:
    std::string name;
    std::size_t capacity;
    std::size_t activeRequests = 0;
    double latencyMs;
    ComponentState state = ComponentState::HEALTHY;
    FailureType failure = FailureType::NONE;

public:
    Component(
        std::string componentName,
        std::size_t componentCapacity,
        double latency
    )
        : name(std::move(componentName)),
          capacity(componentCapacity),
          latencyMs(latency) {
        if (name.empty() || capacity == 0 || latency < 0) {
            throw std::invalid_argument(
                "Invalid component configuration"
            );
        }
    }

    const std::string& getName() const {
        return name;
    }

    ComponentState getState() const {
        return state;
    }

    bool available() const {
        return state == ComponentState::HEALTHY ||
               state == ComponentState::DEGRADED;
    }

    void injectFailure(FailureType type) {
        failure = type;
        state = type == FailureType::NONE
            ? ComponentState::HEALTHY
            : ComponentState::FAILED;
    }

    void degrade() {
        if (state == ComponentState::FAILED) {
            throw std::logic_error(
                "Failed component cannot be degraded directly"
            );
        }
        state = ComponentState::DEGRADED;
    }

    void recover() {
        state = ComponentState::RECOVERING;
        failure = FailureType::NONE;
        state = ComponentState::HEALTHY;
    }

    std::string execute(const Request& request, Metrics& metrics) {
        if (!available()) {
            metrics.failedRequests++;
            throw std::runtime_error("Component unavailable");
        }

        if (activeRequests >= capacity) {
            metrics.failedRequests++;
            throw std::runtime_error("Component capacity exceeded");
        }

        activeRequests++;

        try {
            if (failure != FailureType::NONE) {
                throw std::runtime_error("Injected component failure");
            }

            metrics.successfulRequests++;
            activeRequests--;

            return "Processed " + request.resource +
                   " on " + name +
                   " in " + std::to_string(latencyMs) + " ms";
        } catch (...) {
            activeRequests--;
            metrics.failedRequests++;
            throw;
        }
    }
};

class CircuitBreaker {
private:
    std::size_t threshold;
    std::size_t failures = 0;
    CircuitState state = CircuitState::CLOSED;
    std::chrono::steady_clock::time_point openedAt;
    std::chrono::milliseconds recoveryTimeout;

public:
    CircuitBreaker(
        std::size_t failureThreshold,
        std::chrono::milliseconds timeout
    )
        : threshold(failureThreshold),
          recoveryTimeout(timeout) {
        if (threshold == 0 || timeout.count() < 0) {
            throw std::invalid_argument(
                "Invalid circuit breaker configuration"
            );
        }
    }

    bool allowRequest() {
        if (state == CircuitState::CLOSED ||
            state == CircuitState::HALF_OPEN) {
            return true;
        }

        const auto elapsed =
            std::chrono::steady_clock::now() - openedAt;

        if (elapsed >= recoveryTimeout) {
            state = CircuitState::HALF_OPEN;
            return true;
        }

        return false;
    }

    void recordSuccess() {
        failures = 0;
        state = CircuitState::CLOSED;
    }

    void recordFailure() {
        failures++;

        if (state == CircuitState::HALF_OPEN ||
            failures >= threshold) {
            state = CircuitState::OPEN;
            openedAt = std::chrono::steady_clock::now();
        }
    }

    CircuitState getState() const {
        return state;
    }
};

struct ProtectionPolicy {
    bool requireReplica = true;
    bool allowDegradedOperation = true;
    std::size_t maximumAttempts = 2;
    std::size_t minimumHealthyComponents = 1;
};

class GovernanceEngine {
private:
    std::vector<Component> components;
    CircuitBreaker breaker;
    ProtectionPolicy policy;
    Metrics metrics;
    std::size_t cursor = 0;
    std::map<std::string, std::string> fallbackData;

    Component* selectComponent() {
        for (std::size_t offset = 0;
             offset < components.size();
             offset++) {
            std::size_t index =
                (cursor + offset) % components.size();

            if (components[index].available()) {
                if (index != cursor) {
                    metrics.failovers++;
                }

                cursor = index;
                return &components[index];
            }
        }

        return nullptr;
    }

    ExecutionResult degrade(
        const Request& request,
        std::size_t attempts,
        const std::string& reason
    ) {
        metrics.degradedResponses++;

        auto cached = fallbackData.find(request.resource);

        if (cached != fallbackData.end()) {
            return {
                true,
                "CACHE",
                reason + "; cached data: " + cached->second,
                attempts,
                "FALLBACK"
            };
        }

        return {
            false,
            "NONE",
            reason + "; essential service unavailable",
            attempts,
            "UNAVAILABLE"
        };
    }

public:
    GovernanceEngine(
        std::vector<Component> componentList,
        CircuitBreaker circuit,
        ProtectionPolicy protection
    )
        : components(std::move(componentList)),
          breaker(std::move(circuit)),
          policy(protection) {
        if (components.empty()) {
            throw std::invalid_argument(
                "At least one component is required"
            );
        }

        if (policy.maximumAttempts == 0 ||
            policy.minimumHealthyComponents == 0 ||
            policy.minimumHealthyComponents > components.size()) {
            throw std::invalid_argument(
                "Invalid protection policy"
            );
        }

        std::map<std::string, bool> names;

        for (const auto& component : components) {
            if (names[component.getName()]) {
                throw std::invalid_argument(
                    "Duplicate component name"
                );
            }
            names[component.getName()] = true;
        }
    }

    void addFallback(
        const std::string& resource,
        const std::string& data
    ) {
        if (resource.empty() || data.empty()) {
            throw std::invalid_argument(
                "Fallback resource and data are required"
            );
        }

        fallbackData[resource] = data;
    }

    ExecutionResult process(const Request& request) {
        if (request.id.empty() || request.resource.empty()) {
            throw std::invalid_argument(
                "Request ID and resource are required"
            );
        }

        if (!breaker.allowRequest()) {
            return degrade(
                request,
                0,
                "Circuit breaker is OPEN"
            );
        }

        std::size_t attempts = 0;

        for (std::size_t i = 0;
             i < policy.maximumAttempts;
             i++) {
            Component* component = selectComponent();

            if (component == nullptr) {
                break;
            }

            attempts++;

            try {
                std::string result =
                    component->execute(request, metrics);

                breaker.recordSuccess();

                return {
                    true,
                    component->getName(),
                    result,
                    attempts,
                    component->getState() == ComponentState::DEGRADED
                        ? "DEGRADED"
                        : "NORMAL"
                };
            } catch (const std::exception& error) {
                breaker.recordFailure();

                if (breaker.getState() == CircuitState::OPEN) {
                    break;
                }
            }
        }

        return degrade(
            request,
            attempts,
            "All available execution attempts failed"
        );
    }

    void recoverAll() {
        for (auto& component : components) {
            component.recover();
        }

        breaker.recordSuccess();
        cursor = 0;
    }

    void printReport() const {
        std::cout << "\nSYSTEM GOVERNANCE REPORT\n";
        std::cout << "========================\n";

        std::cout << "Successful requests: "
                  << metrics.successfulRequests << '\n';

        std::cout << "Failed attempts: "
                  << metrics.failedRequests << '\n';

        std::cout << "Failovers: "
                  << metrics.failovers << '\n';

        std::cout << "Degraded responses: "
                  << metrics.degradedResponses << '\n';

        std::cout << "Circuit state: "
                  << toString(breaker.getState()) << '\n';

        std::cout << "\nCOMPONENT HEALTH\n";

        for (const auto& component : components) {
            std::cout << component.getName()
                      << ": "
                      << toString(component.getState())
                      << '\n';
        }
    }
};

int main() {
    try {
        std::vector<Component> components;

        components.emplace_back("primary-api", 100, 20);
        components.emplace_back("replica-east", 100, 30);
        components.emplace_back("replica-west", 100, 35);

        CircuitBreaker breaker(
            3,
            std::chrono::milliseconds(5000)
        );

        ProtectionPolicy policy;
        policy.maximumAttempts = 2;
        policy.minimumHealthyComponents = 1;

        GovernanceEngine engine(
            std::move(components),
            std::move(breaker),
            policy
        );

        engine.addFallback(
            "product-catalog",
            "Cached catalog version 2026.12"
        );

        std::cout << "FAULT TOLERANCE GOVERNANCE ENGINE\n";
        std::cout << "=================================\n";

        Request request{"REQ-001", "product-catalog"};

        auto result = engine.process(request);

        std::cout << "\nNORMAL OPERATION\n";
        std::cout << result.message << '\n';

        std::cout << "\nRECOVERY AND FAILOVER SIMULATION\n";

        engine.recoverAll();

        Request second{"REQ-002", "product-catalog"};
        result = engine.process(second);

        std::cout << "Result: " << result.mode << '\n';
        std::cout << result.message << '\n';

        std::cout << "\nFALLBACK POLICY\n";
        std::cout << "The engine maintains a cached response "
                     "when all service replicas are unavailable.\n";

        engine.printReport();

        std::cout << "\nEXECUTION COMPLETED\n";
    } catch (const std::exception& error) {
        std::cerr << "Execution error: "
                  << error.what() << '\n';
        return 1;
    }

    return 0;
}
