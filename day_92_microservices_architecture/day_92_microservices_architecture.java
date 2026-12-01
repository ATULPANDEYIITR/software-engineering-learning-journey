import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.stream.Collectors;

/*
 * Microservices Architecture: Decomposition and Ownership
 *
 * Java 17
 *
 * Enterprise implementation:
 * - Explicit domain types
 * - Bounded contexts
 * - Business capability ownership
 * - Service team accountability
 * - Database ownership
 * - Dependency graph validation
 * - API contract governance
 * - Event-driven integration
 * - Transactional outbox simulation
 * - Idempotent event consumption
 * - Circuit breaker
 * - Architecture policy evaluation
 */

public class MicroservicesArchitecture {

    // ======================================================
    // 1. ENUMERATIONS
    // ======================================================

    enum ServiceStatus {
        ACTIVE,
        DEGRADED,
        FAILED
    }

    enum CommunicationType {
        SYNCHRONOUS,
        ASYNCHRONOUS
    }

    enum EventStatus {
        PENDING,
        PUBLISHED,
        FAILED
    }

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }

    // ======================================================
    // 2. CUSTOM EXCEPTIONS
    // ======================================================

    static class ArchitectureException extends RuntimeException {
        ArchitectureException(String message) {
            super(message);
        }
    }

    static class OwnershipException extends RuntimeException {
        OwnershipException(String message) {
            super(message);
        }
    }

    // ======================================================
    // 3. DOMAIN RECORDS
    // ======================================================

    record Capability(
        String name,
        String description
    ) {
        Capability {
            Objects.requireNonNull(name);
            Objects.requireNonNull(description);

            if (name.isBlank()) {
                throw new IllegalArgumentException(
                    "Capability name cannot be empty"
                );
            }
        }
    }

    record ApiContract(
        String provider,
        String consumer,
        String method,
        String endpoint,
        String version,
        CommunicationType communication
    ) {
        ApiContract {
            Objects.requireNonNull(provider);
            Objects.requireNonNull(consumer);
            Objects.requireNonNull(communication);

            if (endpoint == null ||
                !endpoint.startsWith("/")) {
                throw new IllegalArgumentException(
                    "Invalid API endpoint"
                );
            }

            if (!List.of(
                "GET", "POST", "PUT", "PATCH", "DELETE"
            ).contains(method)) {
                throw new IllegalArgumentException(
                    "Unsupported HTTP method"
                );
            }

            if (version == null ||
                !version.matches("v[1-9][0-9]*")) {
                throw new IllegalArgumentException(
                    "Invalid API version"
                );
            }
        }
    }

    record EventEnvelope(
        UUID id,
        String eventType,
        String source,
        Map<String, String> payload,
        Instant createdAt
    ) {
        EventEnvelope {
            Objects.requireNonNull(id);
            Objects.requireNonNull(eventType);
            Objects.requireNonNull(source);
            Objects.requireNonNull(payload);
            Objects.requireNonNull(createdAt);

            if (eventType.isBlank() || source.isBlank()) {
                throw new IllegalArgumentException(
                    "Event metadata is mandatory"
                );
            }

            payload = Map.copyOf(payload);
        }
    }

    // ======================================================
    // 4. SERVICE DOMAIN ENTITY
    // ======================================================

    static final class Microservice {

        private final String name;
        private final String boundedContext;
        private final String ownerTeam;
        private final String database;
        private final Set<Capability> capabilities;
        private final Set<String> dependencies;

        private ServiceStatus status;

        Microservice(
            String name,
            String boundedContext,
            String ownerTeam,
            String database,
            Set<Capability> capabilities
        ) {
            this.name = Objects.requireNonNull(name);
            this.boundedContext =
                Objects.requireNonNull(boundedContext);
            this.ownerTeam = Objects.requireNonNull(ownerTeam);
            this.database = Objects.requireNonNull(database);

            this.capabilities = Set.copyOf(capabilities);
            this.dependencies = new LinkedHashSet<>();

            this.status = ServiceStatus.ACTIVE;

            validate();
        }

        private void validate() {

            if (!name.matches("[a-z][a-z0-9-]{1,49}")) {
                throw new IllegalArgumentException(
                    "Invalid service name"
                );
            }

            if (boundedContext.isBlank() ||
                ownerTeam.isBlank() ||
                database.isBlank()) {
                throw new IllegalArgumentException(
                    "Service ownership information is incomplete"
                );
            }

            if (capabilities.isEmpty()) {
                throw new IllegalArgumentException(
                    "Service must own business capabilities"
                );
            }
        }

        String name() {
            return name;
        }

        String ownerTeam() {
            return ownerTeam;
        }

        String database() {
            return database;
        }

        ServiceStatus status() {
            return status;
        }

        void changeStatus(ServiceStatus next) {
            Objects.requireNonNull(next);
            status = next;
        }

        Set<String> dependencies() {
            return Collections.unmodifiableSet(
                dependencies
            );
        }

        void addDependency(String dependency) {
            dependencies.add(dependency);
        }

        void removeDependency(String dependency) {
            dependencies.remove(dependency);
        }

        @Override
        public String toString() {
            return name +
                " | context=" + boundedContext +
                " | owner=" + ownerTeam +
                " | database=" + database +
                " | capabilities=" + capabilities.size() +
                " | status=" + status;
        }
    }

    // ======================================================
    // 5. SERVICE REGISTRY
    // ======================================================

    static final class ServiceRegistry {

        private final Map<String, Microservice> services =
            new LinkedHashMap<>();

        void register(Microservice service) {

            Objects.requireNonNull(service);

            if (services.containsKey(service.name())) {
                throw new ArchitectureException(
                    "Duplicate service: " + service.name()
                );
            }

            services.put(service.name(), service);
        }

        Microservice get(String name) {

            Microservice service = services.get(name);

            if (service == null) {
                throw new ArchitectureException(
                    "Unknown service: " + name
                );
            }

            return service;
        }

        List<Microservice> all() {
            return List.copyOf(services.values());
        }

        void addDependency(
            String consumer,
            String provider
        ) {
            if (consumer.equals(provider)) {
                throw new ArchitectureException(
                    "Self-dependency is prohibited"
                );
            }

            Microservice source = get(consumer);
            get(provider);

            source.addDependency(provider);

            if (hasCycle()) {
                source.removeDependency(provider);

                throw new ArchitectureException(
                    "Dependency cycle rejected"
                );
            }
        }

        private boolean visit(
            String name,
            Set<String> visited,
            Set<String> active
        ) {

            if (active.contains(name)) {
                return true;
            }

            if (visited.contains(name)) {
                return false;
            }

            active.add(name);

            for (String dependency :
                 get(name).dependencies()) {

                if (visit(dependency, visited, active)) {
                    return true;
                }
            }

            active.remove(name);
            visited.add(name);

            return false;
        }

        boolean hasCycle() {

            Set<String> visited = new HashSet<>();
            Set<String> active = new HashSet<>();

            for (Microservice service : services.values()) {
                if (visit(
                    service.name(),
                    visited,
                    active
                )) {
                    return true;
                }
            }

            return false;
        }

        List<String> dependencyOrder() {

            Map<String, Integer> indegree =
                new HashMap<>();

            Map<String, List<String>> dependents =
                new HashMap<>();

            for (Microservice service : services.values()) {
                indegree.put(service.name(), 0);
                dependents.put(
                    service.name(),
                    new ArrayList<>()
                );
            }

            for (Microservice service : services.values()) {
                for (String provider :
                     service.dependencies()) {

                    indegree.merge(
                        service.name(),
                        1,
                        Integer::sum
                    );

                    dependents.get(provider).add(
                        service.name()
                    );
                }
            }

            Deque<String> queue = new ArrayDeque<>();

            indegree.forEach((name, degree) -> {
                if (degree == 0) queue.add(name);
            });

            List<String> result = new ArrayList<>();

            while (!queue.isEmpty()) {

                String current = queue.remove();

                result.add(current);

                for (String consumer :
                     dependents.get(current)) {

                    int degree = indegree.merge(
                        consumer,
                        -1,
                        Integer::sum
                    );

                    if (degree == 0) {
                        queue.add(consumer);
                    }
                }
            }

            if (result.size() != services.size()) {
                throw new ArchitectureException(
                    "Dependency graph is cyclic"
                );
            }

            return result;
        }
    }

    // ======================================================
    // 6. DATA OWNERSHIP
    // ======================================================

    static final class DataOwnershipPolicy {

        private final Map<String, String> tableOwners =
            new HashMap<>();

        void assign(String table, String service) {

            if (table == null || table.isBlank() ||
                service == null || service.isBlank()) {
                throw new OwnershipException(
                    "Invalid ownership assignment"
                );
            }

            if (tableOwners.putIfAbsent(
                table,
                service
            ) != null) {
                throw new OwnershipException(
                    "Table already has an owner: " + table
                );
            }
        }

        void authorize(
            String service,
            String table,
            String operation
        ) {

            if (!Set.of("READ", "WRITE").contains(operation)) {
                throw new OwnershipException(
                    "Unsupported database operation"
                );
            }

            String owner = tableOwners.get(table);

            if (owner == null) {
                throw new OwnershipException(
                    "No owner assigned to " + table
                );
            }

            if (!owner.equals(service)) {
                throw new OwnershipException(
                    service + " cannot directly access " +
                    table + "; owner is " + owner
                );
            }
        }

        Map<String, String> report() {
            return Map.copyOf(tableOwners);
        }
    }

    // ======================================================
    // 7. API GOVERNANCE
    // ======================================================

    static final class ContractRegistry {

        private final Set<ApiContract> contracts =
            new HashSet<>();

        void register(
            ApiContract contract,
            ServiceRegistry registry
        ) {

            registry.get(contract.provider());
            registry.get(contract.consumer());

            if (!contract.provider().equals(
                contract.consumer()
            )) {
                if (!registry.get(
                    contract.consumer()
                ).dependencies().contains(
                    contract.provider()
                )) {
                    throw new ArchitectureException(
                        "Consumer has not declared provider dependency"
                    );
                }
            }

            if (!contracts.add(contract)) {
                throw new ArchitectureException(
                    "Duplicate API contract"
                );
            }
        }

        List<ApiContract> all() {
            return List.copyOf(contracts);
        }
    }

    // ======================================================
    // 8. EVENT CONSUMPTION
    // ======================================================

    static final class EventConsumer {

        private final String consumerName;
        private final Consumer<EventEnvelope> handler;
        private final Set<UUID> processedEvents =
            new HashSet<>();

        EventConsumer(
            String consumerName,
            Consumer<EventEnvelope> handler
        ) {
            this.consumerName = consumerName;
            this.handler = handler;
        }

        boolean consume(EventEnvelope event) {

            if (processedEvents.contains(event.id())) {
                return false;
            }

            // Handler execution occurs before deduplication state changes.
            handler.accept(event);

            processedEvents.add(event.id());

            return true;
        }

        String name() {
            return consumerName;
        }
    }

    static final class EventBus {

        private final Map<String, List<EventConsumer>>
            subscriptions = new HashMap<>();

        void subscribe(
            String eventType,
            EventConsumer consumer
        ) {
            subscriptions.computeIfAbsent(
                eventType,
                key -> new ArrayList<>()
            ).add(consumer);
        }

        void publish(EventEnvelope event) {

            for (EventConsumer consumer :
                 subscriptions.getOrDefault(
                     event.eventType(),
                     List.of()
                 )) {

                consumer.consume(event);
            }
        }
    }

    // ======================================================
    // 9. OUTBOX SERVICE
    // ======================================================

    static final class Outbox {

        private record OutboxEntry(
            EventEnvelope event,
            EventStatus status
        ) {}

        private final Map<UUID, OutboxEntry> entries =
            new LinkedHashMap<>();

        void record(EventEnvelope event) {

            if (entries.containsKey(event.id())) {
                throw new ArchitectureException(
                    "Duplicate event identifier"
                );
            }

            entries.put(
                event.id(),
                new OutboxEntry(
                    event,
                    EventStatus.PENDING
                )
            );
        }

        int dispatch(EventBus eventBus) {

            int published = 0;

            for (UUID id :
                 new ArrayList<>(entries.keySet())) {

                OutboxEntry entry = entries.get(id);

                if (entry.status() == EventStatus.PUBLISHED) {
                    continue;
                }

                try {
                    eventBus.publish(entry.event());

                    entries.put(
                        id,
                        new OutboxEntry(
                            entry.event(),
                            EventStatus.PUBLISHED
                        )
                    );

                    published++;

                } catch (RuntimeException exception) {

                    entries.put(
                        id,
                        new OutboxEntry(
                            entry.event(),
                            EventStatus.FAILED
                        )
                    );

                    System.err.println(
                        "Event dispatch failed: " +
                        exception.getMessage()
                    );
                }
            }

            return published;
        }
    }

    // ======================================================
    // 10. CIRCUIT BREAKER
    // ======================================================

    static final class CircuitBreaker {

        private final int failureThreshold;

        private int failures = 0;
        private CircuitState state = CircuitState.CLOSED;
        private long openedAt = 0;

        CircuitBreaker(int failureThreshold) {

            if (failureThreshold < 1) {
                throw new IllegalArgumentException(
                    "Failure threshold must be positive"
                );
            }

            this.failureThreshold = failureThreshold;
        }

        <T> T execute(
            java.util.concurrent.Callable<T> operation
        ) throws Exception {

            if (state == CircuitState.OPEN) {
                throw new ArchitectureException(
                    "Circuit breaker is open"
                );
            }

            try {
                T result = operation.call();

                failures = 0;
                state = CircuitState.CLOSED;

                return result;

            } catch (Exception exception) {

                failures++;

                if (failures >= failureThreshold) {
                    state = CircuitState.OPEN;
                    openedAt = System.currentTimeMillis();
                }

                throw exception;
            }
        }

        CircuitState state() {
            return state;
        }

        long openedAt() {
            return openedAt;
        }
    }

    // ======================================================
    // 11. ARCHITECTURE POLICY
    // ======================================================

    static final class ArchitecturePolicy {

        List<String> evaluate(ServiceRegistry registry) {

            List<String> violations = new ArrayList<>();

            for (Microservice service : registry.all()) {

                if (service.dependencies().size() > 4) {
                    violations.add(
                        service.name() +
                        ": excessive dependency count"
                    );
                }

                if (service.status() == ServiceStatus.FAILED) {
                    violations.add(
                        service.name() + ": failed service"
                    );
                }
            }

            if (registry.hasCycle()) {
                violations.add(
                    "Circular dependency detected"
                );
            }

            return violations;
        }
    }

    // ======================================================
    // 12. APPLICATION ENTRY POINT
    // ======================================================

    public static void main(String[] args) {

        ServiceRegistry registry = new ServiceRegistry();

        registry.register(new Microservice(
            "customer-service",
            "Customer Management",
            "Customer Platform",
            "customer_db",
            Set.of(
                new Capability(
                    "registration",
                    "Customer registration"
                ),
                new Capability(
                    "profiles",
                    "Customer profile management"
                )
            )
        ));

        registry.register(new Microservice(
            "order-service",
            "Order Management",
            "Commerce Team",
            "order_db",
            Set.of(
                new Capability(
                    "order-creation",
                    "Create orders"
                ),
                new Capability(
                    "order-lifecycle",
                    "Manage order lifecycle"
                )
            )
        ));

        registry.register(new Microservice(
            "inventory-service",
            "Inventory Management",
            "Supply Chain Team",
            "inventory_db",
            Set.of(
                new Capability(
                    "reservation",
                    "Reserve stock"
                )
            )
        ));

        registry.register(new Microservice(
            "payment-service",
            "Payment Processing",
            "Financial Platform",
            "payment_db",
            Set.of(
                new Capability(
                    "authorization",
                    "Authorize payments"
                )
            )
        ));

        registry.register(new Microservice(
            "notification-service",
            "Customer Communication",
            "Communication Team",
            "notification_db",
            Set.of(
                new Capability(
                    "email",
                    "Send notifications"
                )
            )
        ));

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

        System.out.println("SERVICE REGISTRY");

        registry.all().forEach(System.out::println);

        System.out.println("\nDEPENDENCY ORDER");

        System.out.println(registry.dependencyOrder());

        // Database ownership.
        DataOwnershipPolicy ownership =
            new DataOwnershipPolicy();

        ownership.assign("customers", "customer-service");
        ownership.assign("orders", "order-service");
        ownership.assign("inventory", "inventory-service");
        ownership.assign("payments", "payment-service");

        System.out.println("\nDATABASE OWNERSHIP");

        ownership.report().forEach(
            (table, owner) ->
                System.out.println(table + " -> " + owner)
        );

        try {
            ownership.authorize(
                "order-service",
                "customers",
                "WRITE"
            );
        } catch (OwnershipException exception) {
            System.out.println(
                "\nOWNERSHIP VIOLATION: " +
                exception.getMessage()
            );
        }

        // API contract registration.
        ContractRegistry contracts = new ContractRegistry();

        contracts.register(
            new ApiContract(
                "customer-service",
                "order-service",
                "GET",
                "/api/v1/customers/{id}",
                "v1",
                CommunicationType.SYNCHRONOUS
            ),
            registry
        );

        // Event-based notification.
        List<String> notifications = new ArrayList<>();

        EventConsumer notificationConsumer =
            new EventConsumer(
                "notification-service",
                event -> {
                    String orderId =
                        event.payload().get("orderId");

                    if (orderId == null || orderId.isBlank()) {
                        throw new ArchitectureException(
                            "Order ID missing from event"
                        );
                    }

                    notifications.add(
                        "Order notification: " + orderId
                    );
                }
            );

        EventBus eventBus = new EventBus();

        eventBus.subscribe(
            "OrderCreated",
            notificationConsumer
        );

        Outbox outbox = new Outbox();

        EventEnvelope event = new EventEnvelope(
            UUID.randomUUID(),
            "OrderCreated",
            "order-service",
            Map.of(
                "orderId", "ORD-1001",
                "customerId", "CUS-101",
                "amount", "2500"
            ),
            Instant.now()
        );

        outbox.record(event);

        System.out.println(
            "\nPUBLISHED EVENTS: " +
            outbox.dispatch(eventBus)
        );

        // Repeated delivery is ignored.
        System.out.println(
            "DUPLICATE ACCEPTED: " +
            notificationConsumer.consume(event)
        );

        System.out.println(
            "NOTIFICATIONS: " + notifications
        );

        // Circuit breaker.
        CircuitBreaker paymentCircuit =
            new CircuitBreaker(2);

        for (int i = 0; i < 2; i++) {
            try {
                paymentCircuit.execute(() -> {
                    throw new IllegalStateException(
                        "Payment provider unavailable"
                    );
                });
            } catch (Exception exception) {
                System.out.println(
                    "Payment failure: " +
                    exception.getMessage()
                );
            }
        }

        System.out.println(
            "PAYMENT CIRCUIT: " +
            paymentCircuit.state()
        );

        // Architecture validation.
        ArchitecturePolicy policy =
            new ArchitecturePolicy();

        List<String> violations =
            policy.evaluate(registry);

        System.out.println("\nPOLICY VALIDATION");

        if (violations.isEmpty()) {
            System.out.println(
                "All architecture policies passed"
            );
        } else {
            violations.forEach(System.out::println);
        }

        // Dependency-cycle rejection.
        try {
            registry.addDependency(
                "customer-service",
                "order-service"
            );
        } catch (ArchitectureException exception) {
            System.out.println(
                "\nCYCLE PREVENTED: " +
                exception.getMessage()
            );
        }
    }
}
