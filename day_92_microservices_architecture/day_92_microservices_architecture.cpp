#include <algorithm>
#include <functional>
#include <iostream>
#include <map>
#include <queue>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

/*
 * Microservices Architecture: Decomposition and Ownership
 *
 * C++17
 *
 * Implements:
 * - Domain and capability modeling
 * - Service ownership
 * - Dependency graph
 * - Cycle detection
 * - Database ownership
 * - API contract validation
 * - Event-driven communication
 * - Idempotent event processing
 * - Merge-free architecture policy evaluation
 * - Service health management
 */

// ==========================================================
// 1. DOMAIN TYPES
// ==========================================================

enum class ServiceStatus {
    Active,
    Degraded,
    Failed
};

enum class CommunicationType {
    Synchronous,
    Asynchronous
};

enum class EventStatus {
    Pending,
    Published,
    Failed
};

struct Capability {
    string name;
    string description;
};

struct Service {
    string name;
    string boundedContext;
    string ownerTeam;
    string database;
    vector<Capability> capabilities;
    ServiceStatus status = ServiceStatus::Active;
    set<string> dependencies;
};

struct ApiContract {
    string provider;
    string consumer;
    string endpoint;
    string method;
    string version;
    CommunicationType communication;
};

struct DomainEvent {
    string id;
    string type;
    string source;
    map<string, string> payload;
    EventStatus status = EventStatus::Pending;
};

// ==========================================================
// 2. EXCEPTIONS
// ==========================================================

class ArchitectureException : public runtime_error {
public:
    explicit ArchitectureException(const string& message)
        : runtime_error(message) {}
};

// ==========================================================
// 3. SERVICE REGISTRY
// ==========================================================

class ServiceRegistry {
private:
    map<string, Service> services;

    bool detectCycle(
        const string& node,
        set<string>& visited,
        set<string>& active
    ) const {

        if (active.count(node)) return true;
        if (visited.count(node)) return false;

        active.insert(node);

        const auto& service = services.at(node);

        for (const string& dependency : service.dependencies) {
            if (detectCycle(dependency, visited, active)) {
                return true;
            }
        }

        active.erase(node);
        visited.insert(node);

        return false;
    }

public:
    void registerService(const Service& service) {

        if (service.name.empty() ||
            service.ownerTeam.empty() ||
            service.database.empty() ||
            service.boundedContext.empty()) {

            throw ArchitectureException(
                "Service metadata is incomplete"
            );
        }

        if (service.capabilities.empty()) {
            throw ArchitectureException(
                "A service requires a business capability"
            );
        }

        if (services.count(service.name)) {
            throw ArchitectureException(
                "Duplicate service: " + service.name
            );
        }

        services.emplace(service.name, service);
    }

    const Service& get(const string& name) const {

        auto it = services.find(name);

        if (it == services.end()) {
            throw ArchitectureException(
                "Unknown service: " + name
            );
        }

        return it->second;
    }

    Service& getMutable(const string& name) {

        auto it = services.find(name);

        if (it == services.end()) {
            throw ArchitectureException(
                "Unknown service: " + name
            );
        }

        return it->second;
    }

    void addDependency(
        const string& consumer,
        const string& provider
    ) {

        if (consumer == provider) {
            throw ArchitectureException(
                "Self-dependency is prohibited"
            );
        }

        get(provider);

        Service& source = getMutable(consumer);

        if (!source.dependencies.insert(provider).second) {
            return;
        }

        if (hasCycle()) {
            source.dependencies.erase(provider);

            throw ArchitectureException(
                "Dependency cycle rejected"
            );
        }
    }

    bool hasCycle() const {

        set<string> visited;
        set<string> active;

        for (const auto& entry : services) {
            if (!visited.count(entry.first)) {
                if (detectCycle(
                    entry.first,
                    visited,
                    active
                )) {
                    return true;
                }
            }
        }

        return false;
    }

    vector<string> dependencyOrder() const {

        map<string, int> indegree;
        map<string, vector<string>> dependents;

        for (const auto& entry : services) {
            indegree[entry.first] = 0;
        }

        for (const auto& entry : services) {
            const string& consumer = entry.first;

            for (const string& provider :
                 entry.second.dependencies) {

                ++indegree[consumer];
                dependents[provider].push_back(consumer);
            }
        }

        queue<string> ready;

        for (const auto& entry : indegree) {
            if (entry.second == 0) {
                ready.push(entry.first);
            }
        }

        vector<string> result;

        while (!ready.empty()) {
            string current = ready.front();
            ready.pop();

            result.push_back(current);

            for (const string& consumer :
                 dependents[current]) {

                if (--indegree[consumer] == 0) {
                    ready.push(consumer);
                }
            }
        }

        if (result.size() != services.size()) {
            throw ArchitectureException(
                "Cannot sort cyclic dependencies"
            );
        }

        return result;
    }

    const map<string, Service>& all() const {
        return services;
    }
};

// ==========================================================
// 4. DATABASE OWNERSHIP
// ==========================================================

class DatabaseOwnership {

private:
    unordered_map<string, string> owners;

public:
    void assign(
        const string& table,
        const string& service
    ) {

        if (table.empty() || service.empty()) {
            throw ArchitectureException(
                "Invalid ownership assignment"
            );
        }

        if (!owners.emplace(table, service).second) {
            throw ArchitectureException(
                "Table already has an owner: " + table
            );
        }
    }

    bool authorize(
        const string& service,
        const string& table,
        const string& operation
    ) const {

        if (operation != "READ" && operation != "WRITE") {
            throw ArchitectureException(
                "Unsupported database operation"
            );
        }

        auto it = owners.find(table);

        if (it == owners.end()) {
            throw ArchitectureException(
                "Table ownership is undefined"
            );
        }

        if (it->second != service) {
            throw ArchitectureException(
                service + " does not own " + table
            );
        }

        return true;
    }

    void print() const {

        cout << "\nDATABASE OWNERSHIP\n";

        for (const auto& entry : owners) {
            cout << entry.first
                 << " -> "
                 << entry.second
                 << '\n';
        }
    }
};

// ==========================================================
// 5. API CONTRACT VALIDATION
// ==========================================================

class ContractRegistry {

private:
    vector<ApiContract> contracts;

public:
    void registerContract(
        const ApiContract& contract,
        const ServiceRegistry& registry
    ) {

        registry.get(contract.provider);
        registry.get(contract.consumer);

        if (contract.endpoint.empty() ||
            contract.endpoint.front() != '/') {

            throw ArchitectureException(
                "Invalid API endpoint"
            );
        }

        static const set<string> methods = {
            "GET", "POST", "PUT", "PATCH", "DELETE"
        };

        if (!methods.count(contract.method)) {
            throw ArchitectureException(
                "Unsupported HTTP method"
            );
        }

        if (contract.version.empty() ||
            contract.version.front() != 'v') {

            throw ArchitectureException(
                "API version must start with v"
            );
        }

        if (contract.provider != contract.consumer) {
            const auto& consumer =
                registry.get(contract.consumer);

            if (!consumer.dependencies.count(
                contract.provider
            )) {
                throw ArchitectureException(
                    "Provider is not a declared dependency"
                );
            }
        }

        contracts.push_back(contract);
    }
};

// ==========================================================
// 6. EVENT PROCESSING
// ==========================================================

class EventConsumer {

private:
    string consumerName;

    unordered_set<string> processed;

    function<void(const DomainEvent&)> handler;

public:
    EventConsumer(
        string name,
        function<void(const DomainEvent&)> callback
    )
        : consumerName(move(name)),
          handler(move(callback)) {

        if (!handler) {
            throw ArchitectureException(
                "Event handler is required"
            );
        }
    }

    bool consume(const DomainEvent& event) {

        string key = consumerName + ":" + event.id;

        if (processed.count(key)) {
            return false;
        }

        // A failed handler must not mark an event as processed.
        handler(event);

        processed.insert(key);

        return true;
    }
};

class EventBroker {

private:
    unordered_map<
        string,
        vector<EventConsumer*>
    > subscribers;

public:
    void subscribe(
        const string& eventType,
        EventConsumer& consumer
    ) {
        subscribers[eventType].push_back(&consumer);
    }

    void publish(const DomainEvent& event) {

        auto it = subscribers.find(event.type);

        if (it == subscribers.end()) {
            return;
        }

        for (EventConsumer* consumer : it->second) {
            consumer->consume(event);
        }
    }
};

// ==========================================================
// 7. OUTBOX
// ==========================================================

class Outbox {

private:
    vector<DomainEvent> events;

public:
    void record(const DomainEvent& event) {

        if (event.id.empty() ||
            event.type.empty() ||
            event.source.empty()) {

            throw ArchitectureException(
                "Incomplete event"
            );
        }

        auto duplicate = find_if(
            events.begin(),
            events.end(),
            [&](const DomainEvent& existing) {
                return existing.id == event.id;
            }
        );

        if (duplicate != events.end()) {
            throw ArchitectureException(
                "Duplicate event identifier"
            );
        }

        events.push_back(event);
    }

    size_t dispatch(EventBroker& broker) {

        size_t count = 0;

        for (auto& event : events) {

            if (event.status == EventStatus::Published) {
                continue;
            }

            try {
                broker.publish(event);
                event.status = EventStatus::Published;
                ++count;
            } catch (const exception& error) {
                event.status = EventStatus::Failed;

                cerr << "Event delivery failed: "
                     << error.what()
                     << '\n';
            }
        }

        return count;
    }
};

// ==========================================================
// 8. ARCHITECTURE POLICY
// ==========================================================

class ArchitecturePolicy {

public:
    vector<string> evaluate(
        const ServiceRegistry& registry
    ) const {

        vector<string> violations;

        for (const auto& entry : registry.all()) {

            const Service& service = entry.second;

            if (service.ownerTeam.empty()) {
                violations.push_back(
                    service.name + ": missing owner"
                );
            }

            if (service.dependencies.size() > 4) {
                violations.push_back(
                    service.name + ": excessive coupling"
                );
            }

            if (service.status == ServiceStatus::Failed) {
                violations.push_back(
                    service.name + ": failed"
                );
            }
        }

        if (registry.hasCycle()) {
            violations.push_back(
                "Circular dependency exists"
            );
        }

        return violations;
    }
};

// ==========================================================
// 9. APPLICATION
// ==========================================================

int main() {

    try {

        ServiceRegistry registry;

        registry.registerService({
            "customer-service",
            "Customer Management",
            "Customer Platform",
            "customer_db",
            {
                {"registration", "Customer registration"},
                {"profile", "Customer profile management"}
            }
        });

        registry.registerService({
            "order-service",
            "Order Management",
            "Commerce Team",
            "order_db",
            {
                {"order-creation", "Create orders"},
                {"order-lifecycle", "Manage order states"}
            }
        });

        registry.registerService({
            "inventory-service",
            "Inventory Management",
            "Supply Chain Team",
            "inventory_db",
            {
                {"reservation", "Reserve inventory"},
                {"stock-control", "Manage stock"}
            }
        });

        registry.registerService({
            "payment-service",
            "Payment Processing",
            "Financial Platform",
            "payment_db",
            {
                {"authorization", "Authorize payments"},
                {"refund", "Process refunds"}
            }
        });

        registry.registerService({
            "notification-service",
            "Customer Communication",
            "Communication Team",
            "notification_db",
            {
                {"email", "Send email notifications"}
            }
        });

        registry.addDependency(
            "order-service",
            "customer-service"
        );

        registry.addDependency(
            "order-service",
            "inventory-service"
        );

        registry.addDependency(
            "order-service",
            "payment-service"
        );

        registry.addDependency(
            "notification-service",
            "order-service"
        );

        cout << "SERVICE DEPENDENCY ORDER\n";

        for (const string& name :
             registry.dependencyOrder()) {

            cout << name << '\n';
        }

        // Data ownership enforcement.
        DatabaseOwnership ownership;

        ownership.assign("customers", "customer-service");
        ownership.assign("orders", "order-service");
        ownership.assign("inventory", "inventory-service");
        ownership.assign("payments", "payment-service");

        ownership.print();

        try {
            ownership.authorize(
                "order-service",
                "customers",
                "WRITE"
            );
        } catch (const ArchitectureException& error) {
            cout << "\nOWNERSHIP VIOLATION: "
                 << error.what()
                 << '\n';
        }

        // API contract.
        ContractRegistry contracts;

        contracts.registerContract({
            "customer-service",
            "order-service",
            "/api/v1/customers/{id}",
            "GET",
            "v1",
            CommunicationType::Synchronous
        }, registry);

        // Event processing.
        vector<string> notifications;

        EventConsumer notificationConsumer(
            "notification-service",
            [&](const DomainEvent& event) {

                auto order = event.payload.find("order_id");

                if (order == event.payload.end()) {
                    throw ArchitectureException(
                        "Order identifier missing"
                    );
                }

                notifications.push_back(
                    "Notification for " + order->second
                );
            }
        );

        EventBroker broker;

        broker.subscribe(
            "OrderCreated",
            notificationConsumer
        );

        Outbox outbox;

        DomainEvent event;

        event.id = "evt-1001";
        event.type = "OrderCreated";
        event.source = "order-service";

        event.payload = {
            {"order_id", "ORD-1001"},
            {"customer_id", "CUS-101"},
            {"amount", "2500"}
        };

        outbox.record(event);

        cout << "\nPUBLISHED EVENTS: "
             << outbox.dispatch(broker)
             << '\n';

        // Duplicate delivery is idempotent.
        broker.publish(event);

        cout << "NOTIFICATIONS: "
             << notifications.size()
             << '\n';

        // Architecture policy.
        ArchitecturePolicy policy;

        vector<string> violations =
            policy.evaluate(registry);

        cout << "\nARCHITECTURE POLICY\n";

        if (violations.empty()) {
            cout << "All architecture policies passed\n";
        } else {
            for (const string& violation : violations) {
                cout << violation << '\n';
            }
        }

        // Cycle prevention.
        try {
            registry.addDependency(
                "customer-service",
                "order-service"
            );
        } catch (const ArchitectureException& error) {
            cout << "\nCYCLE PREVENTED: "
                 << error.what()
                 << '\n';
        }

    } catch (const exception& error) {

        cerr << "Fatal error: "
             << error.what()
             << '\n';

        return 1;
    }

    return 0;
}
