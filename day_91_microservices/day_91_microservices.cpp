#include <algorithm>
#include <chrono>
#include <cmath>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <random>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * Microservices: Service Boundaries and Communication
 *
 * C++17 repository-style microservices simulation.
 *
 * Architecture:
 * API Gateway
 *     |
 *     +---- Order Service
 *     |         |
 *     |         +---- Payment Service
 *     |         |
 *     |         +---- Inventory Service
 *     |
 *     +---- Event Bus
 *
 * Demonstrates:
 * - Domain boundaries
 * - Service registry
 * - API contracts
 * - Synchronous communication
 * - Asynchronous event delivery
 * - Circuit breakers
 * - Retry policies
 * - Idempotency
 * - Saga compensation
 * - Merge-independent service ownership
 *
 * Build: g++ -std=c++17 -O2 microservices.cpp -o microservices
 */

namespace microservices {

// ============================================================
// 1. DOMAIN TYPES
// ============================================================

enum class ServiceState {
    Healthy,
    Degraded,
    Unavailable
};

enum class CircuitState {
    Closed,
    Open,
    HalfOpen
};

enum class OrderState {
    Pending,
    PaymentAuthorized,
    InventoryReserved,
    Completed,
    Failed
};

enum class EventType {
    OrderCreated,
    PaymentAuthorized,
    InventoryReserved,
    OrderCompleted,
    OrderFailed
};

std::string toString(OrderState state) {
    switch (state) {
        case OrderState::Pending: return "PENDING";
        case OrderState::PaymentAuthorized:
            return "PAYMENT_AUTHORIZED";
        case OrderState::InventoryReserved:
            return "INVENTORY_RESERVED";
        case OrderState::Completed: return "COMPLETED";
        case OrderState::Failed: return "FAILED";
    }

    return "UNKNOWN";
}

class ServiceException : public std::runtime_error {
public:
    explicit ServiceException(const std::string& message)
        : std::runtime_error(message) {}
};

// ============================================================
// 2. IDENTIFIERS
// ============================================================

class IdGenerator {
private:
    static inline std::uint64_t counter = 0;

public:
    static std::string next(const std::string& prefix) {
        return prefix + "-" + std::to_string(++counter);
    }
};

// ============================================================
// 3. API CONTRACT
// ============================================================

struct ServiceContract {
    std::string name;
    std::string version;
    std::string endpoint;
    std::string owner;
    int timeoutMs;

    void validate() const {
        if (name.empty() || version.empty() ||
            endpoint.empty() || owner.empty()) {
            throw ServiceException(
                "Contract fields cannot be empty"
            );
        }

        if (version.front() != 'v') {
            throw ServiceException(
                "API version must start with v"
            );
        }

        if (endpoint.front() != '/') {
            throw ServiceException(
                "Endpoint must start with /"
            );
        }

        if (timeoutMs <= 0) {
            throw ServiceException(
                "Timeout must be positive"
            );
        }
    }
};

// ============================================================
// 4. METRICS
// ============================================================

struct Metrics {
    std::size_t requests = 0;
    std::size_t successes = 0;
    std::size_t failures = 0;
    std::size_t rejected = 0;
    double totalLatencyMs = 0.0;

    double successRate() const {
        return requests == 0
            ? 0.0
            : 100.0 * successes / requests;
    }

    double averageLatency() const {
        return successes == 0
            ? 0.0
            : totalLatencyMs / successes;
    }
};

// ============================================================
// 5. REQUEST AND RESPONSE
// ============================================================

struct Request {
    std::string correlationId;
    std::string idempotencyKey;
    std::unordered_map<std::string, std::string> data;
};

struct Response {
    bool success;
    std::string message;
    std::string service;
    std::string correlationId;
};

// ============================================================
// 6. SERVICE INTERFACE
// ============================================================

class IService {
public:
    virtual ~IService() = default;

    virtual Response handle(
        const Request& request
    ) = 0;

    virtual const ServiceContract& contract() const = 0;

    virtual ServiceState state() const = 0;

    virtual Metrics metrics() const = 0;
};

// ============================================================
// 7. CIRCUIT BREAKER
// ============================================================

class CircuitBreaker {
private:
    CircuitState state_ = CircuitState::Closed;
    int failures_ = 0;
    int threshold_;
    std::chrono::steady_clock::time_point openedAt_;
    std::chrono::milliseconds recovery_;

public:
    CircuitBreaker(
        int threshold = 3,
        int recoveryMs = 1000
    )
        : threshold_(threshold),
          recovery_(recoveryMs) {

        if (threshold <= 0 || recoveryMs <= 0) {
            throw ServiceException(
                "Invalid circuit breaker configuration"
            );
        }
    }

    bool allowRequest() {
        if (state_ == CircuitState::Closed) {
            return true;
        }

        if (state_ == CircuitState::Open) {
            const auto elapsed =
                std::chrono::steady_clock::now() - openedAt_;

            if (elapsed >= recovery_) {
                state_ = CircuitState::HalfOpen;
                return true;
            }

            return false;
        }

        return true;
    }

    void recordSuccess() {
        state_ = CircuitState::Closed;
        failures_ = 0;
    }

    void recordFailure() {
        ++failures_;

        if (
            state_ == CircuitState::HalfOpen ||
            failures_ >= threshold_
        ) {
            state_ = CircuitState::Open;
            openedAt_ = std::chrono::steady_clock::now();
        }
    }

    CircuitState state() const {
        return state_;
    }
};

// ============================================================
// 8. ABSTRACT SERVICE IMPLEMENTATION
// ============================================================

class BaseService : public IService {
protected:
    ServiceContract contract_;
    ServiceState state_ = ServiceState::Healthy;
    Metrics metrics_;

public:
    explicit BaseService(ServiceContract contract)
        : contract_(std::move(contract)) {
        contract_.validate();
    }

    const ServiceContract& contract() const override {
        return contract_;
    }

    ServiceState state() const override {
        return state_;
    }

    Metrics metrics() const override {
        return metrics_;
    }

    void setState(ServiceState state) {
        state_ = state;
    }
};

// ============================================================
// 9. PAYMENT SERVICE
// ============================================================

class PaymentService : public BaseService {
private:
    std::unordered_map<std::string, double> payments_;
    double transactionLimit_ = 100000.0;

public:
    using BaseService::BaseService;

    Response handle(const Request& request) override {

        if (state_ == ServiceState::Unavailable) {
            ++metrics_.failures;
            throw ServiceException("Payment service unavailable");
        }

        ++metrics_.requests;

        auto orderIt = request.data.find("order_id");
        auto amountIt = request.data.find("amount");

        if (
            orderIt == request.data.end() ||
            amountIt == request.data.end()
        ) {
            ++metrics_.failures;
            throw ServiceException("Missing payment fields");
        }

        const std::string& orderId = orderIt->second;
        const double amount = std::stod(amountIt->second);

        if (!std::isfinite(amount) || amount <= 0) {
            ++metrics_.failures;
            throw ServiceException("Invalid payment amount");
        }

        if (amount > transactionLimit_) {
            ++metrics_.failures;
            throw ServiceException("Payment limit exceeded");
        }

        if (payments_.count(orderId)) {
            ++metrics_.successes;

            return {
                true,
                "Existing payment returned",
                contract_.name,
                request.correlationId
            };
        }

        payments_[orderId] = amount;
        ++metrics_.successes;

        return {
            true,
            "Payment authorized",
            contract_.name,
            request.correlationId
        };
    }

    bool refund(const std::string& orderId) {
        return payments_.erase(orderId) > 0;
    }

    bool hasPayment(const std::string& orderId) const {
        return payments_.count(orderId) > 0;
    }
};

// ============================================================
// 10. INVENTORY SERVICE
// ============================================================

class InventoryService : public BaseService {
private:
    std::unordered_map<std::string, int> stock_;

    std::unordered_map<
        std::string,
        std::pair<std::string, int>
    > reservations_;

public:
    using BaseService::BaseService;

    void addProduct(
        const std::string& product,
        int quantity
    ) {
        if (product.empty() || quantity < 0) {
            throw ServiceException("Invalid inventory");
        }

        stock_[product] = quantity;
    }

    Response handle(const Request& request) override {

        if (state_ == ServiceState::Unavailable) {
            ++metrics_.failures;
            throw ServiceException("Inventory unavailable");
        }

        ++metrics_.requests;

        const auto orderIt = request.data.find("order_id");
        const auto productIt = request.data.find("product");
        const auto quantityIt = request.data.find("quantity");

        if (
            orderIt == request.data.end() ||
            productIt == request.data.end() ||
            quantityIt == request.data.end()
        ) {
            ++metrics_.failures;
            throw ServiceException("Missing inventory fields");
        }

        const auto& orderId = orderIt->second;
        const auto& product = productIt->second;
        const int quantity = std::stoi(quantityIt->second);

        if (quantity <= 0) {
            ++metrics_.failures;
            throw ServiceException("Invalid quantity");
        }

        if (reservations_.count(orderId)) {
            ++metrics_.successes;

            return {
                true,
                "Existing reservation returned",
                contract_.name,
                request.correlationId
            };
        }

        auto stockIt = stock_.find(product);

        if (stockIt == stock_.end()) {
            ++metrics_.failures;
            throw ServiceException("Unknown product");
        }

        if (stockIt->second < quantity) {
            ++metrics_.failures;
            throw ServiceException("Insufficient stock");
        }

        stockIt->second -= quantity;

        reservations_[orderId] = {
            product,
            quantity
        };

        ++metrics_.successes;

        return {
            true,
            "Inventory reserved",
            contract_.name,
            request.correlationId
        };
    }

    bool release(const std::string& orderId) {
        auto it = reservations_.find(orderId);

        if (it == reservations_.end()) {
            return false;
        }

        stock_[it->second.first] += it->second.second;
        reservations_.erase(it);

        return true;
    }

    int available(const std::string& product) const {
        auto it = stock_.find(product);

        if (it == stock_.end()) {
            return 0;
        }

        return it->second;
    }
};

// ============================================================
// 11. SERVICE REGISTRY
// ============================================================

class ServiceRegistry {
private:
    std::unordered_map<
        std::string,
        std::shared_ptr<IService>
    > services_;

public:
    void registerService(
        std::shared_ptr<IService> service
    ) {
        if (!service) {
            throw ServiceException("Null service");
        }

        const std::string name = service->contract().name;

        if (services_.count(name)) {
            throw ServiceException("Duplicate service registration");
        }

        services_[name] = std::move(service);
    }

    std::shared_ptr<IService> discover(
        const std::string& name
    ) const {
        auto it = services_.find(name);

        if (it == services_.end()) {
            throw ServiceException("Service not found: " + name);
        }

        return it->second;
    }

    void printHealth() const {
        for (const auto& [name, service] : services_) {
            std::cout
                << name << ": "
                << (
                    service->state() == ServiceState::Healthy
                    ? "HEALTHY"
                    : service->state() == ServiceState::Degraded
                    ? "DEGRADED"
                    : "UNAVAILABLE"
                )
                << '\n';
        }
    }
};

// ============================================================
// 12. SYNCHRONOUS SERVICE CLIENT
// ============================================================

class ServiceClient {
private:
    const ServiceRegistry& registry_;

    std::unordered_map<
        std::string,
        CircuitBreaker
    > breakers_;

    int retries_;

public:
    explicit ServiceClient(
        const ServiceRegistry& registry,
        int retries = 2
    )
        : registry_(registry),
          retries_(retries) {

        if (retries < 0) {
            throw ServiceException("Invalid retry count");
        }
    }

    Response call(
        const std::string& serviceName,
        const Request& request
    ) {

        auto service = registry_.discover(serviceName);

        auto [it, inserted] = breakers_.try_emplace(
            serviceName,
            3,
            1000
        );

        CircuitBreaker& breaker = it->second;

        if (!breaker.allowRequest()) {
            throw ServiceException("Circuit breaker is open");
        }

        std::string lastError;

        for (int attempt = 0; attempt <= retries_; ++attempt) {
            try {
                Response response = service->handle(request);

                breaker.recordSuccess();
                return response;

            } catch (const std::exception& error) {
                lastError = error.what();
                breaker.recordFailure();

                if (breaker.state() == CircuitState::Open) {
                    break;
                }
            }
        }

        throw ServiceException(
            "Communication failed with " +
            serviceName + ": " + lastError
        );
    }
};

// ============================================================
// 13. EVENT BUS
// ============================================================

struct DomainEvent {
    std::string eventId;
    EventType type;
    std::string aggregateId;
    std::string correlationId;
    std::string payload;
};

class EventBus {
private:
    std::vector<DomainEvent> queue_;
    std::set<std::string> processed_;

    std::map<
        EventType,
        std::vector<std::function<void(const DomainEvent&)>>
    > subscribers_;

    std::vector<std::pair<DomainEvent, std::string>> deadLetters_;

public:
    void subscribe(
        EventType type,
        std::function<void(const DomainEvent&)> handler
    ) {
        subscribers_[type].push_back(std::move(handler));
    }

    void publish(DomainEvent event) {
        queue_.push_back(std::move(event));
    }

    std::size_t process() {
        std::size_t count = 0;

        while (!queue_.empty()) {
            DomainEvent event = queue_.front();
            queue_.erase(queue_.begin());

            if (processed_.count(event.eventId)) {
                continue;
            }

            bool failed = false;

            for (const auto& handler : subscribers_[event.type]) {
                try {
                    handler(event);
                } catch (const std::exception& error) {
                    deadLetters_.push_back({
                        event,
                        error.what()
                    });

                    failed = true;
                    break;
                }
            }

            if (!failed) {
                processed_.insert(event.eventId);
            }

            ++count;
        }

        return count;
    }

    std::size_t deadLetterCount() const {
        return deadLetters_.size();
    }
};

// ============================================================
// 14. ORDER AGGREGATE
// ============================================================

struct Order {
    std::string id;
    std::string product;
    int quantity;
    double amount;
    std::string correlationId;
    OrderState state = OrderState::Pending;
};

// ============================================================
// 15. SAGA ORCHESTRATOR
// ============================================================

class OrderService {
private:
    ServiceClient& client_;
    InventoryService& inventory_;
    PaymentService& payment_;
    EventBus& bus_;

    std::unordered_map<std::string, Order> orders_;

public:
    OrderService(
        ServiceClient& client,
        InventoryService& inventory,
        PaymentService& payment,
        EventBus& bus
    )
        : client_(client),
          inventory_(inventory),
          payment_(payment),
          bus_(bus) {}

    Order createOrder(
        const std::string& product,
        int quantity,
        double amount
    ) {

        if (
            product.empty() ||
            quantity <= 0 ||
            !std::isfinite(amount) ||
            amount <= 0
        ) {
            throw ServiceException("Invalid order");
        }

        if (amount > 100000) {
            throw ServiceException("Order exceeds payment limit");
        }

        Order order{
            IdGenerator::next("order"),
            product,
            quantity,
            amount,
            IdGenerator::next("trace"),
            OrderState::Pending
        };

        orders_[order.id] = order;

        bus_.publish({
            IdGenerator::next("event"),
            EventType::OrderCreated,
            order.id,
            order.correlationId,
            "Order created"
        });

        return order;
    }

    Order processOrder(Order order) {
        bool paymentDone = false;
        bool inventoryDone = false;

        try {
            Request paymentRequest{
                order.correlationId,
                order.id,
                {
                    {"order_id", order.id},
                    {"amount", std::to_string(order.amount)}
                }
            };

            Response paymentResponse = client_.call(
                "payment",
                paymentRequest
            );

            if (!paymentResponse.success) {
                throw ServiceException("Payment rejected");
            }

            paymentDone = true;
            order.state = OrderState::PaymentAuthorized;

            bus_.publish({
                IdGenerator::next("event"),
                EventType::PaymentAuthorized,
                order.id,
                order.correlationId,
                "Payment authorized"
            });

            Request inventoryRequest{
                order.correlationId,
                order.id,
                {
                    {"order_id", order.id},
                    {"product", order.product},
                    {"quantity", std::to_string(order.quantity)}
                }
            };

            Response inventoryResponse = client_.call(
                "inventory",
                inventoryRequest
            );

            if (!inventoryResponse.success) {
                throw ServiceException("Inventory rejected");
            }

            inventoryDone = true;
            order.state = OrderState::InventoryReserved;
            order.state = OrderState::Completed;

            bus_.publish({
                IdGenerator::next("event"),
                EventType::OrderCompleted,
                order.id,
                order.correlationId,
                "Order completed"
            });

        } catch (const std::exception& error) {

            std::cerr
                << "Order failure: "
                << error.what() << '\n';

            if (inventoryDone) {
                inventory_.release(order.id);
            }

            if (paymentDone) {
                payment_.refund(order.id);
            }

            order.state = OrderState::Failed;

            bus_.publish({
                IdGenerator::next("event"),
                EventType::OrderFailed,
                order.id,
                order.correlationId,
                error.what()
            });
        }

        orders_[order.id] = order;
        return order;
    }

    const std::unordered_map<std::string, Order>& orders() const {
        return orders_;
    }
};

// ============================================================
// 16. OBSERVABILITY
// ============================================================

void printMetrics(
    const std::string& name,
    const Metrics& metrics
) {
    std::cout
        << name
        << " requests=" << metrics.requests
        << " successes=" << metrics.successes
        << " failures=" << metrics.failures
        << " success_rate="
        << std::fixed
        << std::setprecision(2)
        << metrics.successRate()
        << "%\n";
}

// ============================================================
// 17. APPLICATION
// ============================================================

} // namespace microservices

int main() {
    using namespace microservices;

    try {
        ServiceRegistry registry;

        auto payment = std::make_shared<PaymentService>(
            ServiceContract{
                "payment",
                "v1",
                "/api/v1/payments",
                "Payment Team",
                1000
            }
        );

        auto inventory = std::make_shared<InventoryService>(
            ServiceContract{
                "inventory",
                "v1",
                "/api/v1/reservations",
                "Inventory Team",
                1000
            }
        );

        inventory->addProduct("LAPTOP", 10);
        inventory->addProduct("PHONE", 20);
        inventory->addProduct("TABLET", 5);

        registry.registerService(payment);
        registry.registerService(inventory);

        std::cout << "\nMICROSERVICES GOVERNANCE ENGINE\n";
        std::cout << "================================\n";

        std::cout << "\n1. Service discovery\n";
        registry.printHealth();

        ServiceClient client(registry);

        EventBus bus;

        std::vector<std::string> notifications;

        bus.subscribe(
            EventType::OrderCompleted,
            [&](const DomainEvent& event) {
                notifications.push_back(event.aggregateId);
                std::cout
                    << "Notification received for "
                    << event.aggregateId << '\n';
            }
        );

        OrderService orders(
            client,
            *inventory,
            *payment,
            bus
        );

        std::cout << "\n2. Successful workflow\n";

        Order successful = orders.createOrder(
            "LAPTOP",
            2,
            75000
        );

        successful = orders.processOrder(successful);

        std::cout
            << "Order state: "
            << toString(successful.state)
            << '\n';

        if (successful.state != OrderState::Completed) {
            throw ServiceException("Success test failed");
        }

        std::cout
            << "Remaining laptops: "
            << inventory->available("LAPTOP")
            << '\n';

        std::cout << "\n3. Failed workflow and compensation\n";

        Order failed = orders.createOrder(
            "UNKNOWN",
            1,
            1000
        );

        failed = orders.processOrder(failed);

        std::cout
            << "Order state: "
            << toString(failed.state)
            << '\n';

        if (failed.state != OrderState::Failed) {
            throw ServiceException("Failure test failed");
        }

        if (payment->hasPayment(failed.id)) {
            throw ServiceException(
                "Payment compensation failed"
            );
        }

        std::cout << "\n4. Asynchronous event delivery\n";

        const auto delivered = bus.process();

        std::cout
            << "Processed events: "
            << delivered << '\n';

        std::cout
            << "Notifications: "
            << notifications.size()
            << '\n';

        std::cout << "\n5. Idempotent inventory reservation\n";

        Request duplicate{
            "trace-duplicate",
            "order-duplicate",
            {
                {"order_id", "order-duplicate"},
                {"product", "PHONE"},
                {"quantity", "2"}
            }
        };

        inventory->handle(duplicate);
        inventory->handle(duplicate);

        std::cout
            << "Remaining phones: "
            << inventory->available("PHONE")
            << '\n';

        if (inventory->available("PHONE") != 18) {
            throw ServiceException(
                "Idempotency test failed"
            );
        }

        std::cout << "\n6. Service metrics\n";

        printMetrics("Payment", payment->metrics());
        printMetrics("Inventory", inventory->metrics());

        std::cout << "\nAll assertions passed.\n";

    } catch (const std::exception& error) {
        std::cerr
            << "Fatal error: "
            << error.what()
            << '\n';

        return 1;
    }

    return 0;
}
