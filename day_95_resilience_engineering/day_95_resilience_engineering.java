import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;

/*
 * Resilience Engineering
 *
 * Enterprise-oriented resilience management system.
 *
 * Java 17
 * No third-party dependencies.
 *
 * Features:
 * - Typed retry policies
 * - Timeout enforcement
 * - Circuit breaker state transitions
 * - Half-open recovery probes
 * - Failure classification
 * - Idempotent operations
 * - Metrics and structured execution results
 */

public class ResilienceEngineering {

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }

    enum FailureCategory {
        TIMEOUT,
        TRANSIENT,
        PERMANENT
    }

    static class ServiceException extends Exception {
        private final FailureCategory category;

        ServiceException(
                String message,
                FailureCategory category) {
            super(message);
            this.category = category;
        }

        FailureCategory category() {
            return category;
        }
    }

    record RetryPolicy(
            int maxAttempts,
            Duration initialDelay,
            Duration maxDelay,
            double multiplier,
            double jitter,
            Duration timeout) {

        RetryPolicy {
            Objects.requireNonNull(initialDelay);
            Objects.requireNonNull(maxDelay);
            Objects.requireNonNull(timeout);

            if (maxAttempts < 1
                    || initialDelay.isNegative()
                    || maxDelay.isNegative()
                    || timeout.isZero()
                    || timeout.isNegative()
                    || multiplier < 1.0
                    || jitter < 0.0
                    || jitter > 1.0) {
                throw new IllegalArgumentException(
                        "Invalid retry policy");
            }
        }

        Duration delay(int attempt) {
            double exponential = initialDelay.toMillis()
                    * Math.pow(multiplier, attempt - 1);

            double bounded = Math.min(
                    exponential,
                    maxDelay.toMillis());

            double randomFactor =
                    1.0 + (Math.random() * 2.0 - 1.0) * jitter;

            long milliseconds = Math.max(
                    0,
                    (long) (bounded * randomFactor));

            return Duration.ofMillis(milliseconds);
        }
    }

    record ExecutionResult<T>(
            boolean success,
            T value,
            String error,
            int attempts,
            Duration elapsed,
            String requestId) {
    }

    record CircuitSnapshot(
            CircuitState state,
            int failures,
            int activeProbes,
            Instant openedAt) {
    }

    /*
     * All state transitions are synchronized.
     * The half-open state limits concurrent recovery probes.
     */
    static final class CircuitBreaker {

        private final int failureThreshold;
        private final Duration recoveryTimeout;
        private final int halfOpenMaxCalls;

        private CircuitState state = CircuitState.CLOSED;
        private int failures;
        private int activeProbes;
        private Instant openedAt;

        CircuitBreaker(
                int failureThreshold,
                Duration recoveryTimeout,
                int halfOpenMaxCalls) {

            if (failureThreshold < 1
                    || recoveryTimeout.isNegative()
                    || halfOpenMaxCalls < 1) {
                throw new IllegalArgumentException(
                        "Invalid circuit configuration");
            }

            this.failureThreshold = failureThreshold;
            this.recoveryTimeout = recoveryTimeout;
            this.halfOpenMaxCalls = halfOpenMaxCalls;
        }

        synchronized boolean acquirePermit() {
            if (state == CircuitState.CLOSED) {
                return true;
            }

            if (state == CircuitState.OPEN) {
                if (Duration.between(
                        openedAt,
                        Instant.now()
                ).compareTo(recoveryTimeout) < 0) {
                    return false;
                }

                state = CircuitState.HALF_OPEN;
                activeProbes = 0;
            }

            if (state == CircuitState.HALF_OPEN) {
                if (activeProbes >= halfOpenMaxCalls) {
                    return false;
                }

                activeProbes++;
                return true;
            }

            return false;
        }

        synchronized void recordSuccess() {
            failures = 0;
            activeProbes = 0;
            openedAt = null;
            state = CircuitState.CLOSED;
        }

        synchronized void recordFailure() {
            if (state == CircuitState.HALF_OPEN) {
                openCircuit();
                return;
            }

            failures++;

            if (failures >= failureThreshold) {
                openCircuit();
            }
        }

        private void openCircuit() {
            state = CircuitState.OPEN;
            openedAt = Instant.now();
            activeProbes = 0;
        }

        synchronized CircuitSnapshot snapshot() {
            return new CircuitSnapshot(
                    state,
                    failures,
                    activeProbes,
                    openedAt);
        }
    }

    /*
     * The executor uses a dedicated daemon worker for each attempt.
     * A timed-out Future is cancelled. Operations must still honor
     * interruption or their own transport-level cancellation.
     */
    static final class ResilienceExecutor {

        private final RetryPolicy policy;
        private final CircuitBreaker breaker;

        private final AtomicInteger totalRequests =
                new AtomicInteger();

        private final AtomicInteger successes =
                new AtomicInteger();

        private final AtomicInteger failures =
                new AtomicInteger();

        private final AtomicInteger retries =
                new AtomicInteger();

        private final AtomicInteger timeouts =
                new AtomicInteger();

        ResilienceExecutor(
                RetryPolicy policy,
                CircuitBreaker breaker) {

            this.policy = Objects.requireNonNull(policy);
            this.breaker = Objects.requireNonNull(breaker);
        }

        <T> ExecutionResult<T> execute(Callable<T> operation) {
            Objects.requireNonNull(operation);

            String requestId = UUID.randomUUID().toString();
            Instant started = Instant.now();

            totalRequests.incrementAndGet();

            if (!breaker.acquirePermit()) {
                failures.incrementAndGet();

                return new ExecutionResult<>(
                        false,
                        null,
                        "Circuit is OPEN or probe capacity exhausted",
                        0,
                        Duration.between(started, Instant.now()),
                        requestId);
            }

            int attempts = 0;

            for (int attempt = 1;
                    attempt <= policy.maxAttempts();
                    attempt++) {

                attempts++;

                Thread worker = Thread.ofPlatform()
                        .daemon()
                        .unstarted(() -> {
                            try {
                                operation.call();
                            } catch (Exception ignored) {
                                // Result is collected by FutureTask below.
                            }
                        });

                java.util.concurrent.FutureTask<T> task =
                        new java.util.concurrent.FutureTask<>(operation);

                Thread executionThread =
                        Thread.ofPlatform()
                                .daemon()
                                .unstarted(task);

                executionThread.start();

                try {
                    T value = task.get(
                            policy.timeout().toMillis(),
                            java.util.concurrent.TimeUnit.MILLISECONDS);

                    breaker.recordSuccess();
                    successes.incrementAndGet();

                    return new ExecutionResult<>(
                            true,
                            value,
                            null,
                            attempts,
                            Duration.between(started, Instant.now()),
                            requestId);

                } catch (java.util.concurrent.TimeoutException ex) {
                    task.cancel(true);
                    executionThread.interrupt();
                    timeouts.incrementAndGet();

                    ServiceException failure =
                            new ServiceException(
                                    "Operation timed out",
                                    FailureCategory.TIMEOUT);

                    breaker.recordFailure();

                    if (shouldStop(attempt)) {
                        return failed(
                                failure,
                                attempts,
                                started,
                                requestId);
                    }

                } catch (java.util.concurrent.ExecutionException ex) {
                    Throwable cause = ex.getCause();

                    if (cause instanceof ServiceException serviceException) {
                        if (serviceException.category()
                                == FailureCategory.PERMANENT) {
                            return failed(
                                    serviceException,
                                    attempts,
                                    started,
                                    requestId);
                        }

                        breaker.recordFailure();

                        if (shouldStop(attempt)) {
                            return failed(
                                    serviceException,
                                    attempts,
                                    started,
                                    requestId);
                        }
                    } else {
                        return failed(
                                new ServiceException(
                                        "Unexpected execution failure: "
                                                + cause.getMessage(),
                                        FailureCategory.PERMANENT),
                                attempts,
                                started,
                                requestId);
                    }

                } catch (InterruptedException ex) {
                    task.cancel(true);
                    Thread.currentThread().interrupt();

                    return failed(
                            new ServiceException(
                                    "Execution interrupted",
                                    FailureCategory.PERMANENT),
                            attempts,
                            started,
                            requestId);
                }

                if (attempt < policy.maxAttempts()) {
                    retries.incrementAndGet();

                    try {
                        Thread.sleep(
                                policy.delay(attempt).toMillis());
                    } catch (InterruptedException ex) {
                        Thread.currentThread().interrupt();

                        return failed(
                                new ServiceException(
                                        "Retry delay interrupted",
                                        FailureCategory.PERMANENT),
                                attempts,
                                started,
                                requestId);
                    }
                }
            }

            return failed(
                    new ServiceException(
                            "Retry limit exhausted",
                            FailureCategory.TRANSIENT),
                    attempts,
                    started,
                    requestId);
        }

        private boolean shouldStop(int attempt) {
            return attempt >= policy.maxAttempts()
                    || breaker.snapshot().state() == CircuitState.OPEN;
        }

        private <T> ExecutionResult<T> failed(
                Exception exception,
                int attempts,
                Instant started,
                String requestId) {

            failures.incrementAndGet();

            return new ExecutionResult<>(
                    false,
                    null,
                    exception.getMessage(),
                    attempts,
                    Duration.between(started, Instant.now()),
                    requestId);
        }

        Map<String, Integer> metrics() {
            Map<String, Integer> result = new HashMap<>();

            result.put("requests", totalRequests.get());
            result.put("successes", successes.get());
            result.put("failures", failures.get());
            result.put("retries", retries.get());
            result.put("timeouts", timeouts.get());

            return Collections.unmodifiableMap(result);
        }
    }

    /*
     * Thread-safe idempotency store.
     * Concurrent duplicate submissions with the same key are
     * serialized through computeIfAbsent.
     */
    static final class IdempotencyStore<T> {

        private final ConcurrentHashMap<String, T> completed =
                new ConcurrentHashMap<>();

        T execute(String key, Callable<T> operation) throws Exception {
            if (key == null || key.isBlank()) {
                throw new IllegalArgumentException(
                        "Idempotency key required");
            }

            T existing = completed.get(key);

            if (existing != null) {
                return existing;
            }

            synchronized (completed) {
                existing = completed.get(key);

                if (existing != null) {
                    return existing;
                }

                T result = operation.call();

                completed.put(key, result);

                return result;
            }
        }
    }

    static final class PaymentService {

        private final AtomicInteger temporaryFailures =
                new AtomicInteger(2);

        private final IdempotencyStore<String> store =
                new IdempotencyStore<>();

        String charge(String key, double amount) throws Exception {
            if (amount <= 0) {
                throw new ServiceException(
                        "Invalid payment amount",
                        FailureCategory.PERMANENT);
            }

            return store.execute(key, () -> {
                if (temporaryFailures.getAndUpdate(
                        current -> Math.max(0, current - 1)) > 0) {
                    throw new ServiceException(
                            "Payment provider temporarily unavailable",
                            FailureCategory.TRANSIENT);
                }

                return "PAYMENT-COMPLETED-" + key;
            });
        }
    }

    private static void printResult(ExecutionResult<?> result) {
        System.out.println("Success: " + result.success());
        System.out.println("Request ID: " + result.requestId());
        System.out.println("Attempts: " + result.attempts());
        System.out.println("Value: " + result.value());
        System.out.println("Error: " + result.error());
        System.out.println("Elapsed: " + result.elapsed().toMillis()
                + " ms");
    }

    public static void main(String[] args) {
        RetryPolicy policy = new RetryPolicy(
                4,
                Duration.ofMillis(50),
                Duration.ofMillis(500),
                2.0,
                0.1,
                Duration.ofSeconds(2));

        CircuitBreaker breaker = new CircuitBreaker(
                5,
                Duration.ofSeconds(3),
                1);

        ResilienceExecutor executor =
                new ResilienceExecutor(policy, breaker);

        PaymentService paymentService = new PaymentService();

        System.out.println("RESILIENCE ENGINEERING");
        System.out.println("======================");

        ExecutionResult<String> payment = executor.execute(
                () -> paymentService.charge(
                        "ORDER-2026-001",
                        2500.00));

        System.out.println("\nPayment execution:");
        printResult(payment);

        ExecutionResult<String> duplicate = executor.execute(
                () -> paymentService.charge(
                        "ORDER-2026-001",
                        2500.00));

        System.out.println("\nIdempotent duplicate:");
        printResult(duplicate);

        ExecutionResult<String> invalid = executor.execute(
                () -> paymentService.charge(
                        "ORDER-INVALID",
                        -100));

        System.out.println("\nPermanent failure:");
        printResult(invalid);

        System.out.println("\nCircuit snapshot:");
        System.out.println(breaker.snapshot());

        System.out.println("\nExecution metrics:");
        System.out.println(executor.metrics());
    }
}
