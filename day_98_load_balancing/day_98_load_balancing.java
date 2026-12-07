import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.LongAdder;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * Enterprise Load Balancing and Failover Management.
 *
 * Java 17 implementation.
 *
 * Includes:
 * - Domain-driven backend modeling
 * - Strategy-based load balancing
 * - Round Robin
 * - Weighted Round Robin
 * - Least Connections
 * - Active health monitoring
 * - Recovery thresholds
 * - Failover
 * - Asynchronous request execution
 * - Operational metrics
 * - Immutable request and response records
 */
public class LoadBalancerEnterprise {

    private static final Logger LOGGER =
            Logger.getLogger(LoadBalancerEnterprise.class.getName());

    enum HealthStatus {
        HEALTHY,
        UNHEALTHY,
        RECOVERING,
        DISABLED
    }

    enum AlgorithmType {
        ROUND_ROBIN,
        WEIGHTED_ROUND_ROBIN,
        LEAST_CONNECTIONS
    }

    enum HttpMethod {
        GET,
        HEAD,
        OPTIONS,
        POST,
        PUT,
        DELETE;

        public boolean isRetrySafe() {
            return this == GET ||
                    this == HEAD ||
                    this == OPTIONS;
        }
    }

    record Request(
            String id,
            String path,
            HttpMethod method,
            String clientId
    ) {
        public Request {
            if (id == null || id.isBlank()) {
                throw new IllegalArgumentException(
                        "Request ID is required"
                );
            }

            if (path == null || !path.startsWith("/")) {
                throw new IllegalArgumentException(
                        "Invalid request path"
                );
            }

            Objects.requireNonNull(method);
            Objects.requireNonNull(clientId);
        }
    }

    record Response(
            String requestId,
            String backendId,
            int statusCode,
            String message
    ) {}

    record HealthEvent(
            String backendId,
            HealthStatus previous,
            HealthStatus current,
            Instant timestamp
    ) {}

    static class LoadBalancerException extends RuntimeException {
        LoadBalancerException(String message) {
            super(message);
        }
    }

    static class BackendUnavailableException
            extends LoadBalancerException {

        BackendUnavailableException(String message) {
            super(message);
        }
    }

    static class NoBackendAvailableException
            extends LoadBalancerException {

        NoBackendAvailableException(String message) {
            super(message);
        }
    }

    /**
     * Backend state is mutable and synchronized.
     * Configuration fields are immutable.
     */
    static final class Backend {

        private final String id;
        private final String host;
        private final int port;
        private final int weight;
        private final int maxConnections;
        private final long processingDelayMs;

        private HealthStatus status = HealthStatus.HEALTHY;

        private int activeConnections;
        private int consecutiveFailures;
        private int consecutiveSuccesses;

        private long totalRequests;
        private long totalFailures;

        private volatile boolean available = true;

        Backend(
                String id,
                String host,
                int port,
                int weight,
                int maxConnections,
                long processingDelayMs
        ) {
            if (id == null || id.isBlank() ||
                    host == null || host.isBlank()) {
                throw new IllegalArgumentException(
                        "Backend identity is required"
                );
            }

            if (port < 1 || port > 65535 ||
                    weight <= 0 ||
                    maxConnections <= 0 ||
                    processingDelayMs < 0) {
                throw new IllegalArgumentException(
                        "Invalid backend configuration"
                );
            }

            this.id = id;
            this.host = host;
            this.port = port;
            this.weight = weight;
            this.maxConnections = maxConnections;
            this.processingDelayMs = processingDelayMs;
        }

        synchronized boolean isEligible() {
            return status == HealthStatus.HEALTHY &&
                    activeConnections < maxConnections;
        }

        synchronized int activeConnections() {
            return activeConnections;
        }

        synchronized HealthStatus status() {
            return status;
        }

        synchronized void acquire() {
            if (!isEligible()) {
                throw new BackendUnavailableException(
                        "Backend is not eligible: " + id
                );
            }

            activeConnections++;
            totalRequests++;
        }

        synchronized void release() {
            if (activeConnections <= 0) {
                throw new IllegalStateException(
                        "Connection counter underflow"
                );
            }

            activeConnections--;
        }

        synchronized void recordSuccess() {
            consecutiveFailures = 0;
            consecutiveSuccesses++;
        }

        synchronized void recordFailure() {
            totalFailures++;
            consecutiveFailures++;
            consecutiveSuccesses = 0;
        }

        synchronized void updateHealth(
                boolean healthy,
                int failureThreshold,
                int recoveryThreshold
        ) {
            if (status == HealthStatus.DISABLED) {
                return;
            }

            if (healthy) {
                consecutiveFailures = 0;
                consecutiveSuccesses++;

                if (status != HealthStatus.HEALTHY) {
                    if (consecutiveSuccesses >= recoveryThreshold) {
                        status = HealthStatus.HEALTHY;
                        consecutiveSuccesses = 0;
                    } else {
                        status = HealthStatus.RECOVERING;
                    }
                }
            } else {
                consecutiveSuccesses = 0;
                consecutiveFailures++;

                if (consecutiveFailures >= failureThreshold) {
                    status = HealthStatus.UNHEALTHY;
                }
            }
        }

        synchronized long totalRequests() {
            return totalRequests;
        }

        synchronized long totalFailures() {
            return totalFailures;
        }

        synchronized String report() {
            return String.format(
                    "%-13s %-12s %-8d %-8d %-8d %-8d",
                    id,
                    status,
                    weight,
                    activeConnections,
                    totalRequests,
                    totalFailures
            );
        }

        void setAvailable(boolean value) {
            available = value;
        }

        boolean probe() {
            return available;
        }

        Response process(Request request) {
            if (!available) {
                throw new BackendUnavailableException(
                        "Backend unavailable: " + id
                );
            }

            try {
                TimeUnit.MILLISECONDS.sleep(processingDelayMs);
            } catch (InterruptedException exception) {
                Thread.currentThread().interrupt();

                throw new BackendUnavailableException(
                        "Request interrupted"
                );
            }

            return new Response(
                    request.id(),
                    id,
                    200,
                    "Request processed"
            );
        }

        String id() {
            return id;
        }

        int weight() {
            return weight;
        }

        String endpoint() {
            return host + ":" + port;
        }
    }

    interface SelectionStrategy {
        Backend select(
                List<Backend> eligible,
                Request request
        );
    }

    /**
     * Round Robin distributes successive requests across
     * the currently eligible backend list.
     */
    static final class RoundRobinStrategy
            implements SelectionStrategy {

        private final AtomicInteger counter =
                new AtomicInteger();

        @Override
        public Backend select(
                List<Backend> eligible,
                Request request
        ) {
            if (eligible.isEmpty()) {
                throw new NoBackendAvailableException(
                        "No eligible backend"
                );
            }

            int index = Math.floorMod(
                    counter.getAndIncrement(),
                    eligible.size()
            );

            return eligible.get(index);
        }
    }

    /**
     * Smooth Weighted Round Robin.
     */
    static final class WeightedRoundRobinStrategy
            implements SelectionStrategy {

        private final Map<String, Integer> currentWeights =
                new HashMap<>();

        @Override
        public synchronized Backend select(
                List<Backend> eligible,
                Request request
        ) {
            if (eligible.isEmpty()) {
                throw new NoBackendAvailableException(
                        "No eligible backend"
                );
            }

            int totalWeight = 0;
            Backend selected = null;
            int highest = Integer.MIN_VALUE;

            for (Backend backend : eligible) {
                totalWeight += backend.weight();

                int current =
                        currentWeights.getOrDefault(backend.id(), 0)
                                + backend.weight();

                currentWeights.put(backend.id(), current);

                if (current > highest) {
                    highest = current;
                    selected = backend;
                }
            }

            currentWeights.put(
                    selected.id(),
                    currentWeights.get(selected.id()) - totalWeight
            );

            return selected;
        }
    }

    static final class LeastConnectionsStrategy
            implements SelectionStrategy {

        @Override
        public Backend select(
                List<Backend> eligible,
                Request request
        ) {
            return eligible.stream()
                    .min(
                            Comparator
                                    .comparingDouble(
                                            backend ->
                                                    (double) backend.activeConnections()
                                                            / backend.weight()
                                    )
                                    .thenComparing(Backend::id)
                    )
                    .orElseThrow(() ->
                            new NoBackendAvailableException(
                                    "No eligible backend"
                            )
                    );
        }
    }

    static final class HealthMonitor {

        private final int failureThreshold;
        private final int recoveryThreshold;

        HealthMonitor(int failures, int recoveries) {
            if (failures <= 0 || recoveries <= 0) {
                throw new IllegalArgumentException(
                        "Thresholds must be positive"
                );
            }

            this.failureThreshold = failures;
            this.recoveryThreshold = recoveries;
        }

        HealthEvent check(Backend backend) {
            HealthStatus previous = backend.status();

            backend.updateHealth(
                    backend.probe(),
                    failureThreshold,
                    recoveryThreshold
            );

            HealthStatus current = backend.status();

            HealthEvent event = new HealthEvent(
                    backend.id(),
                    previous,
                    current,
                    Instant.now()
            );

            if (previous != current) {
                LOGGER.info(
                        () -> "Backend state changed: " + event
                );
            }

            return event;
        }
    }

    static final class OperationalMetrics {

        private final LongAdder totalRequests = new LongAdder();
        private final LongAdder successfulRequests = new LongAdder();
        private final LongAdder failedRequests = new LongAdder();
        private final LongAdder failoverAttempts = new LongAdder();
        private final LongAdder failoverSuccesses = new LongAdder();
        private final LongAdder totalLatencyNanos = new LongAdder();

        void requestStarted() {
            totalRequests.increment();
        }

        void success(long elapsedNanos, boolean failover) {
            successfulRequests.increment();
            totalLatencyNanos.add(elapsedNanos);

            if (failover) {
                failoverSuccesses.increment();
            }
        }

        void failure() {
            failedRequests.increment();
        }

        void failover() {
            failoverAttempts.increment();
        }

        String report() {
            long total = totalRequests.sum();
            long successful = successfulRequests.sum();

            double successRate = total == 0
                    ? 0
                    : 100.0 * successful / total;

            double averageMs = successful == 0
                    ? 0
                    : totalLatencyNanos.sum() /
                    (double) successful / 1_000_000.0;

            return """
                    OPERATIONAL METRICS
                    Total requests: %d
                    Successful requests: %d
                    Failed requests: %d
                    Failover attempts: %d
                    Failover successes: %d
                    Success rate: %.2f%%
                    Average latency: %.3f ms
                    """.formatted(
                    total,
                    successful,
                    failedRequests.sum(),
                    failoverAttempts.sum(),
                    failoverSuccesses.sum(),
                    successRate,
                    averageMs
            );
        }
    }

    static final class Repository {

        private final Map<String, Backend> backends =
                new ConcurrentHashMap<>();

        void register(Backend backend) {
            Objects.requireNonNull(backend);

            if (backends.putIfAbsent(
                    backend.id(),
                    backend
            ) != null) {
                throw new IllegalArgumentException(
                        "Duplicate backend: " + backend.id()
                );
            }
        }

        List<Backend> findEligible() {
            return backends.values()
                    .stream()
                    .filter(Backend::isEligible)
                    .sorted(Comparator.comparing(Backend::id))
                    .toList();
        }

        List<Backend> findAll() {
            return new ArrayList<>(backends.values());
        }

        Backend findById(String id) {
            Backend backend = backends.get(id);

            if (backend == null) {
                throw new IllegalArgumentException(
                        "Unknown backend: " + id
                );
            }

            return backend;
        }
    }

    static final class LoadBalancingService
            implements AutoCloseable {

        private final Repository repository;
        private final SelectionStrategy strategy;
        private final HealthMonitor monitor;
        private final OperationalMetrics metrics;

        private final ExecutorService executor;

        private final int maxFailoverAttempts;

        LoadBalancingService(
                Repository repository,
                SelectionStrategy strategy,
                HealthMonitor monitor,
                int maxFailoverAttempts
        ) {
            if (maxFailoverAttempts < 0) {
                throw new IllegalArgumentException(
                        "Invalid failover limit"
                );
            }

            this.repository = repository;
            this.strategy = strategy;
            this.monitor = monitor;
            this.maxFailoverAttempts = maxFailoverAttempts;

            this.metrics = new OperationalMetrics();

            this.executor = Executors.newFixedThreadPool(
                    Math.max(
                            2,
                            Runtime.getRuntime().availableProcessors()
                    )
            );
        }

        void runHealthChecks() {
            repository.findAll().forEach(monitor::check);
        }

        CompletableFuture<Response> dispatch(Request request) {
            Objects.requireNonNull(request);
            metrics.requestStarted();

            return CompletableFuture.supplyAsync(
                    () -> executeWithFailover(request),
                    executor
            );
        }

        private Response executeWithFailover(Request request) {
            long started = System.nanoTime();

            Set<String> attempted = new HashSet<>();

            int maxAttempts = request.method().isRetrySafe()
                    ? 1 + maxFailoverAttempts
                    : 1;

            try {
                for (int attempt = 0; attempt < maxAttempts; attempt++) {
                    List<Backend> eligible =
                            repository.findEligible()
                                    .stream()
                                    .filter(
                                            backend ->
                                                    !attempted.contains(backend.id())
                                    )
                                    .toList();

                    if (eligible.isEmpty()) {
                        break;
                    }

                    Backend backend = strategy.select(
                            eligible,
                            request
                    );

                    attempted.add(backend.id());

                    if (attempt > 0) {
                        metrics.failover();
                    }

                    backend.acquire();

                    try {
                        Response response = backend.process(request);
                        backend.recordSuccess();

                        metrics.success(
                                System.nanoTime() - started,
                                attempt > 0
                        );

                        return response;

                    } catch (BackendUnavailableException exception) {
                        backend.recordFailure();

                        LOGGER.log(
                                Level.WARNING,
                                exception.getMessage()
                        );

                        if (!request.method().isRetrySafe()) {
                            throw exception;
                        }

                    } finally {
                        backend.release();
                    }
                }

                throw new NoBackendAvailableException(
                        "All eligible backends failed"
                );

            } catch (RuntimeException exception) {
                metrics.failure();
                throw exception;
            }
        }

        OperationalMetrics metrics() {
            return metrics;
        }

        void printServerReport() {
            System.out.println("\nBACKEND STATUS");

            System.out.printf(
                    "%-13s %-12s %-8s %-8s %-8s %-8s%n",
                    "BACKEND",
                    "STATUS",
                    "WEIGHT",
                    "ACTIVE",
                    "REQUESTS",
                    "FAILURES"
            );

            repository.findAll().stream()
                    .sorted(Comparator.comparing(Backend::id))
                    .forEach(backend ->
                            System.out.println(backend.report())
                    );
        }

        @Override
        public void close() {
            executor.shutdown();

            try {
                if (!executor.awaitTermination(5, TimeUnit.SECONDS)) {
                    executor.shutdownNow();
                }
            } catch (InterruptedException exception) {
                executor.shutdownNow();
                Thread.currentThread().interrupt();
            }
        }
    }

    private static void runTests() {
        Backend backend = new Backend(
                "test",
                "127.0.0.1",
                8080,
                1,
                10,
                0
        );

        HealthMonitor monitor = new HealthMonitor(2, 2);

        backend.setAvailable(false);
        monitor.check(backend);
        monitor.check(backend);

        if (backend.status() != HealthStatus.UNHEALTHY) {
            throw new AssertionError("Failure detection failed");
        }

        backend.setAvailable(true);
        monitor.check(backend);
        monitor.check(backend);

        if (backend.status() != HealthStatus.HEALTHY) {
            throw new AssertionError("Recovery failed");
        }

        Repository repository = new Repository();
        repository.register(backend);

        try (LoadBalancingService service =
                     new LoadBalancingService(
                             repository,
                             new RoundRobinStrategy(),
                             monitor,
                             1
                     )) {

            Response response = service.dispatch(
                    new Request(
                            "TEST-1",
                            "/health",
                            HttpMethod.GET,
                            "client-1"
                    )
            ).join();

            if (response.statusCode() != 200) {
                throw new AssertionError("Dispatch failed");
            }
        }

        System.out.println("All Java assertions passed.");
    }

    public static void main(String[] args) {
        runTests();

        Repository repository = new Repository();

        repository.register(
                new Backend(
                        "backend-1",
                        "10.0.0.11",
                        8080,
                        5,
                        100,
                        15
                )
        );

        repository.register(
                new Backend(
                        "backend-2",
                        "10.0.0.12",
                        8080,
                        3,
                        100,
                        25
                )
        );

        repository.register(
                new Backend(
                        "backend-3",
                        "10.0.0.13",
                        8080,
                        2,
                        100,
                        10
                )
        );

        try (LoadBalancingService service =
                     new LoadBalancingService(
                             repository,
                             new WeightedRoundRobinStrategy(),
                             new HealthMonitor(2, 2),
                             2
                     )) {

            System.out.println("\nNORMAL TRAFFIC");

            List<CompletableFuture<Response>> requests =
                    new ArrayList<>();

            for (int i = 1; i <= 9; i++) {
                requests.add(
                        service.dispatch(
                                new Request(
                                        "REQ-" + i,
                                        "/api/orders",
                                        HttpMethod.GET,
                                        "customer-" + i
                                )
                        )
                );
            }

            CompletableFuture.allOf(
                    requests.toArray(CompletableFuture[]::new)
            ).join();

            requests.forEach(future ->
                    System.out.println(future.join())
            );

            System.out.println("\nSIMULATED FAILURE");

            repository.findById("backend-1")
                    .setAvailable(false);

            service.runHealthChecks();
            service.runHealthChecks();

            try {
                System.out.println(
                        service.dispatch(
                                new Request(
                                        "REQ-10",
                                        "/api/products",
                                        HttpMethod.GET,
                                        "customer-10"
                                )
                        ).join()
                );
            } catch (CompletionException exception) {
                LOGGER.warning(exception.getCause().getMessage());
            }

            System.out.println("\nRECOVERY");

            repository.findById("backend-1")
                    .setAvailable(true);

            service.runHealthChecks();
            service.runHealthChecks();

            service.printServerReport();

            System.out.println(service.metrics().report());

        } catch (Exception exception) {
            LOGGER.log(
                    Level.SEVERE,
                    "Application failure",
                    exception
            );
        }
    }
}
