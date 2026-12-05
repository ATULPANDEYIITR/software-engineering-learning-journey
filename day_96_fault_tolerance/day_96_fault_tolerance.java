import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicLong;

public class FaultToleranceEnterprise {

    enum ComponentState {
        HEALTHY,
        DEGRADED,
        FAILED,
        RECOVERING
    }

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }

    enum FailureType {
        NONE,
        NETWORK,
        TIMEOUT,
        OVERLOAD,
        INTERNAL
    }

    enum ServiceMode {
        NORMAL,
        DEGRADED,
        FALLBACK,
        UNAVAILABLE
    }

    record ServiceRequest(
        String requestId,
        String resource,
        Map<String, String> attributes
    ) {
        ServiceRequest {
            if (requestId == null || requestId.isBlank()) {
                throw new IllegalArgumentException(
                    "Request ID is required"
                );
            }

            if (resource == null || resource.isBlank()) {
                throw new IllegalArgumentException(
                    "Resource is required"
                );
            }

            attributes = Map.copyOf(
                Objects.requireNonNull(attributes)
            );
        }
    }

    record ServiceResult(
        String requestId,
        boolean successful,
        ServiceMode mode,
        String component,
        String message,
        int attempts
    ) {}

    record ComponentMetrics(
        long successes,
        long failures
    ) {}

    record RetryConfiguration(
        int maximumAttempts,
        Duration baseDelay,
        Duration maximumDelay
    ) {
        RetryConfiguration {
            if (maximumAttempts < 1 ||
                baseDelay.isNegative() ||
                maximumDelay.compareTo(baseDelay) < 0) {
                throw new IllegalArgumentException(
                    "Invalid retry configuration"
                );
            }
        }

        Duration delay(int attempt) {
            long multiplier = 1L << Math.min(attempt, 30);

            long delay = Math.min(
                maximumDelay.toMillis(),
                baseDelay.toMillis() * multiplier
            );

            return Duration.ofMillis(delay);
        }
    }

    static class ComponentException extends RuntimeException {
        ComponentException(String message) {
            super(message);
        }
    }

    static class ServiceComponent {
        private final String name;
        private final int capacity;
        private final Duration latency;

        private ComponentState state = ComponentState.HEALTHY;
        private FailureType failure = FailureType.NONE;

        private int activeRequests;

        private final AtomicLong successes = new AtomicLong();
        private final AtomicLong failures = new AtomicLong();

        ServiceComponent(
            String name,
            int capacity,
            Duration latency
        ) {
            if (name == null || name.isBlank() ||
                capacity < 1 ||
                latency.isNegative()) {
                throw new IllegalArgumentException(
                    "Invalid service component"
                );
            }

            this.name = name;
            this.capacity = capacity;
            this.latency = latency;
        }

        synchronized String execute(ServiceRequest request) {
            if (state != ComponentState.HEALTHY &&
                state != ComponentState.DEGRADED) {
                failures.incrementAndGet();
                throw new ComponentException(
                    name + " is unavailable"
                );
            }

            if (activeRequests >= capacity) {
                failures.incrementAndGet();
                throw new ComponentException(
                    name + " capacity exceeded"
                );
            }

            activeRequests++;

            try {
                if (failure != FailureType.NONE) {
                    throw new ComponentException(
                        "Injected failure: " + failure
                    );
                }

                successes.incrementAndGet();

                return "Processed " + request.resource()
                    + " using " + name
                    + " with latency " + latency.toMillis() + " ms";
            } catch (RuntimeException exception) {
                failures.incrementAndGet();
                throw exception;
            } finally {
                activeRequests--;
            }
        }

        synchronized void injectFailure(FailureType type) {
            failure = Objects.requireNonNull(type);

            state = type == FailureType.NONE
                ? ComponentState.HEALTHY
                : ComponentState.FAILED;
        }

        synchronized void degrade() {
            if (state == ComponentState.FAILED) {
                throw new IllegalStateException(
                    "Failed component cannot be degraded"
                );
            }

            state = ComponentState.DEGRADED;
        }

        synchronized void recover() {
            state = ComponentState.RECOVERING;
            failure = FailureType.NONE;
            state = ComponentState.HEALTHY;
        }

        synchronized boolean isAvailable() {
            return state == ComponentState.HEALTHY ||
                   state == ComponentState.DEGRADED;
        }

        synchronized ComponentState getState() {
            return state;
        }

        String getName() {
            return name;
        }

        ComponentMetrics metrics() {
            return new ComponentMetrics(
                successes.get(),
                failures.get()
            );
        }
    }

    static class CircuitBreaker {
        private final int threshold;
        private final Duration resetTimeout;

        private int failures;
        private CircuitState state = CircuitState.CLOSED;
        private Instant openedAt;

        CircuitBreaker(int threshold, Duration resetTimeout) {
            if (threshold < 1 || resetTimeout.isNegative()) {
                throw new IllegalArgumentException(
                    "Invalid circuit breaker configuration"
                );
            }

            this.threshold = threshold;
            this.resetTimeout = resetTimeout;
        }

        synchronized boolean allowRequest() {
            if (state == CircuitState.CLOSED ||
                state == CircuitState.HALF_OPEN) {
                return true;
            }

            if (Duration.between(
                openedAt,
                Instant.now()
            ).compareTo(resetTimeout) >= 0) {
                state = CircuitState.HALF_OPEN;
                return true;
            }

            return false;
        }

        synchronized void success() {
            failures = 0;
            state = CircuitState.CLOSED;
            openedAt = null;
        }

        synchronized void failure() {
            failures++;

            if (state == CircuitState.HALF_OPEN ||
                failures >= threshold) {
                state = CircuitState.OPEN;
                openedAt = Instant.now();
            }
        }

        synchronized CircuitState getState() {
            return state;
        }
    }

    interface RecoveryStrategy {
        ServiceResult recover(
            ServiceRequest request,
            int attempts,
            String reason,
            Map<String, String> cache
        );
    }

    static class CacheRecoveryStrategy
        implements RecoveryStrategy {

        @Override
        public ServiceResult recover(
            ServiceRequest request,
            int attempts,
            String reason,
            Map<String, String> cache
        ) {
            String cached = cache.get(request.resource());

            if (cached != null) {
                return new ServiceResult(
                    request.requestId(),
                    true,
                    ServiceMode.FALLBACK,
                    "CACHE",
                    reason + "; cached response: " + cached,
                    attempts
                );
            }

            return new ServiceResult(
                request.requestId(),
                false,
                ServiceMode.UNAVAILABLE,
                null,
                reason + "; no cached response is available",
                attempts
            );
        }
    }

    static class GovernancePolicy {
        private final int minimumHealthyComponents;
        private final boolean permitDegradedOperation;
        private final boolean requireRedundancy;

        GovernancePolicy(
            int minimumHealthyComponents,
            boolean permitDegradedOperation,
            boolean requireRedundancy
        ) {
            if (minimumHealthyComponents < 1) {
                throw new IllegalArgumentException(
                    "At least one healthy component is required"
                );
            }

            this.minimumHealthyComponents =
                minimumHealthyComponents;

            this.permitDegradedOperation =
                permitDegradedOperation;

            this.requireRedundancy = requireRedundancy;
        }

        boolean validate(List<ServiceComponent> components) {
            long healthy = components.stream()
                .filter(component ->
                    component.getState() == ComponentState.HEALTHY
                )
                .count();

            if (requireRedundancy && components.size() < 2) {
                return false;
            }

            return healthy >= minimumHealthyComponents;
        }

        boolean permitsDegradedOperation() {
            return permitDegradedOperation;
        }
    }

    static class ServiceGovernance {
        private final List<ServiceComponent> components;
        private final RetryConfiguration retry;
        private final CircuitBreaker breaker;
        private final GovernancePolicy policy;
        private final RecoveryStrategy recoveryStrategy;

        private final Map<String, String> fallbackCache =
            new HashMap<>();

        private final Set<String> requestIds = new HashSet<>();

        private int cursor;

        private long requests;
        private long failovers;
        private long fallbacks;

        ServiceGovernance(
            List<ServiceComponent> components,
            RetryConfiguration retry,
            CircuitBreaker breaker,
            GovernancePolicy policy,
            RecoveryStrategy recoveryStrategy
        ) {
            if (components == null || components.isEmpty()) {
                throw new IllegalArgumentException(
                    "Service components are required"
                );
            }

            Set<String> names = new HashSet<>();

            for (ServiceComponent component : components) {
                if (!names.add(component.getName())) {
                    throw new IllegalArgumentException(
                        "Duplicate component name"
                    );
                }
            }

            this.components = List.copyOf(components);
            this.retry = retry;
            this.breaker = breaker;
            this.policy = policy;
            this.recoveryStrategy = recoveryStrategy;
        }

        synchronized void registerFallback(
            String resource,
            String response
        ) {
            if (resource == null || resource.isBlank() ||
                response == null || response.isBlank()) {
                throw new IllegalArgumentException(
                    "Invalid fallback registration"
                );
            }

            fallbackCache.put(resource, response);
        }

        private ServiceComponent selectComponent() {
            for (int offset = 0; offset < components.size(); offset++) {
                int index = (cursor + offset) % components.size();

                ServiceComponent component = components.get(index);

                if (component.isAvailable()) {
                    if (index != cursor) {
                        failovers++;
                    }

                    cursor = index;
                    return component;
                }
            }

            return null;
        }

        synchronized ServiceResult process(ServiceRequest request) {
            if (!requestIds.add(request.requestId())) {
                throw new IllegalArgumentException(
                    "Duplicate request ID"
                );
            }

            requests++;

            if (!breaker.allowRequest()) {
                fallbacks++;

                return recoveryStrategy.recover(
                    request,
                    0,
                    "Circuit breaker is OPEN",
                    fallbackCache
                );
            }

            int attempts = 0;

            for (int attempt = 0;
                 attempt < retry.maximumAttempts();
                 attempt++) {

                ServiceComponent component = selectComponent();

                if (component == null) {
                    break;
                }

                if (!policy.permitsDegradedOperation() &&
                    component.getState() == ComponentState.DEGRADED) {
                    continue;
                }

                attempts++;

                try {
                    String result = component.execute(request);

                    breaker.success();

                    ServiceMode mode =
                        component.getState() == ComponentState.DEGRADED
                            ? ServiceMode.DEGRADED
                            : ServiceMode.NORMAL;

                    return new ServiceResult(
                        request.requestId(),
                        true,
                        mode,
                        component.getName(),
                        result,
                        attempts
                    );

                } catch (ComponentException exception) {
                    breaker.failure();

                    if (breaker.getState() == CircuitState.OPEN) {
                        break;
                    }

                    // The delay is exposed by policy and can be applied
                    // by an asynchronous production request executor.
                    retry.delay(attempt);
                }
            }

            fallbacks++;

            return recoveryStrategy.recover(
                request,
                attempts,
                "No component could complete the request",
                fallbackCache
            );
        }

        synchronized void recoverAll() {
            for (ServiceComponent component : components) {
                component.recover();
            }

            breaker.success();
            cursor = 0;
        }

        void printReport() {
            System.out.println("\nENTERPRISE SERVICE REPORT");
            System.out.println("=========================");

            System.out.println("Requests: " + requests);
            System.out.println("Failovers: " + failovers);
            System.out.println("Fallbacks: " + fallbacks);
            System.out.println("Circuit: " + breaker.getState());

            System.out.println("\nCOMPONENT METRICS");

            components.forEach(component -> {
                ComponentMetrics metrics = component.metrics();

                System.out.println(
                    component.getName()
                    + " | state=" + component.getState()
                    + " | successes=" + metrics.successes()
                    + " | failures=" + metrics.failures()
                );
            });

            System.out.println(
                "Governance policy valid: "
                + policy.validate(components)
            );
        }
    }

    public static void main(String[] args) {
        try {
            ServiceComponent primary = new ServiceComponent(
                "primary-api",
                100,
                Duration.ofMillis(20)
            );

            ServiceComponent replica = new ServiceComponent(
                "replica-east",
                100,
                Duration.ofMillis(30)
            );

            ServiceComponent secondaryReplica =
                new ServiceComponent(
                    "replica-west",
                    100,
                    Duration.ofMillis(35)
                );

            RetryConfiguration retry =
                new RetryConfiguration(
                    2,
                    Duration.ofMillis(100),
                    Duration.ofSeconds(2)
                );

            CircuitBreaker breaker = new CircuitBreaker(
                3,
                Duration.ofSeconds(5)
            );

            GovernancePolicy policy = new GovernancePolicy(
                1,
                true,
                true
            );

            ServiceGovernance service = new ServiceGovernance(
                List.of(primary, replica, secondaryReplica),
                retry,
                breaker,
                policy,
                new CacheRecoveryStrategy()
            );

            service.registerFallback(
                "inventory",
                "Last verified inventory snapshot"
            );

            ServiceRequest normalRequest = new ServiceRequest(
                UUID.randomUUID().toString(),
                "inventory",
                Map.of("region", "north")
            );

            System.out.println("NORMAL OPERATION");
            System.out.println(
                service.process(normalRequest)
            );

            System.out.println("\nPRIMARY FAILURE");

            primary.injectFailure(FailureType.NETWORK);

            ServiceRequest failoverRequest = new ServiceRequest(
                UUID.randomUUID().toString(),
                "inventory",
                Map.of("region", "north")
            );

            System.out.println(
                service.process(failoverRequest)
            );

            System.out.println("\nFULL RECOVERY");

            service.recoverAll();

            ServiceRequest recoveryRequest = new ServiceRequest(
                UUID.randomUUID().toString(),
                "inventory",
                Map.of("region", "north")
            );

            System.out.println(
                service.process(recoveryRequest)
            );

            service.printReport();

        } catch (RuntimeException exception) {
            System.err.println(
                "Governance execution failed: "
                + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
