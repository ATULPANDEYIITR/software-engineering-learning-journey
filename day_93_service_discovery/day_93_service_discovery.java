import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.locks.ReentrantReadWriteLock;
import java.util.stream.Collectors;

/*
 * Enterprise Dynamic Service Discovery
 *
 * Java 17 implementation.
 *
 * Features:
 * - Typed service and instance models
 * - Registry management
 * - Registration and deregistration
 * - Lease-based heartbeat tracking
 * - Health state transitions
 * - Version and metadata filtering
 * - Weighted endpoint resolution
 * - Round-robin endpoint resolution
 * - Graceful draining
 * - Registry monitoring
 * - Explicit service exceptions
 */

public class ServiceDiscovery {

    // -----------------------------------------------------
    // Domain enums
    // -----------------------------------------------------

    enum InstanceStatus {
        STARTING,
        HEALTHY,
        UNHEALTHY,
        DRAINING
    }

    enum DiscoveryStrategy {
        ROUND_ROBIN,
        WEIGHTED_RANDOM
    }

    // -----------------------------------------------------
    // Exceptions
    // -----------------------------------------------------

    static class DiscoveryException extends RuntimeException {
        DiscoveryException(String message) {
            super(message);
        }
    }

    static class InstanceNotFoundException
            extends DiscoveryException {
        InstanceNotFoundException(String id) {
            super("Instance not found: " + id);
        }
    }

    static class NoAvailableInstanceException
            extends DiscoveryException {
        NoAvailableInstanceException(String service) {
            super("No healthy instance available: " + service);
        }
    }

    static class InvalidInstanceException
            extends DiscoveryException {
        InvalidInstanceException(String message) {
            super(message);
        }
    }

    // -----------------------------------------------------
    // Immutable registration request
    // -----------------------------------------------------

    record RegistrationRequest(
        String service,
        String host,
        int port,
        String version,
        Duration ttl,
        int weight,
        Map<String, String> metadata
    ) {
        RegistrationRequest {
            service = Objects.requireNonNull(service).trim();
            host = Objects.requireNonNull(host).trim();
            version = Objects.requireNonNull(version).trim();
            ttl = Objects.requireNonNull(ttl);

            metadata = metadata == null
                ? Map.of()
                : Map.copyOf(metadata);

            if (service.isEmpty() || host.isEmpty() ||
                version.isEmpty()) {
                throw new InvalidInstanceException(
                    "Service, host and version are required"
                );
            }

            if (port < 1 || port > 65535) {
                throw new InvalidInstanceException("Invalid port");
            }

            if (ttl.isZero() || ttl.isNegative()) {
                throw new InvalidInstanceException("Invalid TTL");
            }

            if (weight < 1 || weight > 1000) {
                throw new InvalidInstanceException("Invalid weight");
            }

            if (metadata.size() > 50) {
                throw new InvalidInstanceException(
                    "Metadata limit exceeded"
                );
            }

            metadata.forEach((key, value) -> {
                if (key == null || key.isBlank() ||
                    value == null || key.length() > 100 ||
                    value.length() > 500) {
                    throw new InvalidInstanceException(
                        "Invalid metadata"
                    );
                }
            });
        }
    }

    // -----------------------------------------------------
    // Instance domain model
    // -----------------------------------------------------

    static final class ServiceInstance {

        private final String id;
        private final String service;
        private final String host;
        private final int port;
        private final String version;
        private final Duration ttl;
        private final int weight;
        private final Map<String, String> metadata;
        private final Instant registeredAt;

        private volatile Instant lastHeartbeat;
        private volatile InstanceStatus status;

        ServiceInstance(RegistrationRequest request) {
            this.id = UUID.randomUUID().toString();
            this.service = request.service();
            this.host = request.host();
            this.port = request.port();
            this.version = request.version();
            this.ttl = request.ttl();
            this.weight = request.weight();
            this.metadata = request.metadata();

            this.registeredAt = Instant.now();
            this.lastHeartbeat = registeredAt;
            this.status = InstanceStatus.HEALTHY;
        }

        String id() {
            return id;
        }

        String service() {
            return service;
        }

        String host() {
            return host;
        }

        int port() {
            return port;
        }

        String version() {
            return version;
        }

        int weight() {
            return weight;
        }

        Map<String, String> metadata() {
            return metadata;
        }

        Instant lastHeartbeat() {
            return lastHeartbeat;
        }

        InstanceStatus status() {
            return status;
        }

        String endpoint() {
            return host + ":" + port;
        }

        boolean isLeaseExpired(Instant now) {
            return lastHeartbeat.plus(ttl).isBefore(now);
        }

        void heartbeat() {
            if (status == InstanceStatus.DRAINING) {
                throw new DiscoveryException(
                    "Draining instance cannot receive heartbeats"
                );
            }

            lastHeartbeat = Instant.now();
            status = InstanceStatus.HEALTHY;
        }

        void updateHealth(boolean healthy) {
            if (status == InstanceStatus.DRAINING) {
                throw new DiscoveryException("Instance is draining");
            }

            status = healthy
                ? InstanceStatus.HEALTHY
                : InstanceStatus.UNHEALTHY;
        }

        void drain() {
            status = InstanceStatus.DRAINING;
        }
    }

    // -----------------------------------------------------
    // Discovery policy
    // -----------------------------------------------------

    record DiscoveryPolicy(
        Optional<String> version,
        Map<String, String> metadata,
        DiscoveryStrategy strategy
    ) {
        DiscoveryPolicy {
            version = version == null
                ? Optional.empty()
                : version;

            metadata = metadata == null
                ? Map.of()
                : Map.copyOf(metadata);

            strategy = Objects.requireNonNull(strategy);
        }

        static DiscoveryPolicy defaults() {
            return new DiscoveryPolicy(
                Optional.empty(),
                Map.of(),
                DiscoveryStrategy.ROUND_ROBIN
            );
        }

        boolean matches(ServiceInstance instance) {
            if (instance.status() != InstanceStatus.HEALTHY) {
                return false;
            }

            if (
                version.isPresent() &&
                !instance.version().equals(version.get())
            ) {
                return false;
            }

            return metadata.entrySet().stream().allMatch(
                entry -> Objects.equals(
                    instance.metadata().get(entry.getKey()),
                    entry.getValue()
                )
            );
        }
    }

    // -----------------------------------------------------
    // Registry service
    // -----------------------------------------------------

    static class ServiceRegistry {

        private final Map<String, ServiceInstance> instances =
            new ConcurrentHashMap<>();

        private final Map<String, List<String>> serviceIndex =
            new HashMap<>();

        private final Map<String, AtomicLong> selectionCounters =
            new ConcurrentHashMap<>();

        private final ReentrantReadWriteLock lock =
            new ReentrantReadWriteLock();

        private final java.util.Random random =
            new java.util.Random();

        String register(RegistrationRequest request) {

            ServiceInstance instance =
                new ServiceInstance(request);

            lock.writeLock().lock();

            try {
                if (instances.containsKey(instance.id())) {
                    throw new DiscoveryException(
                        "Duplicate instance ID"
                    );
                }

                instances.put(instance.id(), instance);

                serviceIndex.computeIfAbsent(
                    instance.service(),
                    key -> new ArrayList<>()
                ).add(instance.id());

                selectionCounters.computeIfAbsent(
                    instance.service(),
                    key -> new AtomicLong()
                );

                System.out.println(
                    "[REGISTERED] " +
                    instance.service() + " " +
                    instance.endpoint()
                );

                return instance.id();

            } finally {
                lock.writeLock().unlock();
            }
        }

        void heartbeat(String id) {
            lock.readLock().lock();

            try {
                requireInstance(id).heartbeat();
            } finally {
                lock.readLock().unlock();
            }
        }

        void updateHealth(String id, boolean healthy) {
            lock.readLock().lock();

            try {
                requireInstance(id).updateHealth(healthy);
            } finally {
                lock.readLock().unlock();
            }
        }

        void drain(String id) {
            lock.readLock().lock();

            try {
                requireInstance(id).drain();
            } finally {
                lock.readLock().unlock();
            }
        }

        private ServiceInstance requireInstance(String id) {
            ServiceInstance instance = instances.get(id);

            if (instance == null) {
                throw new InstanceNotFoundException(id);
            }

            return instance;
        }

        boolean deregister(String id) {

            lock.writeLock().lock();

            try {
                ServiceInstance instance = instances.remove(id);

                if (instance == null) {
                    return false;
                }

                List<String> ids =
                    serviceIndex.get(instance.service());

                ids.remove(id);

                if (ids.isEmpty()) {
                    serviceIndex.remove(instance.service());
                    selectionCounters.remove(instance.service());
                }

                System.out.println(
                    "[DEREGISTERED] " + instance.endpoint()
                );

                return true;

            } finally {
                lock.writeLock().unlock();
            }
        }

        // -------------------------------------------------
        // Lease expiration
        // -------------------------------------------------

        int expireStaleInstances() {

            Instant now = Instant.now();

            List<String> expired;

            lock.readLock().lock();

            try {
                expired = instances.values().stream()
                    .filter(instance ->
                        instance.isLeaseExpired(now)
                    )
                    .map(ServiceInstance::id)
                    .toList();

            } finally {
                lock.readLock().unlock();
            }

            int removed = 0;

            for (String id : expired) {
                if (deregister(id)) {
                    removed++;
                }
            }

            return removed;
        }

        // -------------------------------------------------
        // Service discovery
        // -------------------------------------------------

        List<ServiceInstance> discover(
            String service,
            DiscoveryPolicy policy
        ) {

            lock.readLock().lock();

            try {
                List<String> ids =
                    serviceIndex.getOrDefault(service, List.of());

                return ids.stream()
                    .map(instances::get)
                    .filter(Objects::nonNull)
                    .filter(policy::matches)
                    .sorted(Comparator.comparing(
                        ServiceInstance::id
                    ))
                    .toList();

            } finally {
                lock.readLock().unlock();
            }
        }

        // -------------------------------------------------
        // Endpoint selection
        // -------------------------------------------------

        ServiceInstance resolve(
            String service,
            DiscoveryPolicy policy
        ) {

            List<ServiceInstance> candidates =
                discover(service, policy);

            if (candidates.isEmpty()) {
                throw new NoAvailableInstanceException(service);
            }

            if (
                policy.strategy() ==
                DiscoveryStrategy.ROUND_ROBIN
            ) {
                long index = selectionCounters
                    .get(service)
                    .getAndIncrement();

                return candidates.get(
                    (int) (index % candidates.size())
                );
            }

            int totalWeight = candidates.stream()
                .mapToInt(ServiceInstance::weight)
                .sum();

            int selection = random.nextInt(totalWeight);

            for (ServiceInstance instance : candidates) {
                selection -= instance.weight();

                if (selection < 0) {
                    return instance;
                }
            }

            return candidates.get(candidates.size() - 1);
        }

        Map<String, Long> inventory() {

            lock.readLock().lock();

            try {
                return instances.values().stream()
                    .collect(Collectors.groupingBy(
                        ServiceInstance::service,
                        Collectors.counting()
                    ));

            } finally {
                lock.readLock().unlock();
            }
        }

        int totalInstances() {
            return instances.size();
        }
    }

    // -----------------------------------------------------
    // Enterprise discovery client
    // -----------------------------------------------------

    static class DiscoveryClient {

        private final ServiceRegistry registry;

        DiscoveryClient(ServiceRegistry registry) {
            this.registry = registry;
        }

        String getEndpoint(
            String service,
            DiscoveryPolicy policy
        ) {
            return registry.resolve(
                service, policy
            ).endpoint();
        }
    }

    // -----------------------------------------------------
    // Application entry point
    // -----------------------------------------------------

    public static void main(String[] args) {

        ServiceRegistry registry = new ServiceRegistry();

        try {
            System.out.println("ENTERPRISE SERVICE DISCOVERY");

            String paymentA = registry.register(
                new RegistrationRequest(
                    "payment-service",
                    "10.0.0.10",
                    8080,
                    "v1",
                    Duration.ofSeconds(60),
                    3,
                    Map.of(
                        "region", "asia",
                        "environment", "production"
                    )
                )
            );

            String paymentB = registry.register(
                new RegistrationRequest(
                    "payment-service",
                    "10.0.0.11",
                    8080,
                    "v1",
                    Duration.ofSeconds(60),
                    1,
                    Map.of(
                        "region", "asia",
                        "environment", "production"
                    )
                )
            );

            registry.register(
                new RegistrationRequest(
                    "inventory-service",
                    "10.0.1.20",
                    9090,
                    "v2",
                    Duration.ofSeconds(60),
                    2,
                    Map.of("region", "europe")
                )
            );

            DiscoveryPolicy policy = new DiscoveryPolicy(
                Optional.of("v1"),
                Map.of("environment", "production"),
                DiscoveryStrategy.ROUND_ROBIN
            );

            System.out.println("\nDISCOVERED INSTANCES");

            registry.discover(
                "payment-service", policy
            ).forEach(instance ->
                System.out.println(instance.endpoint())
            );

            DiscoveryClient client =
                new DiscoveryClient(registry);

            System.out.println("\nROUND ROBIN");

            for (int i = 0; i < 4; i++) {
                System.out.println(
                    client.getEndpoint(
                        "payment-service", policy
                    )
                );
            }

            System.out.println("\nWEIGHTED SELECTION");

            DiscoveryPolicy weightedPolicy =
                new DiscoveryPolicy(
                    Optional.empty(),
                    Map.of(),
                    DiscoveryStrategy.WEIGHTED_RANDOM
                );

            System.out.println(
                client.getEndpoint(
                    "payment-service", weightedPolicy
                )
            );

            System.out.println("\nHEALTH MANAGEMENT");

            registry.updateHealth(paymentB, false);

            System.out.println(
                "Available instances: " +
                registry.discover(
                    "payment-service",
                    DiscoveryPolicy.defaults()
                ).size()
            );

            registry.updateHealth(paymentB, true);
            registry.heartbeat(paymentA);

            System.out.println("\nGRACEFUL SHUTDOWN");

            registry.drain(paymentB);

            System.out.println(
                "Available after draining: " +
                registry.discover(
                    "payment-service",
                    DiscoveryPolicy.defaults()
                ).size()
            );

            registry.deregister(paymentB);

            System.out.println("\nREGISTRY INVENTORY");

            registry.inventory().forEach(
                (service, count) ->
                    System.out.println(service + ": " + count)
            );

            System.out.println("\nVALIDATION");

            boolean duplicateRemoval =
                registry.deregister(paymentB);

            if (duplicateRemoval) {
                throw new AssertionError(
                    "Duplicate deregistration accepted"
                );
            }

            try {
                client.getEndpoint(
                    "missing-service",
                    DiscoveryPolicy.defaults()
                );

                throw new AssertionError(
                    "Missing service was resolved"
                );

            } catch (NoAvailableInstanceException expected) {
                System.out.println(
                    "Missing service correctly rejected"
                );
            }

            System.out.println(
                "\nAll validations passed. Total instances: " +
                registry.totalInstances()
            );

        } catch (DiscoveryException exception) {
            System.err.println(
                "DISCOVERY FAILURE: " + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
