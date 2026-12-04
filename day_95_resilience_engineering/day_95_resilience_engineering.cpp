#include <algorithm>
#include <chrono>
#include <cmath>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <random>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

/*
 * Resilience Engineering
 * C++17 repository-independent service reliability engine.
 *
 * Implements:
 * - Bounded request timeouts
 * - Exponential retry delays
 * - Transient and permanent failure classification
 * - Circuit breaker state transitions
 * - Half-open recovery probes
 * - Idempotency-key protection
 * - Merge-free request eligibility evaluation
 */

using Clock = std::chrono::steady_clock;
using Milliseconds = std::chrono::milliseconds;

enum class FailureType {
    NONE,
    TIMEOUT,
    TRANSIENT,
    PERMANENT
};

enum class CircuitState {
    CLOSED,
    OPEN,
    HALF_OPEN
};

struct RetryPolicy {
    int maxAttempts = 3;
    int initialDelayMs = 50;
    int maxDelayMs = 1000;
    double multiplier = 2.0;
    double jitter = 0.1;
    int timeoutMs = 1000;

    void validate() const {
        if (maxAttempts < 1)
            throw std::invalid_argument("Invalid maximum attempts");

        if (initialDelayMs < 0 || maxDelayMs < 0)
            throw std::invalid_argument("Negative retry delay");

        if (multiplier < 1.0)
            throw std::invalid_argument("Invalid multiplier");

        if (jitter < 0.0 || jitter > 1.0)
            throw std::invalid_argument("Invalid jitter");

        if (timeoutMs <= 0)
            throw std::invalid_argument("Invalid timeout");
    }
};

struct OperationResult {
    bool success = false;
    std::string value;
    std::string error;
    FailureType failure = FailureType::NONE;
    int simulatedDurationMs = 0;
};

struct RequestResult {
    bool success = false;
    int attempts = 0;
    std::string value;
    std::string error;
    double elapsedMs = 0.0;
};

class CircuitBreaker {
private:
    int threshold_;
    int recoveryTimeoutMs_;
    int halfOpenMaxCalls_;

    int failures_ = 0;
    int probes_ = 0;

    CircuitState state_ = CircuitState::CLOSED;
    Clock::time_point openedAt_{};

public:
    CircuitBreaker(
        int threshold,
        int recoveryTimeoutMs,
        int halfOpenMaxCalls = 1
    )
        : threshold_(threshold),
          recoveryTimeoutMs_(recoveryTimeoutMs),
          halfOpenMaxCalls_(halfOpenMaxCalls) {

        if (threshold < 1 || recoveryTimeoutMs < 0 ||
            halfOpenMaxCalls < 1) {
            throw std::invalid_argument(
                "Invalid circuit breaker configuration"
            );
        }
    }

    bool acquirePermit() {
        if (state_ == CircuitState::CLOSED)
            return true;

        if (state_ == CircuitState::OPEN) {
            auto elapsed = std::chrono::duration_cast<Milliseconds>(
                Clock::now() - openedAt_
            ).count();

            if (elapsed < recoveryTimeoutMs_)
                return false;

            state_ = CircuitState::HALF_OPEN;
            probes_ = 0;
            std::cout << "Circuit transition: OPEN -> HALF_OPEN\n";
        }

        if (state_ == CircuitState::HALF_OPEN) {
            if (probes_ >= halfOpenMaxCalls_)
                return false;

            ++probes_;
            return true;
        }

        return false;
    }

    void recordSuccess() {
        failures_ = 0;
        probes_ = 0;
        state_ = CircuitState::CLOSED;

        std::cout << "Circuit transition: -> CLOSED\n";
    }

    void recordFailure() {
        if (state_ == CircuitState::HALF_OPEN) {
            open();
            return;
        }

        ++failures_;

        if (failures_ >= threshold_)
            open();
    }

    void open() {
        state_ = CircuitState::OPEN;
        openedAt_ = Clock::now();
        probes_ = 0;

        std::cout << "Circuit transition: -> OPEN\n";
    }

    CircuitState state() const {
        return state_;
    }

    int failures() const {
        return failures_;
    }

    std::string stateName() const {
        switch (state_) {
            case CircuitState::CLOSED:
                return "CLOSED";
            case CircuitState::OPEN:
                return "OPEN";
            case CircuitState::HALF_OPEN:
                return "HALF_OPEN";
        }

        return "UNKNOWN";
    }
};

class IdempotencyRegistry {
private:
    std::map<std::string, std::string> completed_;

public:
    std::optional<std::string> find(
        const std::string& key
    ) const {
        auto it = completed_.find(key);

        if (it == completed_.end())
            return std::nullopt;

        return it->second;
    }

    void store(
        const std::string& key,
        const std::string& result
    ) {
        if (key.empty())
            throw std::invalid_argument("Empty idempotency key");

        completed_.emplace(key, result);
    }
};

class ResilienceEngine {
private:
    RetryPolicy policy_;
    CircuitBreaker& breaker_;
    std::mt19937 generator_;
    IdempotencyRegistry& registry_;

    int calculateDelay(int attempt) {
        double base = std::min(
            policy_.initialDelayMs *
                std::pow(policy_.multiplier, attempt - 1),
            static_cast<double>(policy_.maxDelayMs)
        );

        std::uniform_real_distribution<double> distribution(
            -policy_.jitter,
            policy_.jitter
        );

        double delay = base * (1.0 + distribution(generator_));

        return static_cast<int>(std::max(0.0, delay));
    }

public:
    ResilienceEngine(
        RetryPolicy policy,
        CircuitBreaker& breaker,
        IdempotencyRegistry& registry
    )
        : policy_(std::move(policy)),
          breaker_(breaker),
          generator_(std::random_device{}()),
          registry_(registry) {

        policy_.validate();
    }

    RequestResult execute(
        const std::string& idempotencyKey,
        const std::vector<OperationResult>& responses
    ) {
        auto started = Clock::now();

        if (idempotencyKey.empty())
            throw std::invalid_argument("Idempotency key required");

        auto existing = registry_.find(idempotencyKey);

        if (existing) {
            return {
                true,
                0,
                *existing,
                "Previously completed request",
                0.0
            };
        }

        if (!breaker_.acquirePermit()) {
            return {
                false,
                0,
                "",
                "Circuit is OPEN or probe capacity is exhausted",
                0.0
            };
        }

        int attempts = 0;

        for (const auto& response : responses) {
            if (attempts >= policy_.maxAttempts)
                break;

            ++attempts;

            if (response.simulatedDurationMs < 0) {
                return {
                    false,
                    attempts,
                    "",
                    "Invalid operation duration",
                    0.0
                };
            }

            std::cout
                << "Attempt " << attempts
                << ", simulated duration "
                << response.simulatedDurationMs
                << " ms\n";

            bool timedOut =
                response.simulatedDurationMs > policy_.timeoutMs;

            if (response.success && !timedOut) {
                registry_.store(
                    idempotencyKey,
                    response.value
                );

                breaker_.recordSuccess();

                auto elapsed =
                    std::chrono::duration<double, std::milli>(
                        Clock::now() - started
                    ).count();

                return {
                    true,
                    attempts,
                    response.value,
                    "",
                    elapsed
                };
            }

            FailureType failure = timedOut
                ? FailureType::TIMEOUT
                : response.failure;

            if (failure == FailureType::PERMANENT) {
                auto elapsed =
                    std::chrono::duration<double, std::milli>(
                        Clock::now() - started
                    ).count();

                return {
                    false,
                    attempts,
                    "",
                    "Permanent failure: retry prohibited",
                    elapsed
                };
            }

            if (failure == FailureType::NONE) {
                auto elapsed =
                    std::chrono::duration<double, std::milli>(
                        Clock::now() - started
                    ).count();

                return {
                    false,
                    attempts,
                    "",
                    "Unclassified failure",
                    elapsed
                };
            }

            breaker_.recordFailure();

            if (breaker_.state() == CircuitState::OPEN) {
                break;
            }

            if (attempts < policy_.maxAttempts) {
                int delay = calculateDelay(attempts);

                std::cout
                    << "Retry scheduled after "
                    << delay << " ms\n";
            }
        }

        auto elapsed =
            std::chrono::duration<double, std::milli>(
                Clock::now() - started
            ).count();

        return {
            false,
            attempts,
            "",
            "Retry attempts exhausted or circuit opened",
            elapsed
        };
    }
};

void printResult(const RequestResult& result) {
    std::cout << "\nRequest result\n";
    std::cout << "Success: "
              << std::boolalpha << result.success << "\n";
    std::cout << "Attempts: " << result.attempts << "\n";
    std::cout << "Value: " << result.value << "\n";
    std::cout << "Error: " << result.error << "\n";
    std::cout << "Elapsed: "
              << std::fixed << std::setprecision(2)
              << result.elapsedMs << " ms\n";
}

int main() {
    try {
        RetryPolicy policy;
        policy.maxAttempts = 4;
        policy.initialDelayMs = 50;
        policy.maxDelayMs = 500;
        policy.multiplier = 2.0;
        policy.jitter = 0.1;
        policy.timeoutMs = 1000;

        CircuitBreaker breaker(5, 2000, 1);
        IdempotencyRegistry registry;

        ResilienceEngine engine(
            policy,
            breaker,
            registry
        );

        std::cout
            << "RESILIENCE ENGINEERING\n"
            << "======================\n";

        std::vector<OperationResult> responses = {
            {
                false, "", "Temporary network failure",
                FailureType::TRANSIENT, 100
            },
            {
                false, "", "Service unavailable",
                FailureType::TRANSIENT, 200
            },
            {
                true, "TRANSACTION-9001", "",
                FailureType::NONE, 150
            }
        };

        auto result = engine.execute(
            "ORDER-9001",
            responses
        );

        printResult(result);

        std::cout << "\nIdempotency verification\n";

        auto duplicate = engine.execute(
            "ORDER-9001",
            responses
        );

        printResult(duplicate);

        std::cout << "\nPermanent failure scenario\n";

        auto permanent = engine.execute(
            "ORDER-9002",
            {
                {
                    false, "", "Invalid account",
                    FailureType::PERMANENT, 50
                }
            }
        );

        printResult(permanent);

        std::cout << "\nCircuit state: "
                  << breaker.stateName() << "\n";

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "Fatal error: "
            << error.what() << "\n";

        return 1;
    }
}
