#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <exception>
#include <iomanip>
#include <iostream>
#include <limits>
#include <map>
#include <numeric>
#include <optional>
#include <random>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

/*
 * Load Balancing Engine
 *
 * C++17 implementation of:
 * - Backend registration
 * - Round Robin
 * - Weighted Round Robin
 * - Least Connections
 * - Health checks
 * - Failure detection
 * - Automatic failover
 * - Mergeable operational metrics
 * - Request eligibility
 *
 * The program uses simulated backend responses.
 */

enum class HealthStatus {
    Healthy,
    Unhealthy,
    Recovering,
    Disabled
};

enum class Algorithm {
    RoundRobin,
    WeightedRoundRobin,
    LeastConnections
};

enum class HttpMethod {
    GET,
    HEAD,
    OPTIONS,
    POST,
    PUT,
    DELETE
};

std::string toString(HealthStatus status) {
    switch (status) {
        case HealthStatus::Healthy: return "HEALTHY";
        case HealthStatus::Unhealthy: return "UNHEALTHY";
        case HealthStatus::Recovering: return "RECOVERING";
        case HealthStatus::Disabled: return "DISABLED";
    }

    return "UNKNOWN";
}

std::string toString(Algorithm algorithm) {
    switch (algorithm) {
        case Algorithm::RoundRobin: return "ROUND_ROBIN";
        case Algorithm::WeightedRoundRobin: return "WEIGHTED_ROUND_ROBIN";
        case Algorithm::LeastConnections: return "LEAST_CONNECTIONS";
    }

    return "UNKNOWN";
}

class LoadBalancerError : public std::runtime_error {
public:
    explicit LoadBalancerError(const std::string& message)
        : std::runtime_error(message) {}
};

struct Backend {
    std::string id;
    std::string host;
    int port;
    int weight;
    int maxConnections;

    HealthStatus status = HealthStatus::Healthy;

    int activeConnections = 0;
    int consecutiveFailures = 0;
    int consecutiveSuccesses = 0;

    std::uint64_t totalRequests = 0;
    std::uint64_t totalFailures = 0;

    bool available = true;

    Backend(
        std::string serverId,
        std::string address,
        int serverPort,
        int serverWeight = 1,
        int connectionLimit = 100
    )
        : id(std::move(serverId)),
          host(std::move(address)),
          port(serverPort),
          weight(serverWeight),
          maxConnections(connectionLimit) {

        if (id.empty() || host.empty()) {
            throw std::invalid_argument("Invalid backend identity");
        }

        if (port < 1 || port > 65535) {
            throw std::invalid_argument("Invalid backend port");
        }

        if (weight <= 0 || maxConnections <= 0) {
            throw std::invalid_argument("Invalid backend limits");
        }
    }

    bool eligible() const {
        return status == HealthStatus::Healthy &&
               activeConnections < maxConnections;
    }
};

struct Request {
    std::string id;
    std::string path;
    HttpMethod method;
    std::string clientKey;

    bool retrySafe() const {
        return method == HttpMethod::GET ||
               method == HttpMethod::HEAD ||
               method == HttpMethod::OPTIONS;
    }
};

struct Response {
    int statusCode;
    std::string requestId;
    std::string backendId;
    std::string message;
};

struct Metrics {
    std::uint64_t totalRequests = 0;
    std::uint64_t successfulRequests = 0;
    std::uint64_t failedRequests = 0;
    std::uint64_t failoverAttempts = 0;
    std::uint64_t failoverSuccesses = 0;

    double totalLatencyMs = 0.0;

    double successRate() const {
        if (totalRequests == 0) return 0.0;

        return 100.0 * successfulRequests / totalRequests;
    }
};

class HealthChecker {
private:
    int failureThreshold;
    int recoveryThreshold;

public:
    HealthChecker(int failures = 2, int recoveries = 2)
        : failureThreshold(failures),
          recoveryThreshold(recoveries) {

        if (failures <= 0 || recoveries <= 0) {
            throw std::invalid_argument("Invalid health thresholds");
        }
    }

    HealthStatus check(Backend& backend) const {
        if (backend.status == HealthStatus::Disabled) {
            return backend.status;
        }

        if (backend.available) {
            backend.consecutiveFailures = 0;
            backend.consecutiveSuccesses++;

            if (backend.status != HealthStatus::Healthy) {
                if (backend.consecutiveSuccesses >= recoveryThreshold) {
                    backend.status = HealthStatus::Healthy;
                    backend.consecutiveSuccesses = 0;
                } else {
                    backend.status = HealthStatus::Recovering;
                }
            }
        } else {
            backend.consecutiveSuccesses = 0;
            backend.consecutiveFailures++;

            if (backend.consecutiveFailures >= failureThreshold) {
                backend.status = HealthStatus::Unhealthy;
            }
        }

        return backend.status;
    }
};

class LoadBalancer {
private:
    std::map<std::string, Backend> backends;

    Algorithm algorithm;
    HealthChecker healthChecker;

    std::size_t roundRobinIndex = 0;

    std::unordered_map<std::string, int> currentWeights;

    Metrics metrics;

    int maxFailoverAttempts;

    std::vector<Backend*> eligibleBackends(
        const std::unordered_set<std::string>& excluded = {}
    ) {
        std::vector<Backend*> result;

        for (auto& entry : backends) {
            Backend& backend = entry.second;

            if (backend.eligible() &&
                excluded.count(backend.id) == 0) {
                result.push_back(&backend);
            }
        }

        return result;
    }

    Backend& selectBackend(
        const Request& request,
        const std::unordered_set<std::string>& excluded
    ) {
        auto candidates = eligibleBackends(excluded);

        if (candidates.empty()) {
            throw LoadBalancerError("No eligible backend available");
        }

        if (algorithm == Algorithm::RoundRobin) {
            Backend* selected =
                candidates[roundRobinIndex % candidates.size()];

            ++roundRobinIndex;
            return *selected;
        }

        if (algorithm == Algorithm::WeightedRoundRobin) {
            int totalWeight = 0;
            Backend* selected = nullptr;
            int highest = std::numeric_limits<int>::min();

            for (Backend* backend : candidates) {
                totalWeight += backend->weight;

                int& current = currentWeights[backend->id];
                current += backend->weight;

                if (current > highest) {
                    highest = current;
                    selected = backend;
                }
            }

            currentWeights[selected->id] -= totalWeight;
            return *selected;
        }

        if (algorithm == Algorithm::LeastConnections) {
            return **std::min_element(
                candidates.begin(),
                candidates.end(),
                [](const Backend* a, const Backend* b) {
                    const double scoreA =
                        static_cast<double>(a->activeConnections) /
                        a->weight;

                    const double scoreB =
                        static_cast<double>(b->activeConnections) /
                        b->weight;

                    if (scoreA != scoreB) {
                        return scoreA < scoreB;
                    }

                    return a->id < b->id;
                }
            );
        }

        throw LoadBalancerError("Unsupported algorithm");
    }

    Response processBackend(
        Backend& backend,
        const Request& request
    ) {
        if (!backend.available) {
            throw LoadBalancerError(
                "Connection failure: " + backend.id
            );
        }

        return {
            200,
            request.id,
            backend.id,
            "Request processed successfully"
        };
    }

public:
    LoadBalancer(
        std::vector<Backend> servers,
        Algorithm selectedAlgorithm,
        int failures = 2,
        int recoveries = 2,
        int failoverLimit = 2
    )
        : algorithm(selectedAlgorithm),
          healthChecker(failures, recoveries),
          maxFailoverAttempts(failoverLimit) {

        if (servers.empty()) {
            throw std::invalid_argument(
                "At least one backend is required"
            );
        }

        if (failoverLimit < 0) {
            throw std::invalid_argument(
                "Invalid failover limit"
            );
        }

        for (auto& server : servers) {
            const std::string id = server.id;

            if (!backends.emplace(id, std::move(server)).second) {
                throw std::invalid_argument(
                    "Duplicate backend identifier"
                );
            }
        }

        for (const auto& entry : backends) {
            currentWeights[entry.first] = 0;
        }
    }

    void runHealthChecks() {
        for (auto& entry : backends) {
            Backend& backend = entry.second;

            const HealthStatus previous = backend.status;
            const HealthStatus current = healthChecker.check(backend);

            if (previous != current) {
                std::cout
                    << "HEALTH EVENT: "
                    << backend.id << " "
                    << toString(previous) << " -> "
                    << toString(current) << '\n';
            }
        }
    }

    Response dispatch(const Request& request) {
        if (request.id.empty() ||
            request.path.empty() ||
            request.path.front() != '/') {
            throw std::invalid_argument("Invalid request");
        }

        metrics.totalRequests++;

        std::unordered_set<std::string> attempted;

        const int maxAttempts = request.retrySafe()
            ? 1 + maxFailoverAttempts
            : 1;

        for (int attempt = 0; attempt < maxAttempts; ++attempt) {
            Backend* selected = nullptr;

            try {
                selected = &selectBackend(request, attempted);
            } catch (const LoadBalancerError&) {
                break;
            }

            attempted.insert(selected->id);

            if (attempt > 0) {
                metrics.failoverAttempts++;
            }

            selected->activeConnections++;
            selected->totalRequests++;

            try {
                Response response = processBackend(
                    *selected,
                    request
                );

                selected->consecutiveFailures = 0;

                metrics.successfulRequests++;

                if (attempt > 0) {
                    metrics.failoverSuccesses++;
                }

                selected->activeConnections--;

                return response;

            } catch (const LoadBalancerError& error) {
                selected->totalFailures++;
                selected->consecutiveFailures++;
                selected->consecutiveSuccesses = 0;

                if (selected->consecutiveFailures >= 2) {
                    selected->status = HealthStatus::Unhealthy;
                }

                selected->activeConnections--;

                std::cerr
                    << "BACKEND FAILURE: "
                    << selected->id << ": "
                    << error.what() << '\n';

                if (!request.retrySafe()) {
                    break;
                }
            } catch (...) {
                selected->activeConnections--;
                throw;
            }
        }

        metrics.failedRequests++;

        throw LoadBalancerError(
            "Request could not be served: " + request.id
        );
    }

    void setAvailability(
        const std::string& id,
        bool available
    ) {
        auto iterator = backends.find(id);

        if (iterator == backends.end()) {
            throw std::out_of_range("Backend not found");
        }

        iterator->second.available = available;
    }

    void printServerReport() const {
        std::cout
            << "\nSERVER REPORT\n"
            << std::left
            << std::setw(15) << "SERVER"
            << std::setw(15) << "STATUS"
            << std::setw(12) << "WEIGHT"
            << std::setw(15) << "ACTIVE"
            << std::setw(15) << "REQUESTS"
            << std::setw(12) << "FAILURES"
            << '\n';

        for (const auto& entry : backends) {
            const Backend& server = entry.second;

            std::cout
                << std::left
                << std::setw(15) << server.id
                << std::setw(15) << toString(server.status)
                << std::setw(12) << server.weight
                << std::setw(15) << server.activeConnections
                << std::setw(15) << server.totalRequests
                << std::setw(12) << server.totalFailures
                << '\n';
        }
    }

    void printMetrics() const {
        std::cout << "\nOPERATIONAL METRICS\n";

        std::cout << "Algorithm: "
                  << toString(algorithm) << '\n';

        std::cout << "Total requests: "
                  << metrics.totalRequests << '\n';

        std::cout << "Successful requests: "
                  << metrics.successfulRequests << '\n';

        std::cout << "Failed requests: "
                  << metrics.failedRequests << '\n';

        std::cout << "Failover attempts: "
                  << metrics.failoverAttempts << '\n';

        std::cout << "Failover successes: "
                  << metrics.failoverSuccesses << '\n';

        std::cout << "Success rate: "
                  << std::fixed << std::setprecision(2)
                  << metrics.successRate() << "%\n";
    }

    const Metrics& getMetrics() const {
        return metrics;
    }
};

void runTests() {
    HealthChecker checker(2, 2);

    Backend backend("test", "127.0.0.1", 8080);

    backend.available = false;

    checker.check(backend);
    checker.check(backend);

    if (backend.status != HealthStatus::Unhealthy) {
        throw std::runtime_error("Failure detection test failed");
    }

    backend.available = true;

    checker.check(backend);
    checker.check(backend);

    if (backend.status != HealthStatus::Healthy) {
        throw std::runtime_error("Recovery test failed");
    }

    std::vector<Backend> servers;
    servers.emplace_back("a", "10.0.0.1", 8080, 3);
    servers.emplace_back("b", "10.0.0.2", 8080, 1);

    LoadBalancer balancer(
        std::move(servers),
        Algorithm::RoundRobin
    );

    Response response = balancer.dispatch({
        "TEST-1",
        "/health",
        HttpMethod::GET,
        "client-1"
    });

    if (response.statusCode != 200) {
        throw std::runtime_error("Dispatch test failed");
    }

    std::cout << "All C++ assertions passed.\n";
}

int main() {
    try {
        runTests();

        std::vector<Backend> servers;

        servers.emplace_back(
            "backend-1", "10.0.0.11", 8080, 5, 100
        );

        servers.emplace_back(
            "backend-2", "10.0.0.12", 8080, 3, 100
        );

        servers.emplace_back(
            "backend-3", "10.0.0.13", 8080, 2, 100
        );

        LoadBalancer balancer(
            std::move(servers),
            Algorithm::WeightedRoundRobin,
            2,
            2,
            2
        );

        std::cout << "\nNORMAL TRAFFIC\n";

        for (int i = 1; i <= 8; ++i) {
            std::ostringstream id;
            id << "REQ-" << std::setw(3)
               << std::setfill('0') << i;

            Response response = balancer.dispatch({
                id.str(),
                "/api/orders",
                HttpMethod::GET,
                "customer-" + std::to_string(i)
            });

            std::cout
                << response.requestId << " -> "
                << response.backendId << '\n';
        }

        std::cout << "\nSIMULATED FAILURE\n";

        balancer.setAvailability("backend-1", false);

        balancer.runHealthChecks();
        balancer.runHealthChecks();

        for (int i = 9; i <= 13; ++i) {
            try {
                Response response = balancer.dispatch({
                    "REQ-" + std::to_string(i),
                    "/api/products",
                    HttpMethod::GET,
                    "customer-" + std::to_string(i)
                });

                std::cout
                    << response.requestId << " -> "
                    << response.backendId << '\n';

            } catch (const LoadBalancerError& error) {
                std::cerr << error.what() << '\n';
            }
        }

        std::cout << "\nRECOVERY\n";

        balancer.setAvailability("backend-1", true);

        balancer.runHealthChecks();
        balancer.runHealthChecks();

        balancer.printServerReport();
        balancer.printMetrics();

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: "
                  << error.what() << '\n';

        return 1;
    }
}
