import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;

/*
 * Event-Driven Architecture
 *
 * Enterprise event-processing model using Java 17.
 *
 * Includes:
 * - Immutable event records
 * - Producer and consumer interfaces
 * - Topic-based routing
 * - Asynchronous dispatch
 * - Consumer groups
 * - Idempotent delivery
 * - Retry policies
 * - Dead-letter queues
 * - Event versioning
 * - Correlation and sequence identifiers
 * - Operational reporting
 *
 * Compile:
 * javac EventDrivenArchitecture.java
 *
 * Run:
 * java EventDrivenArchitecture
 */

public class EventDrivenArchitecture {

    // ========================================================
    // 1. DOMAIN ENUMERATIONS
    // ========================================================

    enum EventType {
        ORDER_CREATED,
        PAYMENT_COMPLETED,
        INVENTORY_RESERVED,
        ORDER_CANCELLED
    }

    enum DeliveryStatus {
        ACKNOWLEDGED,
        FILTERED,
        FAILED,
        DEAD_LETTERED,
        DUPLICATE
    }

    enum OrderState {
        CREATED,
        PAID,
        RESERVED,
        CANCELLED
    }

    // ========================================================
    // 2. DOMAIN EXCEPTIONS
    // ========================================================

    static class EventValidationException
            extends RuntimeException {

        EventValidationException(String message) {
            super(message);
        }
    }

    static class EventDeliveryException
            extends RuntimeException {

        EventDeliveryException(String message) {
            super(message);
        }
    }

    static class InvalidTransitionException
            extends RuntimeException {

        InvalidTransitionException(String message) {
            super(message);
        }
    }

    // ========================================================
    // 3. EVENT ENVELOPE
    // ========================================================

    record DomainEvent(
            String id,
            EventType type,
            String producer,
            String aggregateId,
            Map<String, Object> payload,
            String correlationId,
            int version,
            long sequence,
            Instant occurredAt
    ) {

        DomainEvent {
            Objects.requireNonNull(type);
            Objects.requireNonNull(occurredAt);

            if (id == null || id.isBlank()) {
                throw new EventValidationException(
                        "Event ID is required"
                );
            }

            if (producer == null || producer.isBlank()) {
                throw new EventValidationException(
                        "Producer is required"
                );
            }

            if (aggregateId == null || aggregateId.isBlank()) {
                throw new EventValidationException(
                        "Aggregate ID is required"
                );
            }

            if (correlationId == null || correlationId.isBlank()) {
                throw new EventValidationException(
                        "Correlation ID is required"
                );
            }

            if (version < 1 || sequence < 1) {
                throw new EventValidationException(
                        "Invalid event version or sequence"
                );
            }

            if (payload == null) {
                throw new EventValidationException(
                        "Payload is required"
                );
            }

            payload = Collections.unmodifiableMap(
                    new HashMap<>(payload)
            );
        }
    }

    // ========================================================
    // 4. EVENT FACTORY
    // ========================================================

    static class EventFactory {

        private static final AtomicLong SEQUENCE =
                new AtomicLong();

        static DomainEvent create(
                EventType type,
                String producer,
                String aggregateId,
                Map<String, Object> payload,
                String correlationId
        ) {

            return new DomainEvent(
                    UUID.randomUUID().toString(),
                    type,
                    producer,
                    aggregateId,
                    payload,
                    correlationId == null
                            ? UUID.randomUUID().toString()
                            : correlationId,
                    1,
                    SEQUENCE.incrementAndGet(),
                    Instant.now()
            );
        }
    }

    // ========================================================
    // 5. DELIVERY TYPES
    // ========================================================

    record DeliveryResult(
            String consumer,
            String eventId,
            DeliveryStatus status,
            int attempts,
            String message
    ) {}

    record DeadLetter(
            DomainEvent event,
            String consumer,
            int attempts,
            String reason,
            Instant failedAt
    ) {}

    // ========================================================
    // 6. CONSUMER CONTRACT
    // ========================================================

    interface EventConsumer {

        String name();

        boolean supports(DomainEvent event);

        void handle(DomainEvent event) throws Exception;

        default int maxRetries() {
            return 2;
        }
    }

    // ========================================================
    // 7. CONSUMER GROUP
    // ========================================================

    static class ConsumerGroup implements EventConsumer {

        private final String name;

        private final List<EventConsumer> members =
                new ArrayList<>();

        private int nextMember = 0;

        ConsumerGroup(String name) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(
                        "Group name is required"
                );
            }

            this.name = name;
        }

        void addMember(EventConsumer consumer) {
            Objects.requireNonNull(consumer);

            if (members.stream().anyMatch(
                    member -> member.name().equals(
                            consumer.name()
                    )
            )) {
                throw new IllegalArgumentException(
                        "Duplicate consumer group member"
                );
            }

            members.add(consumer);
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public boolean supports(DomainEvent event) {
            return members.stream().anyMatch(
                    member -> member.supports(event)
            );
        }

        @Override
        public synchronized void handle(
                DomainEvent event
        ) throws Exception {

            if (members.isEmpty()) {
                throw new EventDeliveryException(
                        "Consumer group is empty"
                );
            }

            // Round-robin dispatch selects one group member.
            int count = members.size();

            for (int i = 0; i < count; i++) {
                int index = nextMember % count;
                nextMember++;

                EventConsumer selected = members.get(index);

                if (selected.supports(event)) {
                    selected.handle(event);
                    return;
                }
            }

            throw new EventDeliveryException(
                    "No eligible group member"
            );
        }
    }

    // ========================================================
    // 8. EVENT BROKER
    // ========================================================

    static class EventBroker implements AutoCloseable {

        private final Map<EventType, List<EventConsumer>>
                subscriptions = new HashMap<>();

        private final Set<String> publishedIds =
                new HashSet<>();

        private final Map<String, Set<String>>
                processedByConsumer = new HashMap<>();

        private final List<DomainEvent> eventLog =
                Collections.synchronizedList(
                        new ArrayList<>()
                );

        private final Deque<DeadLetter> deadLetters =
                new ArrayDeque<>();

        private final ExecutorService executor =
                Executors.newFixedThreadPool(4);

        private final AtomicLong published =
                new AtomicLong();

        private final AtomicLong delivered =
                new AtomicLong();

        private final AtomicLong processed =
                new AtomicLong();

        private final AtomicLong failures =
                new AtomicLong();

        private final AtomicLong retries =
                new AtomicLong();

        private final AtomicLong duplicates =
                new AtomicLong();

        private final AtomicLong deadLettered =
                new AtomicLong();

        synchronized void subscribe(
                EventType type,
                EventConsumer consumer
        ) {

            Objects.requireNonNull(type);
            Objects.requireNonNull(consumer);

            List<EventConsumer> list =
                    subscriptions.computeIfAbsent(
                            type,
                            key -> new ArrayList<>()
                    );

            if (list.stream().anyMatch(
                    item -> item.name().equals(
                            consumer.name()
                    )
            )) {
                throw new IllegalArgumentException(
                        "Consumer already subscribed"
                );
            }

            list.add(consumer);

            System.out.println(
                    "[SUBSCRIPTION] "
                            + consumer.name()
                            + " -> "
                            + type
            );
        }

        CompletableFuture<List<DeliveryResult>> publish(
                DomainEvent event
        ) {

            Objects.requireNonNull(event);

            List<EventConsumer> consumers;

            synchronized (this) {

                if (!publishedIds.add(event.id())) {
                    duplicates.incrementAndGet();

                    return CompletableFuture.completedFuture(
                            List.of()
                    );
                }

                eventLog.add(event);
                published.incrementAndGet();

                consumers = List.copyOf(
                        subscriptions.getOrDefault(
                                event.type(),
                                List.of()
                        )
                );
            }

            System.out.println(
                    "[PUBLISHED] "
                            + event.type()
                            + " | "
                            + event.aggregateId()
            );

            List<CompletableFuture<DeliveryResult>> tasks =
                    consumers.stream()
                            .map(consumer ->
                                    CompletableFuture.supplyAsync(
                                            () -> deliver(
                                                    event,
                                                    consumer
                                            ),
                                            executor
                                    )
                            )
                            .toList();

            return CompletableFuture.allOf(
                    tasks.toArray(
                            new CompletableFuture[0]
                    )
            ).thenApply(ignored ->
                    tasks.stream()
                            .map(CompletableFuture::join)
                            .toList()
            );
        }

        private DeliveryResult deliver(
                DomainEvent event,
                EventConsumer consumer
        ) {

            delivered.incrementAndGet();

            if (!consumer.supports(event)) {
                return new DeliveryResult(
                        consumer.name(),
                        event.id(),
                        DeliveryStatus.FILTERED,
                        0,
                        "Consumer filter rejected event"
                );
            }

            Set<String> processedEvents =
                    processedByConsumer.computeIfAbsent(
                            consumer.name(),
                            key -> ConcurrentSet.create()
                    );

            if (processedEvents.contains(event.id())) {
                duplicates.incrementAndGet();

                return new DeliveryResult(
                        consumer.name(),
                        event.id(),
                        DeliveryStatus.DUPLICATE,
                        0,
                        "Duplicate delivery ignored"
                );
            }

            int attempts = 0;

            while (attempts <= consumer.maxRetries()) {
                attempts++;

                try {
                    consumer.handle(event);

                    processedEvents.add(event.id());
                    processed.incrementAndGet();

                    return new DeliveryResult(
                            consumer.name(),
                            event.id(),
                            DeliveryStatus.ACKNOWLEDGED,
                            attempts,
                            "Successfully processed"
                    );

                } catch (Exception error) {
                    failures.incrementAndGet();

                    System.err.println(
                            "[DELIVERY ERROR] "
                                    + consumer.name()
                                    + ": "
                                    + error.getMessage()
                    );

                    if (attempts <= consumer.maxRetries()) {
                        retries.incrementAndGet();

                        try {
                            Thread.sleep(
                                    Math.min(
                                            100L * (1L << (
                                                    attempts - 1
                                            )),
                                            1000L
                                    )
                            );
                        } catch (InterruptedException interrupted) {
                            Thread.currentThread().interrupt();
                            break;
                        }
                    }
                }
            }

            synchronized (deadLetters) {
                deadLetters.addLast(
                        new DeadLetter(
                                event,
                                consumer.name(),
                                attempts,
                                "Retry limit exceeded",
                                Instant.now()
                        )
                );
            }

            deadLettered.incrementAndGet();

            return new DeliveryResult(
                    consumer.name(),
                    event.id(),
                    DeliveryStatus.DEAD_LETTERED,
                    attempts,
                    "Sent to dead-letter queue"
            );
        }

        List<DomainEvent> events() {
            synchronized (eventLog) {
                return List.copyOf(eventLog);
            }
        }

        List<DeadLetter> deadLetterSnapshot() {
            synchronized (deadLetters) {
                return List.copyOf(deadLetters);
            }
        }

        void printMetrics() {
            System.out.println("\nBROKER METRICS");

            System.out.println(
                    "Published: " + published.get()
            );

            System.out.println(
                    "Delivered: " + delivered.get()
            );

            System.out.println(
                    "Processed: " + processed.get()
            );

            System.out.println(
                    "Failures: " + failures.get()
            );

            System.out.println(
                    "Retries: " + retries.get()
            );

            System.out.println(
                    "Duplicates: " + duplicates.get()
            );

            System.out.println(
                    "Dead-lettered: " + deadLettered.get()
            );
        }

        @Override
        public void close() {
            executor.shutdown();

            try {
                if (!executor.awaitTermination(
                        10,
                        TimeUnit.SECONDS
                )) {
                    executor.shutdownNow();
                }
            } catch (InterruptedException error) {
                executor.shutdownNow();
                Thread.currentThread().interrupt();
            }
        }
    }

    // ========================================================
    // 9. THREAD-SAFE SET FACTORY
    // ========================================================

    static class ConcurrentSet {

        static Set<String> create() {
            return java.util.concurrent.ConcurrentHashMap
                    .newKeySet();
        }
    }

    // ========================================================
    // 10. ORDER STATE MACHINE
    // ========================================================

    static class OrderAggregate {

        private final String orderId;

        private OrderState state = OrderState.CREATED;

        OrderAggregate(String orderId) {
            if (orderId == null || orderId.isBlank()) {
                throw new IllegalArgumentException(
                        "Order ID is required"
                );
            }

            this.orderId = orderId;
        }

        synchronized void apply(EventType eventType) {

            switch (eventType) {

                case PAYMENT_COMPLETED -> {
                    requireState(OrderState.CREATED);
                    state = OrderState.PAID;
                }

                case INVENTORY_RESERVED -> {
                    requireState(OrderState.PAID);
                    state = OrderState.RESERVED;
                }

                case ORDER_CANCELLED -> {
                    if (state == OrderState.RESERVED) {
                        throw new InvalidTransitionException(
                                "Reserved order cannot be cancelled "
                                        + "by this workflow"
                        );
                    }

                    state = OrderState.CANCELLED;
                }

                default -> throw new InvalidTransitionException(
                        "Unsupported state transition event"
                );
            }
        }

        private void requireState(OrderState expected) {
            if (state != expected) {
                throw new InvalidTransitionException(
                        "Expected "
                                + expected
                                + " but found "
                                + state
                );
            }
        }

        OrderState state() {
            return state;
        }

        String orderId() {
            return orderId;
        }
    }

    // ========================================================
    // 11. PRODUCER
    // ========================================================

    interface EventProducer {
        DomainEvent createOrder(
                String orderId,
                String customerId,
                double amount
        );
    }

    static class OrderProducer implements EventProducer {

        private final EventBroker broker;

        OrderProducer(EventBroker broker) {
            this.broker = broker;
        }

        @Override
        public DomainEvent createOrder(
                String orderId,
                String customerId,
                double amount
        ) {

            if (orderId == null || orderId.isBlank()
                    || customerId == null
                    || customerId.isBlank()) {
                throw new EventValidationException(
                        "Order and customer IDs are required"
                );
            }

            if (!Double.isFinite(amount) || amount <= 0) {
                throw new EventValidationException(
                        "Order amount must be positive"
                );
            }

            DomainEvent event = EventFactory.create(
                    EventType.ORDER_CREATED,
                    "order-service",
                    orderId,
                    Map.of(
                            "orderId", orderId,
                            "customerId", customerId,
                            "amount", amount,
                            "currency", "INR"
                    ),
                    "CORR-" + orderId
            );

            broker.publish(event).join();

            return event;
        }
    }

    // ========================================================
    // 12. BUSINESS CONSUMERS
    // ========================================================

    static class InventoryService implements EventConsumer {

        private final Map<String, Double> reservations =
                new HashMap<>();

        @Override
        public String name() {
            return "inventory-consumer";
        }

        @Override
        public boolean supports(DomainEvent event) {
            return event.type() == EventType.ORDER_CREATED;
        }

        @Override
        public synchronized void handle(
                DomainEvent event
        ) {

            double amount = ((Number)
                    event.payload().get("amount")).doubleValue();

            if (amount > 100000) {
                throw new EventDeliveryException(
                        "Inventory limit exceeded"
                );
            }

            reservations.putIfAbsent(
                    event.aggregateId(),
                    amount
            );

            System.out.println(
                    "[INVENTORY] Reserved "
                            + event.aggregateId()
            );
        }

        int reservationCount() {
            return reservations.size();
        }
    }

    static class NotificationService implements EventConsumer {

        private final List<String> messages =
                Collections.synchronizedList(
                        new ArrayList<>()
                );

        @Override
        public String name() {
            return "notification-consumer";
        }

        @Override
        public boolean supports(DomainEvent event) {
            return event.type() == EventType.ORDER_CREATED;
        }

        @Override
        public void handle(DomainEvent event) {

            String message =
                    "Order " + event.aggregateId()
                            + " created for "
                            + event.payload().get("customerId");

            messages.add(message);

            System.out.println(
                    "[NOTIFICATION] " + message
            );
        }

        int notificationCount() {
            return messages.size();
        }
    }

    static class AnalyticsService implements EventConsumer {

        private double totalRevenue = 0;
        private long orderCount = 0;

        @Override
        public String name() {
            return "analytics-consumer";
        }

        @Override
        public boolean supports(DomainEvent event) {
            return event.type() == EventType.ORDER_CREATED;
        }

        @Override
        public synchronized void handle(DomainEvent event) {

            double amount = ((Number)
                    event.payload().get("amount")).doubleValue();

            totalRevenue += amount;
            orderCount++;
        }

        synchronized double averageOrderValue() {
            return orderCount == 0
                    ? 0
                    : totalRevenue / orderCount;
        }

        synchronized double totalRevenue() {
            return totalRevenue;
        }

        synchronized long orderCount() {
            return orderCount;
        }
    }

    // ========================================================
    // 13. APPLICATION ENTRY POINT
    // ========================================================

    public static void main(String[] args) {

        try (EventBroker broker = new EventBroker()) {

            InventoryService inventory =
                    new InventoryService();

            NotificationService notifications =
                    new NotificationService();

            AnalyticsService analytics =
                    new AnalyticsService();

            broker.subscribe(
                    EventType.ORDER_CREATED,
                    inventory
            );

            broker.subscribe(
                    EventType.ORDER_CREATED,
                    notifications
            );

            broker.subscribe(
                    EventType.ORDER_CREATED,
                    analytics
            );

            OrderProducer producer =
                    new OrderProducer(broker);

            System.out.println(
                    "\nEVENT-DRIVEN ENTERPRISE APPLICATION\n"
            );

            producer.createOrder(
                    "ORD-4001",
                    "CUST-101",
                    12000
            );

            producer.createOrder(
                    "ORD-4002",
                    "CUST-102",
                    18000
            );

            producer.createOrder(
                    "ORD-4003",
                    "CUST-103",
                    25000
            );

            // Failure scenario.
            producer.createOrder(
                    "ORD-4004",
                    "CUST-104",
                    150000
            );

            System.out.println("\nAPPLICATION REPORT");

            System.out.println(
                    "Inventory reservations: "
                            + inventory.reservationCount()
            );

            System.out.println(
                    "Notifications: "
                            + notifications.notificationCount()
            );

            System.out.println(
                    "Analytics order count: "
                            + analytics.orderCount()
            );

            System.out.println(
                    "Revenue: "
                            + analytics.totalRevenue()
            );

            System.out.println(
                    "Average order: "
                            + analytics.averageOrderValue()
            );

            broker.printMetrics();

            System.out.println("\nDEAD LETTER QUEUE");

            for (DeadLetter item : broker.deadLetterSnapshot()) {
                System.out.println(
                        item.event().aggregateId()
                                + " | "
                                + item.consumer()
                                + " | "
                                + item.reason()
                );
            }

            System.out.println("\nEVENT HISTORY");

            for (DomainEvent event : broker.events()) {
                System.out.println(
                        event.sequence()
                                + " | "
                                + event.type()
                                + " | "
                                + event.aggregateId()
                );
            }

            // State-machine validation.
            OrderAggregate order =
                    new OrderAggregate("ORD-5001");

            order.apply(EventType.PAYMENT_COMPLETED);
            order.apply(EventType.INVENTORY_RESERVED);

            System.out.println(
                    "\nOrder state: " + order.state()
            );

            try {
                order.apply(EventType.PAYMENT_COMPLETED);
            } catch (InvalidTransitionException error) {
                System.out.println(
                        "Expected state error: "
                                + error.getMessage()
                );
            }

        } catch (CompletionException error) {
            System.err.println(
                    "Asynchronous processing failed: "
                            + error.getMessage()
            );
        }
    }
}
