import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import java.util.stream.Collectors;

/*
 * Microservices: Service Boundaries and Communication
 *
 * Enterprise-oriented microservices reference implementation.
 *
 * Java 17 features:
 * - Records
 * - Interfaces
 * - Enums
 * - Immutable domain objects
 * - Generic service contracts
 * - CompletableFuture
 * - ExecutorService
 * - Collections and streams
 * - Domain exceptions
 * - Service discovery
 * - Circuit breakers
 * - Retry policies
 * - Saga orchestration
 * - Event-driven communication
 * - Idempotent processing
 * - Observability
 *
 * Compile: javac MicroservicesApplication.java
 * Run: java MicroservicesApplication
 */

public class MicroservicesApplication {

    // ========================================================
    // 1. DOMAIN ENUMS
    // ========================================================

    enum ServiceStatus {
        HEALTHY,
        DEGRADED,
        UNAVAILABLE
    }

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }

    enum OrderStatus {
        PENDING,
        PAYMENT_AUTHORIZED,
        INVENTORY_RESERVED,
        COMPLETED,
        FAILED
    }

    enum EventType {
        ORDER_CREATED,
        PAYMENT_AUTHORIZED,
        INVENTORY_RESERVED,
        ORDER_COMPLETED,
        ORDER_FAILED
    }

    // ========================================================
    // 2. DOMAIN EXCEPTIONS
    // ========================================================

    static class MicroserviceException extends RuntimeException {
        MicroserviceException(String message) {
            super(message);
        }

        MicroserviceException(
            String message,
            Throwable cause
        ) {
            super(message, cause);
        }
    }

    static class ServiceUnavailableException
            extends MicroserviceException {

        ServiceUnavailableException(String message) {
            super(message);
        }
    }

    static class ValidationException
            extends MicroserviceException {

        ValidationException(String message) {
            super(message);
        }
    }

    // ========================================================
    // 3. API CONTRACT
    // ========================================================

    record ServiceContract(
        String name,
        String version,
        String endpoint,
        String owner,
        Duration timeout
    ) {
        ServiceContract {
            Objects.requireNonNull(name);
            Objects.requireNonNull(version);
            Objects.requireNonNull(endpoint);
            Objects.requireNonNull(owner);
            Objects.requireNonNull(timeout);

            if (
                name.isBlank() ||
                owner.isBlank() ||
                !version.matches("v\\d+") ||
                !endpoint.startsWith("/") ||
                timeout.isZero() ||
                timeout.isNegative()
            ) {
                throw new ValidationException(
                    "Invalid service contract"
                );
            }
        }
    }

    record RequestContext(
        String correlationId,
        String traceId,
        String caller
    ) {
        RequestContext {
            Objects.requireNonNull(correlationId);
            Objects.requireNonNull(traceId);
            Objects.requireNonNull(caller);
        }

        static RequestContext create(String caller) {
            return new RequestContext(
                UUID.randomUUID().toString(),
                UUID.randomUUID().toString(),
                caller
            );
        }
    }

    record ServiceResponse<T>(
        String service,
        T data,
        String correlationId,
        Instant timestamp
    ) {}

    // ========================================================
    // 4. SERVICE INTERFACE
    // ========================================================

    interface Microservice<I, O> {
        ServiceContract contract();

        O handle(I request, RequestContext context);

        ServiceStatus status();

        Map<String, Long> metrics();
    }

    // ========================================================
    // 5. ABSTRACT SERVICE
    // ========================================================

    abstract static class AbstractService<I, O>
            implements Microservice<I, O> {

        private final ServiceContract contract;
        private volatile ServiceStatus status =
            ServiceStatus.HEALTHY;

        private final AtomicInteger requests =
            new AtomicInteger();

        private final AtomicInteger successes =
            new AtomicInteger();

        private final AtomicInteger failures =
            new AtomicInteger();

        protected AbstractService(ServiceContract contract) {
            this.contract = contract;
        }

        @Override
        public ServiceContract contract() {
            return contract;
        }

        @Override
        public ServiceStatus status() {
            return status;
        }

        public void setStatus(ServiceStatus status) {
            this.status = Objects.requireNonNull(status);
        }

        protected void recordRequest() {
            requests.incrementAndGet();
        }

        protected void recordSuccess() {
            successes.incrementAndGet();
        }

        protected void recordFailure() {
            failures.incrementAndGet();
        }

        @Override
        public Map<String, Long> metrics() {
            Map<String, Long> result = new LinkedHashMap<>();

            result.put("requests", (long) requests.get());
            result.put("successes", (long) successes.get());
            result.put("failures", (long) failures.get());

            return Collections.unmodifiableMap(result);
        }

        @Override
        public O handle(I request, RequestContext context) {
            if (status == ServiceStatus.UNAVAILABLE) {
                throw new ServiceUnavailableException(
                    contract.name() + " is unavailable"
                );
            }

            recordRequest();

            try {
                O response = execute(request, context);
                recordSuccess();
                return response;

            } catch (RuntimeException error) {
                recordFailure();
                throw error;
            }
        }

        protected abstract O execute(
            I request,
            RequestContext context
        );
    }

    // ========================================================
    // 6. SERVICE REGISTRY
    // ========================================================

    static class ServiceRegistry {

        private final Map<
            String,
            Microservice<?, ?>
        > services = new HashMap<>();

        public synchronized void register(
            Microservice<?, ?> service
        ) {
            Objects.requireNonNull(service);

            String name = service.contract().name();

            if (services.containsKey(name)) {
                throw new MicroserviceException(
                    "Duplicate service: " + name
                );
            }

            services.put(name, service);
        }

        public synchronized Microservice<?, ?> discover(
            String serviceName
        ) {
            Microservice<?, ?> service =
                services.get(serviceName);

            if (service == null) {
                throw new ServiceUnavailableException(
                    "Service not found: " + serviceName
                );
            }

            return service;
        }

        public synchronized Map<String, String> healthReport() {
            return services.entrySet()
                .stream()
                .collect(Collectors.toUnmodifiableMap(
                    Map.Entry::getKey,
                    entry -> entry.getValue().status().name()
                ));
        }
    }

    // ========================================================
    // 7. CIRCUIT BREAKER
    // ========================================================

    static class CircuitBreaker {

        private final int threshold;
        private final long recoveryMillis;

        private int failures;
        private long openedAt;
        private CircuitState state = CircuitState.CLOSED;
        private boolean probeInProgress;

        CircuitBreaker(int threshold, long recoveryMillis) {
            if (threshold < 1 || recoveryMillis <= 0) {
                throw new ValidationException(
                    "Invalid circuit breaker settings"
                );
            }

            this.threshold = threshold;
            this.recoveryMillis = recoveryMillis;
        }

        synchronized boolean allowRequest() {
            if (state == CircuitState.CLOSED) {
                return true;
            }

            if (state == CircuitState.OPEN) {
                if (
                    System.currentTimeMillis() - openedAt
                    >= recoveryMillis
                ) {
                    state = CircuitState.HALF_OPEN;
                    probeInProgress = false;
                } else {
                    return false;
                }
            }

            if (state == CircuitState.HALF_OPEN) {
                if (probeInProgress) {
                    return false;
                }

                probeInProgress = true;
                return true;
            }

            return false;
        }

        synchronized void success() {
            failures = 0;
            state = CircuitState.CLOSED;
            probeInProgress = false;
        }

        synchronized void failure() {
            failures++;
            probeInProgress = false;

            if (
                state == CircuitState.HALF_OPEN ||
                failures >= threshold
            ) {
                state = CircuitState.OPEN;
                openedAt = System.currentTimeMillis();
            }
        }

        synchronized CircuitState state() {
            return state;
        }
    }

    // ========================================================
    // 8. RETRY POLICY
    // ========================================================

    record RetryPolicy(
        int maxAttempts,
        long initialDelayMillis,
        double multiplier
    ) {
        RetryPolicy {
            if (
                maxAttempts < 1 ||
                initialDelayMillis < 0 ||
                multiplier < 1
            ) {
                throw new ValidationException(
                    "Invalid retry policy"
                );
            }
        }

        long delayForAttempt(int attempt) {
            return (long) (
                initialDelayMillis *
                Math.pow(multiplier, attempt)
            );
        }
    }

    // ========================================================
    // 9. SERVICE CLIENT
    // ========================================================

    static class ServiceClient {

        private final ServiceRegistry registry;
        private final RetryPolicy retryPolicy;

        private final Map<String, CircuitBreaker> breakers =
            new HashMap<>();

        private final ExecutorService executor =
            Executors.newFixedThreadPool(8);

        ServiceClient(
            ServiceRegistry registry,
            RetryPolicy retryPolicy
        ) {
            this.registry = registry;
            this.retryPolicy = retryPolicy;
        }

        @SuppressWarnings("unchecked")
        public <I, O> ServiceResponse<O> call(
            String serviceName,
            I request,
            RequestContext context
        ) {
            Microservice<I, O> service =
                (Microservice<I, O>) registry.discover(serviceName);

            CircuitBreaker breaker;

            synchronized (breakers) {
                breaker = breakers.computeIfAbsent(
                    serviceName,
                    key -> new CircuitBreaker(3, 2000)
                );
            }

            if (!breaker.allowRequest()) {
                throw new ServiceUnavailableException(
                    "Circuit open: " + serviceName
                );
            }

            RuntimeException lastError = null;

            for (
                int attempt = 0;
                attempt < retryPolicy.maxAttempts();
                attempt++
            ) {
                Future<O> future = executor.submit(
                    () -> service.handle(request, context)
                );

                try {
                    O response = future.get(
                        service.contract().timeout().toMillis(),
                        TimeUnit.MILLISECONDS
                    );

                    breaker.success();

                    return new ServiceResponse<>(
                        serviceName,
                        response,
                        context.correlationId(),
                        Instant.now()
                    );

                } catch (TimeoutException error) {
                    future.cancel(true);
                    breaker.failure();

                    lastError = new MicroserviceException(
                        "Service timeout: " + serviceName,
                        error
                    );

                } catch (InterruptedException error) {
                    future.cancel(true);
                    Thread.currentThread().interrupt();

                    throw new MicroserviceException(
                        "Communication interrupted",
                        error
                    );

                } catch (java.util.concurrent.ExecutionException error) {
                    breaker.failure();

                    Throwable cause = error.getCause();

                    lastError = new MicroserviceException(
                        "Remote service failed",
                        cause
                    );
                }

                if (breaker.state() == CircuitState.OPEN) {
                    break;
                }

                if (attempt + 1 < retryPolicy.maxAttempts()) {
                    try {
                        Thread.sleep(
                            retryPolicy.delayForAttempt(attempt)
                        );
                    } catch (InterruptedException error) {
                        Thread.currentThread().interrupt();
                        throw new MicroserviceException(
                            "Retry interrupted",
                            error
                        );
                    }
                }
            }

            throw new MicroserviceException(
                "All communication attempts failed",
                lastError
            );
        }

        void shutdown() {
            executor.shutdown();

            try {
                if (!executor.awaitTermination(3, TimeUnit.SECONDS)) {
                    executor.shutdownNow();
                }
            } catch (InterruptedException error) {
                executor.shutdownNow();
                Thread.currentThread().interrupt();
            }
        }
    }

    // ========================================================
    // 10. DOMAIN RECORDS
    // ========================================================

    record OrderRequest(
        String product,
        int quantity,
        double amount
    ) {
        OrderRequest {
            Objects.requireNonNull(product);

            if (
                product.isBlank() ||
                quantity <= 0 ||
                !Double.isFinite(amount) ||
                amount <= 0 ||
                amount > 100000
            ) {
                throw new ValidationException(
                    "Invalid order request"
                );
            }
        }
    }

    record PaymentRequest(
        String orderId,
        double amount
    ) {}

    record PaymentResult(
        String transactionId,
        boolean authorized
    ) {}

    record InventoryRequest(
        String orderId,
        String product,
        int quantity
    ) {}

    record InventoryResult(
        boolean reserved,
        int remainingStock
    ) {}

    record DomainEvent(
        String eventId,
        EventType type,
        String aggregateId,
        String correlationId,
        Instant occurredAt
    ) {}

    // ========================================================
    // 11. PAYMENT SERVICE
    // ========================================================

    static class PaymentService
            extends AbstractService<PaymentRequest, PaymentResult> {

        private final Map<String, PaymentResult> payments =
            new HashMap<>();

        PaymentService(ServiceContract contract) {
            super(contract);
        }

        @Override
        protected synchronized PaymentResult execute(
            PaymentRequest request,
            RequestContext context
        ) {
            if (
                request.amount() <= 0 ||
                request.amount() > 100000
            ) {
                throw new ValidationException(
                    "Payment amount rejected"
                );
            }

            PaymentResult existing =
                payments.get(request.orderId());

            if (existing != null) {
                return existing;
            }

            PaymentResult result = new PaymentResult(
                UUID.randomUUID().toString(),
                true
            );

            payments.put(request.orderId(), result);

            return result;
        }

        synchronized boolean refund(String orderId) {
            return payments.remove(orderId) != null;
        }

        synchronized boolean hasPayment(String orderId) {
            return payments.containsKey(orderId);
        }
    }

    // ========================================================
    // 12. INVENTORY SERVICE
    // ========================================================

    static class InventoryService
            extends AbstractService<InventoryRequest, InventoryResult> {

        private final Map<String, Integer> stock =
            new HashMap<>();

        private final Map<
            String,
            Map.Entry<String, Integer>
        > reservations = new HashMap<>();

        InventoryService(ServiceContract contract) {
            super(contract);

            stock.put("LAPTOP", 10);
            stock.put("PHONE", 20);
            stock.put("TABLET", 5);
        }

        @Override
        protected synchronized InventoryResult execute(
            InventoryRequest request,
            RequestContext context
        ) {
            if (request.quantity() <= 0) {
                throw new ValidationException(
                    "Invalid quantity"
                );
            }

            if (reservations.containsKey(request.orderId())) {
                return new InventoryResult(
                    true,
                    stock.get(request.product())
                );
            }

            Integer available = stock.get(request.product());

            if (available == null) {
                throw new ValidationException(
                    "Unknown product"
                );
            }

            if (available < request.quantity()) {
                throw new MicroserviceException(
                    "Insufficient inventory"
                );
            }

            int remaining = available - request.quantity();

            stock.put(request.product(), remaining);

            reservations.put(
                request.orderId(),
                Map.entry(
                    request.product(),
                    request.quantity()
                )
            );

            return new InventoryResult(true, remaining);
        }

        synchronized boolean release(String orderId) {
            var reservation = reservations.remove(orderId);

            if (reservation == null) {
                return false;
            }

            stock.merge(
                reservation.getKey(),
                reservation.getValue(),
                Integer::sum
            );

            return true;
        }

        synchronized int available(String product) {
            return stock.getOrDefault(product, 0);
        }
    }

    // ========================================================
    // 13. EVENT BUS
    // ========================================================

    static class EventBus {

        private final Deque<DomainEvent> queue =
            new ArrayDeque<>();

        private final Set<String> processed =
            new HashSet<>();

        private final List<DomainEvent> deadLetters =
            new ArrayList<>();

        private final Map<
            EventType,
            List<java.util.function.Consumer<DomainEvent>>
        > subscribers = new HashMap<>();

        synchronized void subscribe(
            EventType type,
            java.util.function.Consumer<DomainEvent> handler
        ) {
            subscribers.computeIfAbsent(
                type,
                key -> new ArrayList<>()
            ).add(handler);
        }

        synchronized void publish(DomainEvent event) {
            queue.addLast(event);
        }

        synchronized int process() {
            int count = 0;

            while (!queue.isEmpty()) {
                DomainEvent event = queue.removeFirst();

                if (processed.contains(event.eventId())) {
                    continue;
                }

                boolean failed = false;

                for (
                    var subscriber :
                    subscribers.getOrDefault(
                        event.type(),
                        List.of()
                    )
                ) {
                    try {
                        subscriber.accept(event);
                    } catch (RuntimeException error) {
                        deadLetters.add(event);
                        failed = true;
                        break;
                    }
                }

                if (!failed) {
                    processed.add(event.eventId());
                }

                count++;
            }

            return count;
        }

        synchronized int deadLetterCount() {
            return deadLetters.size();
        }
    }

    // ========================================================
    // 14. ORDER AGGREGATE
    // ========================================================

    static class Order {

        private final String id = UUID.randomUUID().toString();
        private final String correlationId =
            UUID.randomUUID().toString();

        private final OrderRequest request;
        private OrderStatus status = OrderStatus.PENDING;

        Order(OrderRequest request) {
            this.request = request;
        }

        String id() {
            return id;
        }

        String correlationId() {
            return correlationId;
        }

        OrderRequest request() {
            return request;
        }

        OrderStatus status() {
            return status;
        }

        void transition(OrderStatus next) {
            boolean valid = switch (status) {
                case PENDING ->
                    next == OrderStatus.PAYMENT_AUTHORIZED ||
                    next == OrderStatus.FAILED;

                case PAYMENT_AUTHORIZED ->
                    next == OrderStatus.INVENTORY_RESERVED ||
                    next == OrderStatus.FAILED;

                case INVENTORY_RESERVED ->
                    next == OrderStatus.COMPLETED ||
                    next == OrderStatus.FAILED;

                case COMPLETED, FAILED -> false;
            };

            if (!valid) {
                throw new MicroserviceException(
                    "Invalid order transition: " +
                    status + " -> " + next
                );
            }

            status = next;
        }
    }

    // ========================================================
    // 15. SAGA ORCHESTRATOR
    // ========================================================

    static class OrderService {

        private final ServiceClient client;
        private final InventoryService inventory;
        private final PaymentService payment;
        private final EventBus bus;

        private final Map<String, Order> orders =
            new LinkedHashMap<>();

        OrderService(
            ServiceClient client,
            InventoryService inventory,
            PaymentService payment,
            EventBus bus
        ) {
            this.client = client;
            this.inventory = inventory;
            this.payment = payment;
            this.bus = bus;
        }

        Order createOrder(OrderRequest request) {
            Order order = new Order(request);

            orders.put(order.id(), order);

            publish(
                EventType.ORDER_CREATED,
                order
            );

            return order;
        }

        Order process(Order order) {
            boolean paymentDone = false;
            boolean inventoryDone = false;

            RequestContext context = new RequestContext(
                order.correlationId(),
                order.correlationId(),
                "order-service"
            );

            try {
                var paymentResult = client.call(
                    "payment",
                    new PaymentRequest(
                        order.id(),
                        order.request().amount()
                    ),
                    context
                );

                if (!paymentResult.data().authorized()) {
                    throw new MicroserviceException(
                        "Payment declined"
                    );
                }

                paymentDone = true;

                order.transition(
                    OrderStatus.PAYMENT_AUTHORIZED
                );

                publish(
                    EventType.PAYMENT_AUTHORIZED,
                    order
                );

                var inventoryResult = client.call(
                    "inventory",
                    new InventoryRequest(
                        order.id(),
                        order.request().product(),
                        order.request().quantity()
                    ),
                    context
                );

                if (!inventoryResult.data().reserved()) {
                    throw new MicroserviceException(
                        "Inventory reservation rejected"
                    );
                }

                inventoryDone = true;

                order.transition(
                    OrderStatus.INVENTORY_RESERVED
                );

                order.transition(OrderStatus.COMPLETED);

                publish(
                    EventType.ORDER_COMPLETED,
                    order
                );

            } catch (RuntimeException error) {
                if (inventoryDone) {
                    inventory.release(order.id());
                }

                if (paymentDone) {
                    payment.refund(order.id());
                }

                if (
                    order.status() != OrderStatus.COMPLETED &&
                    order.status() != OrderStatus.FAILED
                ) {
                    order.transition(OrderStatus.FAILED);
                }

                publish(
                    EventType.ORDER_FAILED,
                    order
                );
            }

            return order;
        }

        private void publish(
            EventType type,
            Order order
        ) {
            bus.publish(new DomainEvent(
                UUID.randomUUID().toString(),
                type,
                order.id(),
                order.correlationId(),
                Instant.now()
            ));
        }

        Map<String, Order> orders() {
            return Collections.unmodifiableMap(orders);
        }
    }

    // ========================================================
    // 16. APPLICATION
    // ========================================================

    public static void main(String[] args) {
        ServiceRegistry registry = new ServiceRegistry();

        PaymentService payment = new PaymentService(
            new ServiceContract(
                "payment",
                "v1",
                "/api/v1/payments",
                "Payment Team",
                Duration.ofSeconds(2)
            )
        );

        InventoryService inventory = new InventoryService(
            new ServiceContract(
                "inventory",
                "v1",
                "/api/v1/reservations",
                "Inventory Team",
                Duration.ofSeconds(2)
            )
        );

        registry.register(payment);
        registry.register(inventory);

        ServiceClient client = new ServiceClient(
            registry,
            new RetryPolicy(2, 50, 2)
        );

        EventBus bus = new EventBus();

        List<String> completedOrders = new ArrayList<>();

        bus.subscribe(
            EventType.ORDER_COMPLETED,
            event -> completedOrders.add(
                event.aggregateId()
            )
        );

        OrderService orderService = new OrderService(
            client,
            inventory,
            payment,
            bus
        );

        try {
            System.out.println(
                "\nMICROSERVICES ENTERPRISE SIMULATOR"
            );

            System.out.println("\n1. Service registry");
            System.out.println(registry.healthReport());

            System.out.println("\n2. Successful order");

            Order successful = orderService.createOrder(
                new OrderRequest(
                    "LAPTOP",
                    2,
                    75000
                )
            );

            orderService.process(successful);

            System.out.println(
                successful.id() + " " + successful.status()
            );

            if (successful.status() != OrderStatus.COMPLETED) {
                throw new MicroserviceException(
                    "Successful order assertion failed"
                );
            }

            System.out.println("\n3. Failed order");

            Order failed = orderService.createOrder(
                new OrderRequest(
                    "TABLET",
                    50,
                    5000
                )
            );

            orderService.process(failed);

            System.out.println(
                failed.id() + " " + failed.status()
            );

            if (failed.status() != OrderStatus.FAILED) {
                throw new MicroserviceException(
                    "Failed order assertion failed"
                );
            }

            System.out.println("\n4. Event delivery");

            System.out.println(
                "Events processed: " + bus.process()
            );

            System.out.println(
                "Completed notifications: " +
                completedOrders.size()
            );

            System.out.println("\n5. Idempotency");

            RequestContext context =
                RequestContext.create("test");

            InventoryRequest duplicate =
                new InventoryRequest(
                    "order-idempotent",
                    "PHONE",
                    2
                );

            client.call(
                "inventory",
                duplicate,
                context
            );

            client.call(
                "inventory",
                duplicate,
                context
            );

            if (inventory.available("PHONE") != 18) {
                throw new MicroserviceException(
                    "Idempotency assertion failed"
                );
            }

            System.out.println(
                "Phone stock after duplicate request: " +
                inventory.available("PHONE")
            );

            System.out.println("\n6. Service metrics");

            System.out.println("Payment: " + payment.metrics());
            System.out.println("Inventory: " + inventory.metrics());

            System.out.println("\nAll assertions passed.");

        } finally {
            client.shutdown();
        }
    }
}
