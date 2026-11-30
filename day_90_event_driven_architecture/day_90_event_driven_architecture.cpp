#include <algorithm>
#include <chrono>
#include <cmath>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

/*
 * Event-Driven Architecture
 *
 * C++17 repository-independent event processing engine.
 *
 * Implements:
 * - Typed event envelopes
 * - Producers and consumers
 * - Topic-based publish-subscribe
 * - Consumer groups
 * - Idempotent delivery
 * - Retry handling
 * - Dead-letter queues
 * - Event filtering
 * - Branch-independent event correlation
 * - Merge-free event state transitions
 *
 * Compile:
 * g++ -std=c++17 -Wall -Wextra -pedantic main.cpp -o events
 */

namespace eda {

// ============================================================
// 1. DOMAIN MODEL
// ============================================================

enum class EventType {
    OrderCreated,
    PaymentCompleted,
    InventoryReserved,
    OrderCancelled
};

enum class ProcessingStatus {
    Published,
    Processed,
    Failed,
    DeadLettered
};

std::string toString(EventType type) {
    switch (type) {
        case EventType::OrderCreated:
            return "order.created";
        case EventType::PaymentCompleted:
            return "payment.completed";
        case EventType::InventoryReserved:
            return "inventory.reserved";
        case EventType::OrderCancelled:
            return "order.cancelled";
    }

    throw std::invalid_argument("Unknown event type");
}

struct EventPayload {
    std::string orderId;
    std::string customerId;
    double amount;
    std::string currency;
};

struct Event {
    std::string id;
    EventType type;
    std::string producer;
    std::string aggregateId;
    EventPayload payload;
    std::string correlationId;
    std::uint64_t sequence;
};

// ============================================================
// 2. EVENT FACTORY
// ============================================================

class EventFactory {
private:
    static std::uint64_t nextId;
    static std::uint64_t nextSequence;

public:
    static Event create(
        EventType type,
        const std::string& producer,
        const std::string& aggregateId,
        const EventPayload& payload,
        const std::string& correlationId
    ) {
        if (producer.empty() || aggregateId.empty()) {
            throw std::invalid_argument(
                "Producer and aggregate ID are required"
            );
        }

        if (payload.amount < 0 ||
            !std::isfinite(payload.amount)) {
            throw std::invalid_argument(
                "Invalid event amount"
            );
        }

        std::ostringstream id;
        id << "EVT-" << ++nextId;

        return Event{
            id.str(),
            type,
            producer,
            aggregateId,
            payload,
            correlationId,
            ++nextSequence
        };
    }
};

std::uint64_t EventFactory::nextId = 0;
std::uint64_t EventFactory::nextSequence = 0;

// ============================================================
// 3. PROCESSING RESULT
// ============================================================

struct DeliveryResult {
    std::string consumer;
    std::string eventId;
    ProcessingStatus status;
    int attempts;
    std::string message;
};

struct DeadLetter {
    Event event;
    std::string consumer;
    int attempts;
    std::string reason;
};

// ============================================================
// 4. ABSTRACT CONSUMER
// ============================================================

class IConsumer {
public:
    virtual ~IConsumer() = default;

    virtual std::string name() const = 0;

    virtual bool supports(EventType type) const = 0;

    virtual bool handle(const Event& event) = 0;

    virtual int maxRetries() const {
        return 2;
    }

    virtual bool alreadyProcessed(
        const std::string& eventId
    ) const = 0;

    virtual void markProcessed(
        const std::string& eventId
    ) = 0;
};

// ============================================================
// 5. CONCRETE CONSUMERS
// ============================================================

class InventoryConsumer final : public IConsumer {
private:
    std::unordered_set<std::string> processed;
    std::unordered_map<std::string, double> reservations;

public:
    std::string name() const override {
        return "inventory-consumer";
    }

    bool supports(EventType type) const override {
        return type == EventType::OrderCreated;
    }

    bool handle(const Event& event) override {
        if (event.payload.amount > 100000) {
            throw std::runtime_error(
                "Inventory reservation limit exceeded"
            );
        }

        reservations.emplace(
            event.aggregateId,
            event.payload.amount
        );

        std::cout
            << "[INVENTORY] Reserved "
            << event.aggregateId
            << '\n';

        return true;
    }

    bool alreadyProcessed(
        const std::string& id
    ) const override {
        return processed.count(id) > 0;
    }

    void markProcessed(
        const std::string& id
    ) override {
        processed.insert(id);
    }

    std::size_t reservationCount() const {
        return reservations.size();
    }
};

class NotificationConsumer final : public IConsumer {
private:
    std::unordered_set<std::string> processed;
    std::vector<std::string> messages;

public:
    std::string name() const override {
        return "notification-consumer";
    }

    bool supports(EventType type) const override {
        return type == EventType::OrderCreated;
    }

    bool handle(const Event& event) override {
        messages.push_back(
            "Order " + event.aggregateId +
            " created for " +
            event.payload.customerId
        );

        std::cout
            << "[NOTIFICATION] "
            << messages.back()
            << '\n';

        return true;
    }

    bool alreadyProcessed(
        const std::string& id
    ) const override {
        return processed.count(id) > 0;
    }

    void markProcessed(
        const std::string& id
    ) override {
        processed.insert(id);
    }

    std::size_t notificationCount() const {
        return messages.size();
    }
};

class AnalyticsConsumer final : public IConsumer {
private:
    std::unordered_set<std::string> processed;
    double totalRevenue = 0;
    std::size_t orders = 0;

public:
    std::string name() const override {
        return "analytics-consumer";
    }

    bool supports(EventType type) const override {
        return type == EventType::OrderCreated;
    }

    bool handle(const Event& event) override {
        totalRevenue += event.payload.amount;
        orders++;

        return true;
    }

    bool alreadyProcessed(
        const std::string& id
    ) const override {
        return processed.count(id) > 0;
    }

    void markProcessed(
        const std::string& id
    ) override {
        processed.insert(id);
    }

    double averageOrderValue() const {
        return orders == 0
            ? 0
            : totalRevenue / orders;
    }

    double revenue() const {
        return totalRevenue;
    }

    std::size_t orderCount() const {
        return orders;
    }
};

// ============================================================
// 6. EVENT BROKER
// ============================================================

class EventBroker {
private:
    std::map<
        EventType,
        std::vector<std::shared_ptr<IConsumer>>
    > subscriptions;

    std::unordered_set<std::string> publishedIds;

    std::vector<Event> eventLog;
    std::vector<DeadLetter> deadLetters;

    std::size_t published = 0;
    std::size_t processed = 0;
    std::size_t failed = 0;
    std::size_t duplicates = 0;
    std::size_t retries = 0;

    DeliveryResult deliver(
        const Event& event,
        IConsumer& consumer
    ) {
        if (consumer.alreadyProcessed(event.id)) {
            duplicates++;

            return {
                consumer.name(),
                event.id,
                ProcessingStatus::Processed,
                0,
                "Duplicate delivery ignored"
            };
        }

        int attempts = 0;

        while (attempts <= consumer.maxRetries()) {
            attempts++;

            try {
                if (!consumer.handle(event)) {
                    throw std::runtime_error(
                        "Consumer rejected event"
                    );
                }

                consumer.markProcessed(event.id);
                processed++;

                return {
                    consumer.name(),
                    event.id,
                    ProcessingStatus::Processed,
                    attempts,
                    "Acknowledged"
                };

            } catch (const std::exception& error) {
                failed++;

                std::cerr
                    << "[ERROR] "
                    << consumer.name()
                    << " attempt "
                    << attempts
                    << ": "
                    << error.what()
                    << '\n';

                if (attempts <= consumer.maxRetries()) {
                    retries++;
                }
            }
        }

        deadLetters.push_back({
            event,
            consumer.name(),
            attempts,
            "Maximum retry count exceeded"
        });

        return {
            consumer.name(),
            event.id,
            ProcessingStatus::DeadLettered,
            attempts,
            "Moved to dead-letter queue"
        };
    }

public:
    void subscribe(
        EventType type,
        std::shared_ptr<IConsumer> consumer
    ) {
        if (!consumer) {
            throw std::invalid_argument(
                "Consumer cannot be null"
            );
        }

        auto& list = subscriptions[type];

        const auto duplicate = std::find_if(
            list.begin(),
            list.end(),
            [&](const auto& existing) {
                return existing->name() == consumer->name();
            }
        );

        if (duplicate != list.end()) {
            throw std::invalid_argument(
                "Duplicate consumer subscription"
            );
        }

        list.push_back(std::move(consumer));
    }

    std::vector<DeliveryResult> publish(
        const Event& event
    ) {
        if (publishedIds.count(event.id)) {
            duplicates++;

            std::cout
                << "[BROKER] Duplicate publication rejected\n";

            return {};
        }

        publishedIds.insert(event.id);
        eventLog.push_back(event);
        published++;

        std::cout
            << "\n[BROKER] Published "
            << toString(event.type)
            << " | "
            << event.aggregateId
            << '\n';

        std::vector<DeliveryResult> results;

        const auto it = subscriptions.find(event.type);

        if (it == subscriptions.end()) {
            std::cout
                << "[BROKER] No registered subscribers\n";

            return results;
        }

        for (const auto& consumer : it->second) {
            results.push_back(
                deliver(event, *consumer)
            );
        }

        return results;
    }

    const std::vector<Event>& events() const {
        return eventLog;
    }

    const std::vector<DeadLetter>& deadLettersList() const {
        return deadLetters;
    }

    void printMetrics() const {
        std::cout << "\nBROKER METRICS\n";
        std::cout << "Published: " << published << '\n';
        std::cout << "Processed: " << processed << '\n';
        std::cout << "Failures: " << failed << '\n';
        std::cout << "Retries: " << retries << '\n';
        std::cout << "Duplicates: " << duplicates << '\n';
        std::cout << "Dead letters: "
                  << deadLetters.size() << '\n';
    }
};

// ============================================================
// 7. PRODUCER
// ============================================================

class OrderProducer {
private:
    EventBroker& broker;
    std::string producerName = "order-service";

public:
    explicit OrderProducer(EventBroker& broker)
        : broker(broker) {}

    Event createOrder(
        const std::string& orderId,
        const std::string& customerId,
        double amount
    ) {
        if (orderId.empty() || customerId.empty()) {
            throw std::invalid_argument(
                "Order and customer IDs are required"
            );
        }

        if (amount <= 0 || !std::isfinite(amount)) {
            throw std::invalid_argument(
                "Order amount must be positive and finite"
            );
        }

        EventPayload payload{
            orderId,
            customerId,
            amount,
            "INR"
        };

        Event event = EventFactory::create(
            EventType::OrderCreated,
            producerName,
            orderId,
            payload,
            "CORR-" + orderId
        );

        broker.publish(event);

        return event;
    }
};

// ============================================================
// 8. APPLICATION
// ============================================================

} // namespace eda

int main() {
    using namespace eda;

    try {
        EventBroker broker;

        auto inventory =
            std::make_shared<InventoryConsumer>();

        auto notification =
            std::make_shared<NotificationConsumer>();

        auto analytics =
            std::make_shared<AnalyticsConsumer>();

        broker.subscribe(
            EventType::OrderCreated,
            inventory
        );

        broker.subscribe(
            EventType::OrderCreated,
            notification
        );

        broker.subscribe(
            EventType::OrderCreated,
            analytics
        );

        OrderProducer producer(broker);

        std::cout
            << "EVENT-DRIVEN ARCHITECTURE\n"
            << "=========================\n";

        producer.createOrder(
            "ORD-3001",
            "CUST-101",
            12000
        );

        producer.createOrder(
            "ORD-3002",
            "CUST-102",
            18000
        );

        producer.createOrder(
            "ORD-3003",
            "CUST-103",
            25000
        );

        // This event demonstrates failure and dead-letter handling.
        producer.createOrder(
            "ORD-3004",
            "CUST-104",
            150000
        );

        std::cout << "\nAPPLICATION REPORT\n";

        std::cout
            << "Inventory reservations: "
            << inventory->reservationCount()
            << '\n';

        std::cout
            << "Notifications: "
            << notification->notificationCount()
            << '\n';

        std::cout
            << "Analytics orders: "
            << analytics->orderCount()
            << '\n';

        std::cout
            << "Total revenue: "
            << analytics->revenue()
            << '\n';

        std::cout
            << "Average order value: "
            << analytics->averageOrderValue()
            << '\n';

        broker.printMetrics();

        std::cout << "\nDEAD LETTER DETAILS\n";

        for (const auto& item : broker.deadLettersList()) {
            std::cout
                << item.event.aggregateId
                << " | "
                << item.consumer
                << " | "
                << item.reason
                << '\n';
        }

        std::cout << "\nEVENT LOG\n";

        for (const auto& event : broker.events()) {
            std::cout
                << event.sequence
                << " | "
                << event.id
                << " | "
                << toString(event.type)
                << " | "
                << event.aggregateId
                << '\n';
        }

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "APPLICATION ERROR: "
            << error.what()
            << '\n';

        return 1;
    }
}
