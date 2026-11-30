"use strict";

/*
 * Event-Driven Architecture
 *
 * Event producers, topic-based subscriptions, asynchronous
 * consumers, consumer groups, filtering, acknowledgements,
 * retries, dead-letter handling, and event replay.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { randomUUID } = require("node:crypto");
const { EventEmitter } = require("node:events");

// ============================================================
// 1. CONSTANTS AND VALIDATION
// ============================================================

const EventType = Object.freeze({
    ORDER_CREATED: "order.created",
    PAYMENT_COMPLETED: "payment.completed",
    INVENTORY_RESERVED: "inventory.reserved",
    ORDER_CANCELLED: "order.cancelled"
});

const DeliveryStatus = Object.freeze({
    ACKNOWLEDGED: "acknowledged",
    RETRYING: "retrying",
    DEAD_LETTERED: "dead_lettered"
});

class EventValidationError extends Error {}

class ConsumerError extends Error {}

function validateString(value, field) {
    if (typeof value !== "string" || value.trim() === "") {
        throw new EventValidationError(
            `${field} must be a non-empty string`
        );
    }
}

function validatePayload(payload) {
    if (
        payload === null ||
        typeof payload !== "object" ||
        Array.isArray(payload)
    ) {
        throw new EventValidationError(
            "Payload must be a plain object"
        );
    }

    try {
        const serialized = JSON.stringify(payload);

        if (serialized === undefined) {
            throw new Error("Serialization returned undefined");
        }

        return JSON.parse(serialized);
    } catch (error) {
        throw new EventValidationError(
            `Invalid payload: ${error.message}`
        );
    }
}

// ============================================================
// 2. IMMUTABLE EVENT ENVELOPE
// ============================================================

class DomainEvent {
    constructor({
        type,
        producer,
        aggregateId,
        payload,
        correlationId = randomUUID(),
        version = 1
    }) {
        validateString(type, "Event type");
        validateString(producer, "Producer");
        validateString(aggregateId, "Aggregate ID");

        if (!Object.values(EventType).includes(type)) {
            throw new EventValidationError(
                `Unsupported event type: ${type}`
            );
        }

        if (!Number.isInteger(version) || version < 1) {
            throw new EventValidationError(
                "Event version must be a positive integer"
            );
        }

        validateString(correlationId, "Correlation ID");

        this.id = randomUUID();
        this.type = type;
        this.producer = producer;
        this.aggregateId = aggregateId;
        this.payload = validatePayload(payload);
        this.correlationId = correlationId;
        this.version = version;
        this.occurredAt = new Date().toISOString();

        Object.freeze(this.payload);
        Object.freeze(this);
    }

    toJSON() {
        return {
            id: this.id,
            type: this.type,
            producer: this.producer,
            aggregateId: this.aggregateId,
            payload: this.payload,
            correlationId: this.correlationId,
            version: this.version,
            occurredAt: this.occurredAt
        };
    }
}

// ============================================================
// 3. ASYNCHRONOUS MESSAGE BROKER
// ============================================================

class EventBroker extends EventEmitter {
    constructor() {
        super();

        this.topics = new Map();
        this.eventLog = [];
        this.deadLetterQueue = [];

        this.publishedIds = new Set();

        this.metrics = {
            published: 0,
            delivered: 0,
            acknowledged: 0,
            retries: 0,
            failures: 0,
            duplicates: 0,
            deadLettered: 0
        };

        this.maxEventLogSize = 10000;
    }

    subscribe(topic, consumer) {
        validateString(topic, "Topic");

        if (!consumer || typeof consumer.handle !== "function") {
            throw new TypeError("Consumer must implement handle()");
        }

        if (!this.topics.has(topic)) {
            this.topics.set(topic, new Map());
        }

        const subscribers = this.topics.get(topic);

        if (subscribers.has(consumer.name)) {
            throw new Error(
                `Consumer already subscribed: ${consumer.name}`
            );
        }

        subscribers.set(consumer.name, consumer);

        this.emit("subscription.created", {
            topic,
            consumer: consumer.name
        });
    }

    unsubscribe(topic, consumerName) {
        const subscribers = this.topics.get(topic);

        if (!subscribers) return false;

        return subscribers.delete(consumerName);
    }

    async publish(event) {
        if (!(event instanceof DomainEvent)) {
            throw new TypeError(
                "Broker accepts DomainEvent instances only"
            );
        }

        if (this.publishedIds.has(event.id)) {
            this.metrics.duplicates++;

            return {
                eventId: event.id,
                duplicate: true,
                deliveries: []
            };
        }

        this.publishedIds.add(event.id);

        this.eventLog.push(event);

        if (this.eventLog.length > this.maxEventLogSize) {
            this.eventLog.shift();
        }

        this.metrics.published++;

        this.emit("event.published", event.toJSON());

        const subscribers = [
            ...(this.topics.get(event.type)?.values() ?? [])
        ];

        // Promise.allSettled prevents one consumer failure
        // from cancelling deliveries to other consumers.
        const deliveries = await Promise.allSettled(
            subscribers.map(
                consumer => this.deliver(event, consumer)
            )
        );

        return {
            eventId: event.id,
            duplicate: false,
            deliveries
        };
    }

    async deliver(event, consumer) {
        this.metrics.delivered++;

        if (!consumer.matches(event)) {
            return {
                status: "filtered",
                consumer: consumer.name
            };
        }

        const idempotencyKey =
            `${consumer.name}:${event.id}`;

        if (consumer.processed.has(idempotencyKey)) {
            this.metrics.duplicates++;

            return {
                status: "duplicate",
                consumer: consumer.name
            };
        }

        let attempt = 0;

        while (attempt <= consumer.maxRetries) {
            attempt++;

            try {
                await consumer.handle(event);

                consumer.processed.add(idempotencyKey);

                this.metrics.acknowledged++;

                this.emit("event.acknowledged", {
                    eventId: event.id,
                    consumer: consumer.name
                });

                return {
                    status: DeliveryStatus.ACKNOWLEDGED,
                    consumer: consumer.name,
                    attempt
                };
            } catch (error) {
                this.metrics.failures++;

                this.emit("event.failed", {
                    eventId: event.id,
                    consumer: consumer.name,
                    attempt,
                    message: error.message
                });

                if (attempt <= consumer.maxRetries) {
                    this.metrics.retries++;

                    const delay = Math.min(
                        100 * (2 ** (attempt - 1)),
                        2000
                    );

                    await new Promise(resolve =>
                        setTimeout(resolve, delay)
                    );
                }
            }
        }

        const deadLetter = {
            event,
            consumer: consumer.name,
            attempts: attempt,
            failedAt: new Date().toISOString()
        };

        this.deadLetterQueue.push(deadLetter);
        this.metrics.deadLettered++;

        return {
            status: DeliveryStatus.DEAD_LETTERED,
            consumer: consumer.name,
            attempt
        };
    }

    async replayDeadLetters() {
        const pending = [...this.deadLetterQueue];

        this.deadLetterQueue.length = 0;

        const results = [];

        for (const item of pending) {
            const consumer = this.topics
                .get(item.event.type)
                ?.get(item.consumer);

            if (!consumer) {
                this.deadLetterQueue.push(item);
                continue;
            }

            const result = await this.deliver(
                item.event,
                consumer
            );

            results.push(result);
        }

        return results;
    }

    getMetrics() {
        return {
            ...this.metrics,
            storedEvents: this.eventLog.length,
            deadLetterQueueSize: this.deadLetterQueue.length
        };
    }
}

// ============================================================
// 4. CONSUMER GROUP
// ============================================================

class ConsumerGroup {
    constructor(name, members = []) {
        validateString(name, "Consumer group name");

        this.name = name;
        this.members = [...members];
        this.nextIndex = 0;
        this.processed = new Set();
    }

    add(consumer) {
        if (this.members.some(
            member => member.name === consumer.name
        )) {
            throw new Error("Duplicate group member");
        }

        this.members.push(consumer);
    }

    matches(event) {
        return this.members.some(
            member => member.matches(event)
        );
    }

    async handle(event) {
        if (this.members.length === 0) {
            throw new ConsumerError(
                "Consumer group has no active members"
            );
        }

        // Round-robin load distribution.
        for (let i = 0; i < this.members.length; i++) {
            const index = this.nextIndex % this.members.length;
            this.nextIndex++;

            const member = this.members[index];

            if (!member.matches(event)) continue;

            await member.handle(event);
            return;
        }

        throw new ConsumerError(
            "No eligible consumer group member"
        );
    }
}

// ============================================================
// 5. CONSUMER IMPLEMENTATIONS
// ============================================================

class Consumer {
    constructor({
        name,
        handler,
        filter = () => true,
        maxRetries = 3
    }) {
        validateString(name, "Consumer name");

        if (typeof handler !== "function") {
            throw new TypeError("Handler must be a function");
        }

        if (
            !Number.isInteger(maxRetries) ||
            maxRetries < 0
        ) {
            throw new RangeError("Invalid retry count");
        }

        this.name = name;
        this.handler = handler;
        this.filter = filter;
        this.maxRetries = maxRetries;

        this.processed = new Set();
    }

    matches(event) {
        return this.filter(event);
    }

    async handle(event) {
        await this.handler(event);
    }
}

// ============================================================
// 6. PRODUCER
// ============================================================

class OrderProducer {
    constructor(broker) {
        this.broker = broker;
        this.name = "order-service";
    }

    async createOrder(orderId, customerId, amount) {
        validateString(orderId, "Order ID");
        validateString(customerId, "Customer ID");

        if (!Number.isFinite(amount) || amount <= 0) {
            throw new RangeError(
                "Order amount must be positive and finite"
            );
        }

        const event = new DomainEvent({
            type: EventType.ORDER_CREATED,
            producer: this.name,
            aggregateId: orderId,
            payload: {
                orderId,
                customerId,
                amount,
                currency: "INR"
            }
        });

        const delivery = await this.broker.publish(event);

        return {
            event,
            delivery
        };
    }
}

// ============================================================
// 7. APPLICATION SERVICES
// ============================================================

class InventoryService {
    constructor() {
        this.reservations = new Map();
    }

    async process(event) {
        const orderId = event.aggregateId;

        if (this.reservations.has(orderId)) {
            return;
        }

        const amount = event.payload.amount;

        if (amount > 100000) {
            throw new ConsumerError(
                "Inventory reservation limit exceeded"
            );
        }

        this.reservations.set(orderId, {
            orderId,
            reservedAt: new Date().toISOString(),
            status: "reserved"
        });

        console.log(`Inventory reserved: ${orderId}`);
    }
}

class NotificationService {
    constructor() {
        this.sentMessages = [];
    }

    async process(event) {
        const message =
            `Order ${event.aggregateId} created for ` +
            `${event.payload.customerId}`;

        this.sentMessages.push(message);

        console.log("Notification:", message);
    }
}

class AnalyticsService {
    constructor() {
        this.totalRevenue = 0;
        this.orderCount = 0;
    }

    async process(event) {
        this.totalRevenue += event.payload.amount;
        this.orderCount++;
    }

    report() {
        return {
            orderCount: this.orderCount,
            totalRevenue: this.totalRevenue,
            averageOrderValue:
                this.orderCount === 0
                    ? 0
                    : this.totalRevenue / this.orderCount
        };
    }
}

// ============================================================
// 8. APPLICATION EXECUTION
// ============================================================

async function main() {
    const broker = new EventBroker();

    const inventory = new InventoryService();
    const notifications = new NotificationService();
    const analytics = new AnalyticsService();

    broker.on("event.published", event => {
        console.log(
            `[EVENT] ${event.type} | ${event.aggregateId}`
        );
    });

    broker.on("event.failed", failure => {
        console.error("[FAILURE]", failure);
    });

    broker.subscribe(
        EventType.ORDER_CREATED,
        new Consumer({
            name: "inventory-consumer",
            handler: event => inventory.process(event)
        })
    );

    broker.subscribe(
        EventType.ORDER_CREATED,
        new Consumer({
            name: "notification-consumer",
            handler: event => notifications.process(event)
        })
    );

    broker.subscribe(
        EventType.ORDER_CREATED,
        new Consumer({
            name: "analytics-consumer",
            handler: event => analytics.process(event)
        })
    );

    const producer = new OrderProducer(broker);

    console.log("\nEVENT-DRIVEN APPLICATION\n");

    await Promise.all([
        producer.createOrder("ORD-2001", "CUST-101", 12000),
        producer.createOrder("ORD-2002", "CUST-102", 18000),
        producer.createOrder("ORD-2003", "CUST-103", 25000)
    ]);

    console.log("\nANALYTICS");
    console.log(analytics.report());

    console.log("\nINVENTORY");
    console.log([...inventory.reservations.values()]);

    console.log("\nNOTIFICATIONS");
    console.log(notifications.sentMessages);

    console.log("\nBROKER METRICS");
    console.log(broker.getMetrics());

    // A high-value order demonstrates retry and dead-letter behavior.
    await producer.createOrder(
        "ORD-2004",
        "CUST-104",
        150000
    );

    console.log("\nDEAD LETTER QUEUE");
    console.log(
        broker.deadLetterQueue.map(item => ({
            consumer: item.consumer,
            aggregateId: item.event.aggregateId,
            attempts: item.attempts
        }))
    );

    console.log("\nFINAL METRICS");
    console.log(broker.getMetrics());
}

main().catch(error => {
    console.error("Application failure:", error);
    process.exitCode = 1;
});
