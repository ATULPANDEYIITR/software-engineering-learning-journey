#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <numeric>
#include <random>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Service Discovery and Repository Governance Engine
 *
 * C++17 implementation of a dynamic service registry.
 *
 * Features:
 * - Service instance registration
 * - Unique instance identifiers
 * - Health state transitions
 * - TTL and heartbeat management
 * - Version and metadata filtering
 * - Round-robin selection
 * - Weighted endpoint selection
 * - Graceful draining
 * - Deregistration
 * - Thread-safe registry operations
 * - Monitoring and statistics
 */

using Clock = std::chrono::steady_clock;

enum class HealthStatus {
    Starting,
    Healthy,
    Unhealthy,
    Draining
};

std::string statusName(HealthStatus status) {
    switch (status) {
        case HealthStatus::Starting: return "STARTING";
        case HealthStatus::Healthy: return "HEALTHY";
        case HealthStatus::Unhealthy: return "UNHEALTHY";
        case HealthStatus::Draining: return "DRAINING";
    }

    return "UNKNOWN";
}

struct ServiceInstance {
    std::string id;
    std::string service;
    std::string host;
    int port;
    std::string version;
    int ttlSeconds;
    int weight;

    std::map<std::string, std::string> metadata;

    HealthStatus status = HealthStatus::Starting;

    Clock::time_point registeredAt;
    Clock::time_point lastHeartbeat;

    ServiceInstance(
        std::string instanceId,
        std::string serviceName,
        std::string hostname,
        int servicePort,
        std::string serviceVersion,
        int ttl,
        int capacityWeight,
        std::map<std::string, std::string> attributes
    )
        : id(std::move(instanceId)),
          service(std::move(serviceName)),
          host(std::move(hostname)),
          port(servicePort),
          version(std::move(serviceVersion)),
          ttlSeconds(ttl),
          weight(capacityWeight),
          metadata(std::move(attributes)),
          registeredAt(Clock::now()),
          lastHeartbeat(Clock::now()) {
    }

    void validate() const {
        if (id.empty() || service.empty() || host.empty()) {
            throw std::invalid_argument(
                "ID, service and host are required"
            );
        }

        if (port < 1 || port > 65535) {
            throw std::invalid_argument("Invalid port");
        }

        if (version.empty()) {
            throw std::invalid_argument("Version is required");
        }

        if (ttlSeconds <= 0 || weight <= 0) {
            throw std::invalid_argument(
                "TTL and weight must be positive"
            );
        }

        if (metadata.size() > 50) {
            throw std::invalid_argument("Metadata limit exceeded");
        }

        for (const auto& [key, value] : metadata) {
            if (key.empty() || key.size() > 100 ||
                value.size() > 500) {
                throw std::invalid_argument("Invalid metadata");
            }
        }
    }
};

struct DiscoveryFilter {
    std::string version;
    std::map<std::string, std::string> metadata;
};

class ServiceRegistry {

private:
    std::unordered_map<
        std::string,
        std::unordered_map<std::string, ServiceInstance>
    > services;

    std::unordered_map<std::string, std::size_t> roundRobin;

    mutable std::mutex mutex;

    std::uint64_t generatedId = 0;

    std::mt19937 randomEngine{std::random_device{}()};

    std::string generateId() {
        return "instance-" + std::to_string(++generatedId);
    }

    bool matches(
        const ServiceInstance& instance,
        const DiscoveryFilter& filter
    ) const {

        if (instance.status != HealthStatus::Healthy) {
            return false;
        }

        if (!filter.version.empty() &&
            instance.version != filter.version) {
            return false;
        }

        for (const auto& [key, value] : filter.metadata) {
            auto it = instance.metadata.find(key);

            if (it == instance.metadata.end() ||
                it->second != value) {
                return false;
            }
        }

        return true;
    }

public:

    std::string registerService(ServiceInstance instance) {
        std::lock_guard<std::mutex> lock(mutex);

        instance.validate();

        auto& group = services[instance.service];

        if (group.count(instance.id)) {
            throw std::runtime_error("Duplicate instance ID");
        }

        instance.status = HealthStatus::Healthy;
        instance.lastHeartbeat = Clock::now();

        const std::string id = instance.id;

        group.emplace(id, std::move(instance));

        std::cout << "[REGISTERED] " << id << '\n';

        return id;
    }

    std::string registerDynamic(
        const std::string& service,
        const std::string& host,
        int port,
        const std::string& version,
        int ttl,
        int weight,
        std::map<std::string, std::string> metadata
    ) {

        std::string id;

        {
            std::lock_guard<std::mutex> lock(mutex);
            id = generateId();
        }

        ServiceInstance instance(
            id, service, host, port, version,
            ttl, weight, std::move(metadata)
        );

        return registerService(std::move(instance));
    }

    void heartbeat(
        const std::string& service,
        const std::string& id
    ) {
        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end() ||
            !group->second.count(id)) {
            throw std::runtime_error("Instance not found");
        }

        auto& instance = group->second.at(id);

        if (instance.status == HealthStatus::Draining) {
            throw std::runtime_error(
                "Cannot heartbeat a draining instance"
            );
        }

        instance.lastHeartbeat = Clock::now();
        instance.status = HealthStatus::Healthy;
    }

    void setHealth(
        const std::string& service,
        const std::string& id,
        bool healthy
    ) {
        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end() ||
            !group->second.count(id)) {
            throw std::runtime_error("Instance not found");
        }

        auto& instance = group->second.at(id);

        if (instance.status == HealthStatus::Draining) {
            throw std::runtime_error("Instance is draining");
        }

        instance.status = healthy
            ? HealthStatus::Healthy
            : HealthStatus::Unhealthy;
    }

    void drain(
        const std::string& service,
        const std::string& id
    ) {
        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end() ||
            !group->second.count(id)) {
            throw std::runtime_error("Instance not found");
        }

        group->second.at(id).status = HealthStatus::Draining;
    }

    bool deregister(
        const std::string& service,
        const std::string& id
    ) {
        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end()) {
            return false;
        }

        if (!group->second.erase(id)) {
            return false;
        }

        if (group->second.empty()) {
            services.erase(group);
        }

        return true;
    }

    // Remove instances whose heartbeat lease has expired.
    std::size_t expireStale() {
        std::lock_guard<std::mutex> lock(mutex);

        const auto now = Clock::now();

        std::size_t removed = 0;

        for (auto group = services.begin();
             group != services.end();) {

            auto& instances = group->second;

            for (auto instance = instances.begin();
                 instance != instances.end();) {

                auto elapsed = std::chrono::duration_cast<
                    std::chrono::seconds
                >(now - instance->second.lastHeartbeat).count();

                if (elapsed > instance->second.ttlSeconds) {
                    instance = instances.erase(instance);
                    ++removed;
                } else {
                    ++instance;
                }
            }

            if (instances.empty()) {
                group = services.erase(group);
            } else {
                ++group;
            }
        }

        return removed;
    }

    std::vector<ServiceInstance> discover(
        const std::string& service,
        const DiscoveryFilter& filter = {}
    ) const {

        std::lock_guard<std::mutex> lock(mutex);

        std::vector<ServiceInstance> result;

        auto group = services.find(service);

        if (group == services.end()) {
            return result;
        }

        for (const auto& [id, instance] : group->second) {
            if (matches(instance, filter)) {
                result.push_back(instance);
            }
        }

        return result;
    }

    ServiceInstance resolveRoundRobin(
        const std::string& service,
        const DiscoveryFilter& filter = {}
    ) {

        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end()) {
            throw std::runtime_error("Service not found");
        }

        std::vector<ServiceInstance> candidates;

        for (const auto& [id, instance] : group->second) {
            if (matches(instance, filter)) {
                candidates.push_back(instance);
            }
        }

        if (candidates.empty()) {
            throw std::runtime_error(
                "No healthy instance available"
            );
        }

        std::sort(
            candidates.begin(),
            candidates.end(),
            [](const auto& a, const auto& b) {
                return a.id < b.id;
            }
        );

        std::size_t& index = roundRobin[service];

        ServiceInstance selected =
            candidates[index % candidates.size()];

        ++index;

        return selected;
    }

    ServiceInstance resolveWeighted(
        const std::string& service
    ) {

        std::lock_guard<std::mutex> lock(mutex);

        auto group = services.find(service);

        if (group == services.end()) {
            throw std::runtime_error("Service not found");
        }

        std::vector<const ServiceInstance*> candidates;

        for (const auto& [id, instance] : group->second) {
            if (instance.status == HealthStatus::Healthy) {
                candidates.push_back(&instance);
            }
        }

        if (candidates.empty()) {
            throw std::runtime_error("No healthy instance");
        }

        std::vector<int> weights;

        for (const auto* instance : candidates) {
            weights.push_back(instance->weight);
        }

        std::discrete_distribution<std::size_t> distribution(
            weights.begin(), weights.end()
        );

        return *candidates[distribution(randomEngine)];
    }

    void printInventory() const {
        std::lock_guard<std::mutex> lock(mutex);

        std::cout << "\nREGISTRY INVENTORY\n";

        for (const auto& [service, instances] : services) {
            std::map<std::string, int> counts;

            for (const auto& [id, instance] : instances) {
                counts[statusName(instance.status)]++;
            }

            std::cout << service << '\n';

            for (const auto& [status, count] : counts) {
                std::cout << "  " << status
                          << ": " << count << '\n';
            }
        }
    }

    std::size_t totalInstances() const {
        std::lock_guard<std::mutex> lock(mutex);

        std::size_t count = 0;

        for (const auto& [service, instances] : services) {
            count += instances.size();
        }

        return count;
    }
};

// -------------------------------------------------------
// Application
// -------------------------------------------------------

int main() {

    try {
        ServiceRegistry registry;

        std::cout << "DYNAMIC SERVICE DISCOVERY\n";

        const auto paymentA = registry.registerDynamic(
            "payment-service",
            "10.0.0.10",
            8080,
            "v1",
            60,
            3,
            {
                {"region", "asia"},
                {"environment", "production"}
            }
        );

        const auto paymentB = registry.registerDynamic(
            "payment-service",
            "10.0.0.11",
            8080,
            "v1",
            60,
            1,
            {
                {"region", "asia"},
                {"environment", "production"}
            }
        );

        registry.registerDynamic(
            "inventory-service",
            "10.0.1.20",
            9090,
            "v2",
            60,
            2,
            {
                {"region", "europe"}
            }
        );

        std::cout << "\nDISCOVERY\n";

        DiscoveryFilter filter;
        filter.version = "v1";
        filter.metadata["environment"] = "production";

        auto results = registry.discover(
            "payment-service", filter
        );

        for (const auto& instance : results) {
            std::cout << instance.host << ':'
                      << instance.port << '\n';
        }

        std::cout << "\nROUND ROBIN\n";

        for (int i = 0; i < 4; ++i) {
            auto selected = registry.resolveRoundRobin(
                "payment-service", filter
            );

            std::cout << selected.host << ':'
                      << selected.port << '\n';
        }

        std::cout << "\nWEIGHTED SELECTION\n";

        auto weighted = registry.resolveWeighted(
            "payment-service"
        );

        std::cout << weighted.host << ':'
                  << weighted.port << '\n';

        std::cout << "\nHEALTH TRANSITION\n";

        registry.setHealth(
            "payment-service", paymentB, false
        );

        std::cout << "Healthy instances: "
                  << registry.discover(
                      "payment-service"
                  ).size() << '\n';

        registry.setHealth(
            "payment-service", paymentB, true
        );

        registry.heartbeat(
            "payment-service", paymentA
        );

        std::cout << "\nDRAINING\n";

        registry.drain(
            "payment-service", paymentB
        );

        std::cout << "Available instances: "
                  << registry.discover(
                      "payment-service"
                  ).size() << '\n';

        registry.deregister(
            "payment-service", paymentB
        );

        registry.printInventory();

        std::cout << "\nTOTAL INSTANCES: "
                  << registry.totalInstances() << '\n';

        std::cout << "\nVALIDATION TESTS\n";

        bool rejected = false;

        try {
            registry.registerDynamic(
                "invalid-service",
                "localhost",
                70000,
                "v1",
                30,
                1,
                {}
            );
        } catch (const std::invalid_argument&) {
            rejected = true;
        }

        if (!rejected) {
            throw std::runtime_error(
                "Invalid port was accepted"
            );
        }

        if (registry.deregister(
            "payment-service", paymentB
        )) {
            throw std::runtime_error(
                "Duplicate deregistration accepted"
            );
        }

        std::cout << "All tests passed.\n";

    } catch (const std::exception& error) {
        std::cerr << "ERROR: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
