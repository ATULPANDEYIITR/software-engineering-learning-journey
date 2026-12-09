import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.locks.ReentrantLock;
import java.util.function.Supplier;

/*
 * Distributed Systems Project
 *
 * Enterprise multi-service transaction application.
 *
 * Components:
 * - API Gateway
 * - Order Management
 * - Inventory Management
 * - Payment Processing
 * - Event Messaging
 * - Saga Coordinator
 * - Transactional Outbox
 * - Circuit Breaker
 * - Idempotency Management
 * - Operational Monitoring
 *
 * Java 17, standard library only.
 *
 * Compile: javac DistributedApplication.java
 * Run: java DistributedApplication
 */

public class DistributedApplication {

    // --------------------------------------------------
    // Domain exceptions
    // --------------------------------------------------

    static class DomainException extends RuntimeException {
        private final String code;

        DomainException(String code, String message) {
            super(message);
            this.code = code;
        }

        String code() {
            return code;
        }
    }

    static class ValidationException extends DomainException {
        ValidationException(String message) {
            super("VALIDATION_ERROR", message);
        }
    }

    static class ServiceException extends DomainException {
        ServiceException(String message) {
            super("SERVICE_ERROR", message);
        }
    }

    static class ConflictException extends DomainException {
        ConflictException(String message) {
            super("CONFLICT", message);
        }
    }


    // --------------------------------------------------
    // Enumerations
    // --------------------------------------------------

    enum OrderStatus {
        PENDING,
        CONFIRMED,
        CANCELLED
    }

    enum PaymentStatus {
        COMPLETED,
        REFUNDED
    }

    enum ReservationStatus {
        RESERVED,
        RELEASED
    }

    enum EventStatus {
        PENDING,
        PUBLISHED
    }

    enum CircuitState {
        CLOSED,
        OPEN,
        HALF_OPEN
    }


    // --------------------------------------------------
    // Immutable domain records
    // --------------------------------------------------

    record Product(
        String productId,
        BigDecimal price,
        int initialStock
    ) {
        Product {
            validateText(productId, "productId");

            if (
                price == null ||
                price.signum() <= 0 ||
                initialStock < 0
            ) {
                throw new ValidationException(
                    "Invalid product definition"
                );
            }
        }
    }

    record OrderRequest(
        String customerId,
        String productId,
        int quantity,
        String idempotencyKey
    ) {
        OrderRequest {
            validateText(customerId, "customerId");
            validateText(productId, "productId");
            validateText(idempotencyKey, "idempotencyKey");

            if (quantity < 1 || quantity > 100) {
                throw new ValidationException(
                    "Quantity must be between 1 and 100"
                );
            }
        }
    }

    record Order(
        String orderId,
        String customerId,
        String productId,
        int quantity,
        BigDecimal amount,
        OrderStatus status,
        Instant createdAt
    ) {
        Order withStatus(OrderStatus newStatus) {
            return new Order(
                orderId,
                customerId,
                productId,
                quantity,
                amount,
                newStatus,
                createdAt
            );
        }
    }

    record Payment(
        String paymentId,
        String orderId,
        BigDecimal amount,
        PaymentStatus status
    ) {
        Payment withStatus(PaymentStatus newStatus) {
            return new Payment(
                paymentId,
                orderId,
                amount,
                newStatus
            );
        }
    }

    record Reservation(
        String orderId,
        String productId,
        int quantity,
        ReservationStatus status
    ) {
        Reservation withStatus(ReservationStatus newStatus) {
            return new Reservation(
                orderId,
                productId,
                quantity,
                newStatus
            );
        }
    }

    record DomainEvent(
        String eventId,
        String eventType,
        String aggregateId,
        Map<String, String> attributes,
        Instant createdAt
    ) {
        DomainEvent {
            attributes = Map.copyOf(attributes);
        }
    }

    record OutboxEntry(
        DomainEvent event,
        EventStatus status,
        int attempts
    ) {
        OutboxEntry published() {
            return new OutboxEntry(
                event,
                EventStatus.PUBLISHED,
                attempts + 1
            );
        }
    }


    // --------------------------------------------------
    // Validation utilities
    // --------------------------------------------------

    static void validateText(String value, String field) {
        if (
            value == null ||
            value.isBlank() ||
            value.length() > 200
        ) {
            throw new ValidationException(
                "Invalid " + field
            );
        }
    }


    // --------------------------------------------------
    // Transactional outbox
    // --------------------------------------------------

    static final class TransactionalOutbox {

        private final Map<String, OutboxEntry> entries =
            new ConcurrentHashMap<>();

        private final EventBus eventBus;

        TransactionalOutbox(EventBus eventBus) {
            this.eventBus = eventBus;
        }

        void add(DomainEvent event) {
            entries.putIfAbsent(
                event.eventId(),
                new OutboxEntry(
                    event,
                    EventStatus.PENDING,
                    0
                )
            );
        }

        void relay() {
            for (var entry : entries.entrySet()) {
                OutboxEntry record = entry.getValue();

                if (record.status() == EventStatus.PUBLISHED) {
                    continue;
                }

                eventBus.publish(record.event());

                entries.replace(
                    entry.getKey(),
                    record,
                    record.published()
                );
            }
        }

        long pendingCount() {
            return entries.values()
                .stream()
                .filter(e -> e.status() == EventStatus.PENDING)
                .count();
        }

        int size() {
            return entries.size();
        }
    }


    // --------------------------------------------------
    // Event bus
    // --------------------------------------------------

    static final class EventBus {

        private final Deque<DomainEvent> queue =
            new ArrayDeque<>();

        private final Set<String> processed =
            ConcurrentHashMap.newKeySet();

        private final List<DomainEvent> deadLetters =
            new ArrayList<>();

        private final Map<String, List<EventHandler>> handlers =
            new ConcurrentHashMap<>();

        private final ReentrantLock lock =
            new ReentrantLock();

        interface EventHandler {
            void handle(DomainEvent event);
        }

        void subscribe(
            String eventType,
            EventHandler handler
        ) {
            handlers.computeIfAbsent(
                eventType,
                ignored -> new ArrayList<>()
            ).add(handler);
        }

        void publish(DomainEvent event) {
            lock.lock();

            try {
                queue.addLast(event);
            } finally {
                lock.unlock();
            }
        }

        int consume(int maxAttempts) {
            int completed = 0;

            while (true) {
                DomainEvent event;

                lock.lock();

                try {
                    event = queue.pollFirst();
                } finally {
                    lock.unlock();
                }

                if (event == null) {
                    break;
                }

                if (processed.contains(event.eventId())) {
                    continue;
                }

                List<EventHandler> eventHandlers =
                    handlers.getOrDefault(
                        event.eventType(),
                        List.of()
                    );

                boolean failed = false;

                for (EventHandler handler : eventHandlers) {
                    boolean succeeded = false;

                    for (
                        int attempt = 1;
                        attempt <= maxAttempts;
                        attempt++
                    ) {
                        try {
                            handler.handle(event);
                            succeeded = true;
                            break;
                        } catch (RuntimeException exception) {
                            if (attempt == maxAttempts) {
                                failed = true;
                            }
                        }
                    }

                    if (!succeeded) {
                        failed = true;
                    }
                }

                if (failed) {
                    lock.lock();

                    try {
                        deadLetters.add(event);
                    } finally {
                        lock.unlock();
                    }
                } else {
                    processed.add(event.eventId());
                    completed++;
                }
            }

            return completed;
        }

        int deadLetterCount() {
            lock.lock();

            try {
                return deadLetters.size();
            } finally {
                lock.unlock();
            }
        }

        int queueSize() {
            lock.lock();

            try {
                return queue.size();
            } finally {
                lock.unlock();
            }
        }
    }


    // --------------------------------------------------
    // Circuit breaker
    // --------------------------------------------------

    static final class CircuitBreaker {

        private final int threshold;
        private final long resetMillis;

        private int failures;
        private long openedAt;
        private CircuitState state = CircuitState.CLOSED;

        private boolean probeRunning;

        CircuitBreaker(int threshold, long resetMillis) {
            if (threshold < 1 || resetMillis < 1) {
                throw new ValidationException(
                    "Invalid circuit breaker configuration"
                );
            }

            this.threshold = threshold;
            this.resetMillis = resetMillis;
        }

        synchronized <T> T execute(Supplier<T> operation) {
            if (state == CircuitState.OPEN) {
                if (System.currentTimeMillis() - openedAt <
                    resetMillis) {
                    throw new ServiceException(
                        "Circuit breaker is open"
                    );
                }

                state = CircuitState.HALF_OPEN;
            }

            if (
                state == CircuitState.HALF_OPEN &&
                probeRunning
            ) {
                throw new ServiceException(
                    "Recovery probe already running"
                );
            }

            if (state == CircuitState.HALF_OPEN) {
                probeRunning = true;
            }

            try {
                T result = operation.get();

                failures = 0;
                state = CircuitState.CLOSED;

                return result;
            } catch (RuntimeException exception) {
                failures++;

                if (
                    state == CircuitState.HALF_OPEN ||
                    failures >= threshold
                ) {
                    state = CircuitState.OPEN;
                    openedAt = System.currentTimeMillis();
                }

                throw exception;
            } finally {
                probeRunning = false;
            }
        }

        synchronized CircuitState state() {
            return state;
        }
    }


    // --------------------------------------------------
    // Inventory service
    // --------------------------------------------------

    static final class InventoryService {

        private final Map<String, Integer> stock =
            new ConcurrentHashMap<>();

        private final Map<String, Reservation> reservations =
            new ConcurrentHashMap<>();

        private final Map<String, Product> catalog;

        private final TransactionalOutbox outbox;

        private final Map<String, ReentrantLock> productLocks =
            new ConcurrentHashMap<>();

        InventoryService(
            Map<String, Product> catalog,
            TransactionalOutbox outbox
        ) {
            this.catalog = Map.copyOf(catalog);
            this.outbox = outbox;

            catalog.forEach((id, product) ->
                stock.put(id, product.initialStock())
            );
        }

        Reservation reserve(Order order) {
            ReentrantLock productLock =
                productLocks.computeIfAbsent(
                    order.productId(),
                    ignored -> new ReentrantLock()
                );

            productLock.lock();

            try {
                Reservation existing =
                    reservations.get(order.orderId());

                if (existing != null) {
                    return existing;
                }

                if (!catalog.containsKey(order.productId())) {
                    throw new DomainException(
                        "NOT_FOUND",
                        "Product not found"
                    );
                }

                int available = stock.get(order.productId());

                if (available < order.quantity()) {
                    throw new ConflictException(
                        "Insufficient stock"
                    );
                }

                stock.put(
                    order.productId(),
                    available - order.quantity()
                );

                Reservation reservation = new Reservation(
                    order.orderId(),
                    order.productId(),
                    order.quantity(),
                    ReservationStatus.RESERVED
                );

                reservations.put(
                    order.orderId(),
                    reservation
                );

                outbox.add(new DomainEvent(
                    UUID.randomUUID().toString(),
                    "InventoryReserved",
                    order.orderId(),
                    Map.of(
                        "productId", order.productId(),
                        "quantity",
                        Integer.toString(order.quantity())
                    ),
                    Instant.now()
                ));

                return reservation;
            } finally {
                productLock.unlock();
            }
        }

        boolean release(String orderId) {
            Reservation reservation = reservations.get(orderId);

            if (
                reservation == null ||
                reservation.status() == ReservationStatus.RELEASED
            ) {
                return false;
            }

            ReentrantLock productLock =
                productLocks.get(reservation.productId());

            productLock.lock();

            try {
                Reservation current = reservations.get(orderId);

                if (
                    current.status() == ReservationStatus.RELEASED
                ) {
                    return false;
                }

                stock.merge(
                    current.productId(),
                    current.quantity(),
                    Integer::sum
                );

                reservations.put(
                    orderId,
                    current.withStatus(ReservationStatus.RELEASED)
                );

                outbox.add(new DomainEvent(
                    UUID.randomUUID().toString(),
                    "InventoryReleased",
                    orderId,
                    Map.of("productId", current.productId()),
                    Instant.now()
                ));

                return true;
            } finally {
                productLock.unlock();
            }
        }

        int availableStock(String productId) {
            Integer value = stock.get(productId);

            if (value == null) {
                throw new DomainException(
                    "NOT_FOUND",
                    "Product not found"
                );
            }

            return value;
        }
    }


    // --------------------------------------------------
    // Payment service
    // --------------------------------------------------

    static final class PaymentService {

        private final Map<String, Payment> payments =
            new ConcurrentHashMap<>();

        private final Map<String, String> paymentByOrder =
            new ConcurrentHashMap<>();

        private final TransactionalOutbox outbox;

        private final CircuitBreaker breaker =
            new CircuitBreaker(3, 3000);

        private volatile boolean providerAvailable = true;

        PaymentService(TransactionalOutbox outbox) {
            this.outbox = outbox;
        }

        void setProviderAvailable(boolean available) {
            providerAvailable = available;
        }

        Payment charge(Order order) {
            String existingId =
                paymentByOrder.get(order.orderId());

            if (existingId != null) {
                Payment existing = payments.get(existingId);

                if (
                    existing.amount().compareTo(order.amount()) != 0
                ) {
                    throw new ConflictException(
                        "Payment idempotency conflict"
                    );
                }

                return existing;
            }

            return breaker.execute(() -> {
                if (!providerAvailable) {
                    throw new ServiceException(
                        "Payment provider unavailable"
                    );
                }

                Payment payment = new Payment(
                    UUID.randomUUID().toString(),
                    order.orderId(),
                    order.amount(),
                    PaymentStatus.COMPLETED
                );

                payments.put(payment.paymentId(), payment);

                paymentByOrder.put(
                    order.orderId(),
                    payment.paymentId()
                );

                outbox.add(new DomainEvent(
                    UUID.randomUUID().toString(),
                    "PaymentCompleted",
                    order.orderId(),
                    Map.of(
                        "paymentId", payment.paymentId(),
                        "amount", payment.amount().toPlainString()
                    ),
                    Instant.now()
                ));

                return payment;
            });
        }

        boolean refund(String orderId) {
            String paymentId = paymentByOrder.get(orderId);

            if (paymentId == null) {
                return false;
            }

            Payment payment = payments.get(paymentId);

            if (payment.status() == PaymentStatus.REFUNDED) {
                return false;
            }

            if (!providerAvailable) {
                throw new ServiceException(
                    "Refund provider unavailable"
                );
            }

            Payment refunded = payment.withStatus(
                PaymentStatus.REFUNDED
            );

            payments.put(paymentId, refunded);

            outbox.add(new DomainEvent(
                UUID.randomUUID().toString(),
                "PaymentRefunded",
                orderId,
                Map.of("paymentId", paymentId),
                Instant.now()
            ));

            return true;
        }

        int paymentCount() {
            return payments.size();
        }

        CircuitState circuitState() {
            return breaker.state();
        }
    }


    // --------------------------------------------------
    // Order service
    // --------------------------------------------------

    static final class OrderService {

        private final Map<String, Order> orders =
            new ConcurrentHashMap<>();

        private final Map<String, String> idempotency =
            new ConcurrentHashMap<>();

        private final Map<String, Product> catalog;

        private final InventoryService inventory;
        private final PaymentService payment;
        private final TransactionalOutbox outbox;

        OrderService(
            Map<String, Product> catalog,
            InventoryService inventory,
            PaymentService payment,
            TransactionalOutbox outbox
        ) {
            this.catalog = Map.copyOf(catalog);
            this.inventory = inventory;
            this.payment = payment;
            this.outbox = outbox;
        }

        synchronized Order create(OrderRequest request) {
            String existingId =
                idempotency.get(request.idempotencyKey());

            if (existingId != null) {
                Order previous = orders.get(existingId);

                if (
                    !previous.customerId().equals(request.customerId()) ||
                    !previous.productId().equals(request.productId()) ||
                    previous.quantity() != request.quantity()
                ) {
                    throw new ConflictException(
                        "Idempotency key reused with different request"
                    );
                }

                return previous;
            }

            Product product = catalog.get(request.productId());

            if (product == null) {
                throw new DomainException(
                    "NOT_FOUND",
                    "Unknown product"
                );
            }

            Order order = new Order(
                UUID.randomUUID().toString(),
                request.customerId(),
                request.productId(),
                request.quantity(),
                product.price().multiply(
                    BigDecimal.valueOf(request.quantity())
                ),
                OrderStatus.PENDING,
                Instant.now()
            );

            orders.put(order.orderId(), order);

            idempotency.put(
                request.idempotencyKey(),
                order.orderId()
            );

            outbox.add(new DomainEvent(
                UUID.randomUUID().toString(),
                "OrderCreated",
                order.orderId(),
                Map.of(
                    "customerId", order.customerId(),
                    "productId", order.productId()
                ),
                Instant.now()
            ));

            return order;
        }

        synchronized Order process(String orderId) {
            Order order = orders.get(orderId);

            if (order == null) {
                throw new DomainException(
                    "NOT_FOUND",
                    "Order not found"
                );
            }

            if (order.status() != OrderStatus.PENDING) {
                return order;
            }

            boolean reserved = false;

            try {
                inventory.reserve(order);
                reserved = true;

                payment.charge(order);

                Order confirmed = order.withStatus(
                    OrderStatus.CONFIRMED
                );

                orders.put(orderId, confirmed);

                outbox.add(new DomainEvent(
                    UUID.randomUUID().toString(),
                    "OrderConfirmed",
                    orderId,
                    Map.of("status", "CONFIRMED"),
                    Instant.now()
                ));

                return confirmed;

            } catch (RuntimeException exception) {
                List<String> compensationFailures =
                    new ArrayList<>();

                try {
                    payment.refund(orderId);
                } catch (RuntimeException compensationError) {
                    compensationFailures.add(
                        compensationError.getMessage()
                    );
                }

                if (reserved) {
                    try {
                        inventory.release(orderId);
                    } catch (RuntimeException compensationError) {
                        compensationFailures.add(
                            compensationError.getMessage()
                        );
                    }
                }

                Order cancelled = order.withStatus(
                    OrderStatus.CANCELLED
                );

                orders.put(orderId, cancelled);

                outbox.add(new DomainEvent(
                    UUID.randomUUID().toString(),
                    "OrderCancelled",
                    orderId,
                    Map.of(
                        "reason", exception.getMessage(),
                        "compensationFailures",
                        String.join("; ", compensationFailures)
                    ),
                    Instant.now()
                ));

                if (!compensationFailures.isEmpty()) {
                    throw new ServiceException(
                        "Compensation requires reconciliation: " +
                        String.join("; ", compensationFailures)
                    );
                }

                return cancelled;
            }
        }

        long count() {
            return orders.size();
        }
    }


    // --------------------------------------------------
    // API gateway
    // --------------------------------------------------

    static final class ApiGateway {

        private final OrderService orders;

        private final Map<String, Deque<Long>> requests =
            new ConcurrentHashMap<>();

        private final int maximumRequests = 20;
        private final long windowMillis = 60_000;

        ApiGateway(OrderService orders) {
            this.orders = orders;
        }

        private synchronized void enforceRateLimit(
            String clientId
        ) {
            long now = System.currentTimeMillis();

            Deque<Long> history = requests.computeIfAbsent(
                clientId,
                ignored -> new ArrayDeque<>()
            );

            while (
                !history.isEmpty() &&
                now - history.peekFirst() >= windowMillis
            ) {
                history.removeFirst();
            }

            if (history.size() >= maximumRequests) {
                throw new DomainException(
                    "RATE_LIMITED",
                    "Client rate limit exceeded"
                );
            }

            history.addLast(now);
        }

        Order submit(
            String clientId,
            OrderRequest request
        ) {
            validateText(clientId, "clientId");

            enforceRateLimit(clientId);

            Order order = orders.create(request);

            return orders.process(order.orderId());
        }
    }


    // --------------------------------------------------
    // Application composition and monitoring
    // --------------------------------------------------

    static final class Application {

        private final EventBus eventBus = new EventBus();

        private final Map<String, Product> catalog =
            Map.of(
                "LAPTOP",
                new Product(
                    "LAPTOP",
                    new BigDecimal("75000.00"),
                    10
                ),
                "PHONE",
                new Product(
                    "PHONE",
                    new BigDecimal("25000.00"),
                    20
                ),
                "TABLET",
                new Product(
                    "TABLET",
                    new BigDecimal("35000.00"),
                    15
                )
            );

        private final TransactionalOutbox outbox =
            new TransactionalOutbox(eventBus);

        private final InventoryService inventory =
            new InventoryService(catalog, outbox);

        private final PaymentService payment =
            new PaymentService(outbox);

        private final OrderService orders =
            new OrderService(
                catalog,
                inventory,
                payment,
                outbox
            );

        private final ApiGateway gateway =
            new ApiGateway(orders);

        Application() {
            eventBus.subscribe(
                "OrderConfirmed",
                event -> System.out.println(
                    "AUDIT: confirmed " + event.aggregateId()
                )
            );

            eventBus.subscribe(
                "OrderCancelled",
                event -> System.out.println(
                    "AUDIT: cancelled " + event.aggregateId()
                )
            );
        }

        void flushEvents() {
            outbox.relay();
            int count = eventBus.consume(3);

            System.out.println(
                "Processed events: " + count
            );
        }

        void printHealth() {
            System.out.println("\nSERVICE HEALTH");

            System.out.println("API Gateway: UP");
            System.out.println("Order Service: UP");
            System.out.println("Inventory Service: UP");
            System.out.println("Payment Service: UP");
            System.out.println("Event Bus: UP");

            System.out.println(
                "Payment circuit: " + payment.circuitState()
            );

            System.out.println(
                "Pending outbox records: " +
                outbox.pendingCount()
            );

            System.out.println(
                "Event queue: " + eventBus.queueSize()
            );

            System.out.println(
                "Dead letters: " + eventBus.deadLetterCount()
            );
        }

        void execute() {
            System.out.println(
                "DISTRIBUTED APPLICATION STARTED"
            );

            OrderRequest firstRequest = new OrderRequest(
                "CUSTOMER-1001",
                "LAPTOP",
                2,
                "REQUEST-001"
            );

            Order first = gateway.submit(
                "CLIENT-01",
                firstRequest
            );

            System.out.println("\nFIRST ORDER");
            System.out.println(first);

            Order duplicate = orders.create(firstRequest);

            if (!duplicate.orderId().equals(first.orderId())) {
                throw new IllegalStateException(
                    "Idempotency test failed"
                );
            }

            payment.setProviderAvailable(false);

            OrderRequest secondRequest = new OrderRequest(
                "CUSTOMER-1002",
                "PHONE",
                1,
                "REQUEST-002"
            );

            Order second = gateway.submit(
                "CLIENT-02",
                secondRequest
            );

            System.out.println("\nFAILED TRANSACTION");
            System.out.println(second);

            payment.setProviderAvailable(true);

            OrderRequest thirdRequest = new OrderRequest(
                "CUSTOMER-1003",
                "TABLET",
                1,
                "REQUEST-003"
            );

            Order third = gateway.submit(
                "CLIENT-03",
                thirdRequest
            );

            System.out.println("\nTHIRD ORDER");
            System.out.println(third);

            flushEvents();

            System.out.println("\nINVENTORY");
            catalog.keySet().forEach(productId ->
                System.out.println(
                    productId + ": " +
                    inventory.availableStock(productId)
                )
            );

            System.out.println("\nPAYMENTS");
            System.out.println(payment.paymentCount());

            System.out.println("\nORDERS");
            System.out.println(orders.count());

            printHealth();

            System.out.println(
                "\nEXECUTION COMPLETED"
            );
        }
    }


    public static void main(String[] args) {
        try {
            new Application().execute();
        } catch (DomainException exception) {
            System.err.println(
                "APPLICATION ERROR [" +
                exception.code() +
                "]: " +
                exception.getMessage()
            );

            System.exit(1);
        } catch (Exception exception) {
            System.err.println(
                "UNEXPECTED ERROR: " +
                exception.getMessage()
            );

            System.exit(1);
        }
    }
}
