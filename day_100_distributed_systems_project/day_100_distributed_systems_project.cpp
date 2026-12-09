#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <mutex>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * Distributed Systems Project
 * C++17 repository-independent commerce transaction engine.
 *
 * Demonstrates:
 * - Service boundaries
 * - Domain modeling
 * - Event-driven communication
 * - Idempotent operations
 * - Saga orchestration
 * - Inventory reservation
 * - Payment processing
 * - Compensation
 * - Retry handling
 * - Dead-letter events
 * - Health reporting
 *
 * Build: g++ -std=c++17 -O2 -pthread main.cpp -o distributed_app
 */

namespace distributed {

enum class OrderState {
    Pending,
    Confirmed,
    Cancelled
};

enum class PaymentState {
    Completed,
    Refunded,
    Failed
};

enum class ReservationState {
    Reserved,
    Released
};

std::string toString(OrderState state) {
    switch (state) {
        case OrderState::Pending: return "PENDING";
        case OrderState::Confirmed: return "CONFIRMED";
        case OrderState::Cancelled: return "CANCELLED";
    }

    throw std::logic_error("Invalid order state");
}

std::string toString(PaymentState state) {
    switch (state) {
        case PaymentState::Completed: return "COMPLETED";
        case PaymentState::Refunded: return "REFUNDED";
        case PaymentState::Failed: return "FAILED";
    }

    throw std::logic_error("Invalid payment state");
}

struct Order {
    std::string id;
    std::string customerId;
    std::string productId;
    int quantity;
    std::int64_t amount;
    OrderState state = OrderState::Pending;
};

struct Payment {
    std::string id;
    std::string orderId;
    std::int64_t amount;
    PaymentState state;
};

struct Reservation {
    std::string orderId;
    std::string productId;
    int quantity;
    ReservationState state;
};

struct Event {
    std::string id;
    std::string type;
    std::string aggregateId;
    std::string payload;
    int attempts = 0;
};

struct Product {
    std::string id;
    std::int64_t price;
    int stock;
};


// --------------------------------------------------
// Validation
// --------------------------------------------------

void validateText(
    const std::string& value,
    const std::string& field
) {
    if (
        value.empty() ||
        value.size() > 200 ||
        value.find_first_not_of(" \t\n\r") == std::string::npos
    ) {
        throw std::invalid_argument(
            "Invalid field: " + field
        );
    }
}

void validateQuantity(int quantity) {
    if (quantity < 1 || quantity > 100) {
        throw std::invalid_argument(
            "Quantity must be between 1 and 100"
        );
    }
}


// --------------------------------------------------
// Identifier generation
// --------------------------------------------------

class IdentifierGenerator {
private:
    std::uint64_t sequence_ = 0;

public:
    std::string next(const std::string& prefix) {
        std::ostringstream stream;

        stream << prefix << "-"
               << std::setw(8)
               << std::setfill('0')
               << ++sequence_;

        return stream.str();
    }
};


// --------------------------------------------------
// Event broker
// --------------------------------------------------

class EventBroker {
private:
    mutable std::mutex mutex_;
    std::vector<Event> queue_;
    std::vector<Event> deadLetters_;
    std::set<std::string> processed_;

public:
    void publish(const Event& event) {
        std::lock_guard<std::mutex> guard(mutex_);

        queue_.push_back(event);
    }

    template <typename Handler>
    std::size_t consume(Handler handler, int maxAttempts = 3) {
        if (maxAttempts < 1) {
            throw std::invalid_argument(
                "Maximum attempts must be positive"
            );
        }

        std::size_t completed = 0;

        while (true) {
            Event event;

            {
                std::lock_guard<std::mutex> guard(mutex_);

                if (queue_.empty()) {
                    break;
                }

                event = queue_.front();
                queue_.erase(queue_.begin());

                if (processed_.count(event.id)) {
                    continue;
                }
            }

            bool success = false;

            for (int attempt = 1; attempt <= maxAttempts; ++attempt) {
                try {
                    event.attempts = attempt;
                    handler(event);
                    success = true;
                    break;
                } catch (const std::exception&) {
                    if (attempt == maxAttempts) {
                        break;
                    }
                }
            }

            {
                std::lock_guard<std::mutex> guard(mutex_);

                if (success) {
                    processed_.insert(event.id);
                    ++completed;
                } else {
                    deadLetters_.push_back(event);
                }
            }
        }

        return completed;
    }

    std::size_t deadLetterCount() const {
        std::lock_guard<std::mutex> guard(mutex_);
        return deadLetters_.size();
    }

    std::size_t queuedCount() const {
        std::lock_guard<std::mutex> guard(mutex_);
        return queue_.size();
    }
};


// --------------------------------------------------
// Inventory service
// --------------------------------------------------

class InventoryService {
private:
    std::unordered_map<std::string, Product> products_;
    std::unordered_map<std::string, Reservation> reservations_;

    EventBroker& broker_;
    IdentifierGenerator& identifiers_;

    mutable std::mutex mutex_;

public:
    InventoryService(
        EventBroker& broker,
        IdentifierGenerator& identifiers
    ) : broker_(broker), identifiers_(identifiers) {

        products_.emplace(
            "LAPTOP",
            Product{"LAPTOP", 75000, 10}
        );

        products_.emplace(
            "PHONE",
            Product{"PHONE", 25000, 20}
        );

        products_.emplace(
            "TABLET",
            Product{"TABLET", 35000, 15}
        );
    }

    Reservation reserve(
        const std::string& orderId,
        const std::string& productId,
        int quantity
    ) {
        validateQuantity(quantity);

        std::lock_guard<std::mutex> guard(mutex_);

        auto existing = reservations_.find(orderId);

        if (existing != reservations_.end()) {
            return existing->second;
        }

        auto product = products_.find(productId);

        if (product == products_.end()) {
            throw std::runtime_error("Product not found");
        }

        if (product->second.stock < quantity) {
            throw std::runtime_error(
                "Insufficient inventory"
            );
        }

        product->second.stock -= quantity;

        Reservation reservation{
            orderId,
            productId,
            quantity,
            ReservationState::Reserved
        };

        reservations_.emplace(orderId, reservation);

        broker_.publish(Event{
            identifiers_.next("EVENT"),
            "InventoryReserved",
            orderId,
            productId
        });

        return reservation;
    }

    bool release(const std::string& orderId) {
        std::lock_guard<std::mutex> guard(mutex_);

        auto reservation = reservations_.find(orderId);

        if (reservation == reservations_.end()) {
            return false;
        }

        if (
            reservation->second.state ==
            ReservationState::Released
        ) {
            return false;
        }

        auto product = products_.find(
            reservation->second.productId
        );

        if (product == products_.end()) {
            throw std::logic_error(
                "Reserved product missing"
            );
        }

        product->second.stock +=
            reservation->second.quantity;

        reservation->second.state =
            ReservationState::Released;

        broker_.publish(Event{
            identifiers_.next("EVENT"),
            "InventoryReleased",
            orderId,
            product->first
        });

        return true;
    }

    int stock(const std::string& productId) const {
        std::lock_guard<std::mutex> guard(mutex_);

        auto product = products_.find(productId);

        if (product == products_.end()) {
            throw std::runtime_error("Product not found");
        }

        return product->second.stock;
    }

    std::size_t reservationCount() const {
        std::lock_guard<std::mutex> guard(mutex_);
        return reservations_.size();
    }
};


// --------------------------------------------------
// Payment service
// --------------------------------------------------

class PaymentService {
private:
    std::unordered_map<std::string, Payment> payments_;
    std::unordered_map<std::string, std::string> paymentByOrder_;

    EventBroker& broker_;
    IdentifierGenerator& identifiers_;

    bool providerAvailable_ = true;

    mutable std::mutex mutex_;

public:
    PaymentService(
        EventBroker& broker,
        IdentifierGenerator& identifiers
    ) : broker_(broker), identifiers_(identifiers) {}

    void setProviderAvailable(bool available) {
        std::lock_guard<std::mutex> guard(mutex_);
        providerAvailable_ = available;
    }

    Payment charge(
        const std::string& orderId,
        std::int64_t amount
    ) {
        if (amount <= 0) {
            throw std::invalid_argument(
                "Payment must be positive"
            );
        }

        std::lock_guard<std::mutex> guard(mutex_);

        auto existing = paymentByOrder_.find(orderId);

        if (existing != paymentByOrder_.end()) {
            const auto& payment = payments_.at(existing->second);

            if (payment.amount != amount) {
                throw std::runtime_error(
                    "Idempotency conflict"
                );
            }

            return payment;
        }

        if (!providerAvailable_) {
            throw std::runtime_error(
                "Payment provider unavailable"
            );
        }

        Payment payment{
            identifiers_.next("PAYMENT"),
            orderId,
            amount,
            PaymentState::Completed
        };

        payments_.emplace(payment.id, payment);
        paymentByOrder_.emplace(orderId, payment.id);

        broker_.publish(Event{
            identifiers_.next("EVENT"),
            "PaymentCompleted",
            orderId,
            payment.id
        });

        return payment;
    }

    bool refund(const std::string& orderId) {
        std::lock_guard<std::mutex> guard(mutex_);

        auto index = paymentByOrder_.find(orderId);

        if (index == paymentByOrder_.end()) {
            return false;
        }

        Payment& payment = payments_.at(index->second);

        if (payment.state == PaymentState::Refunded) {
            return false;
        }

        if (payment.state != PaymentState::Completed) {
            throw std::runtime_error(
                "Payment cannot be refunded"
            );
        }

        if (!providerAvailable_) {
            throw std::runtime_error(
                "Refund provider unavailable"
            );
        }

        payment.state = PaymentState::Refunded;

        broker_.publish(Event{
            identifiers_.next("EVENT"),
            "PaymentRefunded",
            orderId,
            payment.id
        });

        return true;
    }

    std::size_t paymentCount() const {
        std::lock_guard<std::mutex> guard(mutex_);
        return payments_.size();
    }
};


// --------------------------------------------------
// Order service
// --------------------------------------------------

class OrderService {
private:
    std::unordered_map<std::string, Order> orders_;
    std::unordered_map<std::string, std::string> idempotency_;

    std::unordered_map<std::string, std::int64_t> prices_;

    InventoryService& inventory_;
    PaymentService& payment_;

    EventBroker& broker_;
    IdentifierGenerator& identifiers_;

    mutable std::mutex mutex_;

public:
    OrderService(
        InventoryService& inventory,
        PaymentService& payment,
        EventBroker& broker,
        IdentifierGenerator& identifiers
    ) : inventory_(inventory),
        payment_(payment),
        broker_(broker),
        identifiers_(identifiers) {

        prices_ = {
            {"LAPTOP", 75000},
            {"PHONE", 25000},
            {"TABLET", 35000}
        };
    }

    Order create(
        const std::string& customerId,
        const std::string& productId,
        int quantity,
        const std::string& idempotencyKey
    ) {
        validateText(customerId, "customerId");
        validateText(productId, "productId");
        validateText(idempotencyKey, "idempotencyKey");
        validateQuantity(quantity);

        std::lock_guard<std::mutex> guard(mutex_);

        auto existing = idempotency_.find(idempotencyKey);

        if (existing != idempotency_.end()) {
            const Order& previous = orders_.at(existing->second);

            if (
                previous.customerId != customerId ||
                previous.productId != productId ||
                previous.quantity != quantity
            ) {
                throw std::runtime_error(
                    "Idempotency key reused with different data"
                );
            }

            return previous;
        }

        auto price = prices_.find(productId);

        if (price == prices_.end()) {
            throw std::runtime_error("Unknown product");
        }

        Order order{
            identifiers_.next("ORDER"),
            customerId,
            productId,
            quantity,
            price->second * quantity,
            OrderState::Pending
        };

        orders_.emplace(order.id, order);
        idempotency_.emplace(idempotencyKey, order.id);

        broker_.publish(Event{
            identifiers_.next("EVENT"),
            "OrderCreated",
            order.id,
            customerId
        });

        return order;
    }

    Order process(const std::string& orderId) {
        Order snapshot;

        {
            std::lock_guard<std::mutex> guard(mutex_);

            auto iterator = orders_.find(orderId);

            if (iterator == orders_.end()) {
                throw std::runtime_error("Order not found");
            }

            if (iterator->second.state != OrderState::Pending) {
                return iterator->second;
            }

            snapshot = iterator->second;
        }

        bool reserved = false;

        try {
            inventory_.reserve(
                snapshot.id,
                snapshot.productId,
                snapshot.quantity
            );

            reserved = true;

            payment_.charge(
                snapshot.id,
                snapshot.amount
            );

            std::lock_guard<std::mutex> guard(mutex_);

            Order& order = orders_.at(orderId);
            order.state = OrderState::Confirmed;

            broker_.publish(Event{
                identifiers_.next("EVENT"),
                "OrderConfirmed",
                orderId,
                order.customerId
            });

            return order;

        } catch (const std::exception& error) {
            std::string compensationFailure;

            try {
                payment_.refund(orderId);
            } catch (const std::exception& compensationError) {
                compensationFailure = compensationError.what();
            }

            if (reserved) {
                try {
                    inventory_.release(orderId);
                } catch (const std::exception& compensationError) {
                    if (!compensationFailure.empty()) {
                        compensationFailure += "; ";
                    }

                    compensationFailure += compensationError.what();
                }
            }

            std::lock_guard<std::mutex> guard(mutex_);

            Order& order = orders_.at(orderId);
            order.state = OrderState::Cancelled;

            broker_.publish(Event{
                identifiers_.next("EVENT"),
                "OrderCancelled",
                orderId,
                compensationFailure.empty()
                    ? error.what()
                    : compensationFailure
            });

            if (!compensationFailure.empty()) {
                throw std::runtime_error(
                    "Compensation requires manual reconciliation: " +
                    compensationFailure
                );
            }

            return order;
        }
    }

    std::size_t orderCount() const {
        std::lock_guard<std::mutex> guard(mutex_);
        return orders_.size();
    }
};


// --------------------------------------------------
// Application
// --------------------------------------------------

class DistributedApplication {
private:
    IdentifierGenerator identifiers_;
    EventBroker broker_;

    InventoryService inventory_;
    PaymentService payment_;
    OrderService orders_;

public:
    DistributedApplication()
        : inventory_(broker_, identifiers_),
          payment_(broker_, identifiers_),
          orders_(
              inventory_,
              payment_,
              broker_,
              identifiers_
          ) {}

    void run() {
        std::cout << "DISTRIBUTED SYSTEM STARTED\n\n";

        Order first = orders_.create(
            "CUSTOMER-1001",
            "LAPTOP",
            2,
            "REQUEST-001"
        );

        Order duplicate = orders_.create(
            "CUSTOMER-1001",
            "LAPTOP",
            2,
            "REQUEST-001"
        );

        if (first.id != duplicate.id) {
            throw std::logic_error(
                "Idempotency verification failed"
            );
        }

        Order confirmed = orders_.process(first.id);

        std::cout << "ORDER ONE\n";
        std::cout << "ID: " << confirmed.id << "\n";
        std::cout << "STATE: "
                  << toString(confirmed.state) << "\n";
        std::cout << "AMOUNT: "
                  << confirmed.amount << "\n\n";

        // Force a payment failure after inventory reservation.
        payment_.setProviderAvailable(false);

        Order second = orders_.create(
            "CUSTOMER-1002",
            "PHONE",
            1,
            "REQUEST-002"
        );

        Order cancelled = orders_.process(second.id);

        std::cout << "ORDER TWO\n";
        std::cout << "ID: " << cancelled.id << "\n";
        std::cout << "STATE: "
                  << toString(cancelled.state) << "\n\n";

        payment_.setProviderAvailable(true);

        // A later transaction should remain independent.
        Order third = orders_.create(
            "CUSTOMER-1003",
            "TABLET",
            1,
            "REQUEST-003"
        );

        Order thirdResult = orders_.process(third.id);

        std::cout << "ORDER THREE\n";
        std::cout << "STATE: "
                  << toString(thirdResult.state) << "\n\n";

        std::cout << "SYSTEM METRICS\n";
        std::cout << "Orders: "
                  << orders_.orderCount() << "\n";
        std::cout << "Payments: "
                  << payment_.paymentCount() << "\n";
        std::cout << "Reservations: "
                  << inventory_.reservationCount() << "\n";

        std::cout << "Remaining laptop stock: "
                  << inventory_.stock("LAPTOP") << "\n";

        std::cout << "Remaining phone stock: "
                  << inventory_.stock("PHONE") << "\n";

        std::cout << "Remaining tablet stock: "
                  << inventory_.stock("TABLET") << "\n";

        std::cout << "Pending events: "
                  << broker_.queuedCount() << "\n";

        std::cout << "Consumed events: "
                  << broker_.consume([](const Event& event) {
                      std::cout << "EVENT "
                                << event.type
                                << " "
                                << event.aggregateId
                                << "\n";
                  }) << "\n";

        std::cout << "Dead letters: "
                  << broker_.deadLetterCount() << "\n";

        std::cout << "\nEXECUTION COMPLETED\n";
    }
};

} // namespace distributed


int main() {
    try {
        distributed::DistributedApplication application;
        application.run();

        return 0;
    } catch (const std::exception& error) {
        std::cerr << "APPLICATION ERROR: "
                  << error.what() << "\n";

        return 1;
    }
}
