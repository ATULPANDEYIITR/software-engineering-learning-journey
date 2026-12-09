"use strict";

/*
 * Distributed Systems Project
 * Event-driven multi-service application.
 *
 * Architecture:
 * API Gateway
 *   -> Order Service
 *   -> Inventory Service
 *   -> Payment Service
 *   -> Event Bus
 *
 * Features:
 * - Asynchronous event processing
 * - Promise-based service communication
 * - Idempotent commands
 * - Saga compensation
 * - Retry with exponential backoff
 * - Circuit breaker
 * - Event deduplication
 * - Dead-letter queue
 * - Transactional outbox simulation
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { randomUUID } = require("node:crypto");
const { EventEmitter } = require("node:events");


class DomainError extends Error {
    constructor(message, code = "DOMAIN_ERROR") {
        super(message);
        this.name = "DomainError";
        this.code = code;
    }
}


const OrderStatus = Object.freeze({
    PENDING: "PENDING",
    CONFIRMED: "CONFIRMED",
    CANCELLED: "CANCELLED"
});


const PaymentStatus = Object.freeze({
    COMPLETED: "COMPLETED",
    REFUNDED: "REFUNDED"
});


const ProductCatalog = new Map([
    ["LAPTOP", { price: 75000, stock: 10 }],
    ["PHONE", { price: 25000, stock: 20 }],
    ["TABLET", { price: 35000, stock: 15 }]
]);


function sleep(milliseconds) {
    return new Promise(resolve => setTimeout(resolve, milliseconds));
}


function validateText(value, field) {
    if (
        typeof value !== "string" ||
        value.trim().length === 0 ||
        value.length > 200
    ) {
        throw new DomainError(
            `Invalid ${field}`,
            "VALIDATION_ERROR"
        );
    }

    return value.trim();
}


function validateQuantity(quantity) {
    if (
        !Number.isSafeInteger(quantity) ||
        quantity < 1 ||
        quantity > 100
    ) {
        throw new DomainError(
            "Quantity must be an integer between 1 and 100",
            "VALIDATION_ERROR"
        );
    }
}


function clone(value) {
    return structuredClone(value);
}


// --------------------------------------------------
// Circuit breaker
// --------------------------------------------------

class CircuitBreaker {

    constructor(options = {}) {
        this.failureThreshold = options.failureThreshold ?? 3;
        this.resetTimeout = options.resetTimeout ?? 3000;

        this.failures = 0;
        this.state = "CLOSED";
        this.openedAt = 0;
        this.probeInProgress = false;
    }

    async execute(operation) {
        if (this.state === "OPEN") {
            if (
                Date.now() - this.openedAt <
                this.resetTimeout
            ) {
                throw new DomainError(
                    "Circuit breaker is open",
                    "CIRCUIT_OPEN"
                );
            }

            this.state = "HALF_OPEN";
        }

        if (
            this.state === "HALF_OPEN" &&
            this.probeInProgress
        ) {
            throw new DomainError(
                "Circuit breaker recovery probe is running",
                "CIRCUIT_OPEN"
            );
        }

        if (this.state === "HALF_OPEN") {
            this.probeInProgress = true;
        }

        try {
            const result = await operation();

            this.failures = 0;
            this.state = "CLOSED";

            return result;
        } catch (error) {
            this.failures++;

            if (
                this.state === "HALF_OPEN" ||
                this.failures >= this.failureThreshold
            ) {
                this.state = "OPEN";
                this.openedAt = Date.now();
            }

            throw error;
        } finally {
            this.probeInProgress = false;
        }
    }
}


// --------------------------------------------------
// Retry policy
// --------------------------------------------------

async function retry(
    operation,
    maxAttempts = 3,
    baseDelay = 100
) {
    let lastError;

    for (let attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
            return await operation();
        } catch (error) {
            lastError = error;

            if (attempt === maxAttempts) {
                break;
            }

            const delay = Math.min(
                baseDelay * (2 ** (attempt - 1)),
                2000
            );

            await sleep(delay);
        }
    }

    throw lastError;
}


// --------------------------------------------------
// Event bus
// --------------------------------------------------

class EventBus extends EventEmitter {

    constructor() {
        super();

        this.queue = [];
        this.processedEvents = new Set();
        this.deadLetters = [];

        this.setMaxListeners(100);
    }

    publish(event) {
        this.queue.push(clone(event));
    }

    async drain(maxAttempts = 3) {
        let completed = 0;

        while (this.queue.length > 0) {
            const event = this.queue.shift();

            if (this.processedEvents.has(event.eventId)) {
                continue;
            }

            try {
                await retry(async () => {
                    this.emit(event.type, clone(event));
                }, maxAttempts);

                this.processedEvents.add(event.eventId);
                completed++;
            } catch (error) {
                this.deadLetters.push({
                    event,
                    error: error.message,
                    failedAt: new Date().toISOString()
                });
            }
        }

        return completed;
    }
}


// --------------------------------------------------
// Transactional outbox
// --------------------------------------------------

class Outbox {

    constructor(eventBus) {
        this.eventBus = eventBus;
        this.records = new Map();
    }

    add(event) {
        this.records.set(event.eventId, {
            event,
            published: false,
            attempts: 0
        });
    }

    async relay() {
        for (const record of this.records.values()) {
            if (record.published) {
                continue;
            }

            record.attempts++;

            this.eventBus.publish(record.event);
            record.published = true;
        }
    }
}


// --------------------------------------------------
// Inventory service
// --------------------------------------------------

class InventoryService {

    constructor(eventBus) {
        this.eventBus = eventBus;

        this.inventory = new Map(
            [...ProductCatalog].map(([id, item]) => [
                id,
                item.stock
            ])
        );

        this.reservations = new Map();
        this.locks = new Map();

        this.outbox = new Outbox(eventBus);
    }

    async withProductLock(productId, operation) {
        const previous = this.locks.get(productId) ??
            Promise.resolve();

        let release;

        const current = new Promise(resolve => {
            release = resolve;
        });

        this.locks.set(productId, current);

        await previous;

        try {
            return await operation();
        } finally {
            release();

            if (this.locks.get(productId) === current) {
                this.locks.delete(productId);
            }
        }
    }

    async reserve(order) {
        return this.withProductLock(
            order.productId,
            async () => {
                const existing = this.reservations.get(
                    order.orderId
                );

                if (existing) {
                    return clone(existing);
                }

                const stock = this.inventory.get(
                    order.productId
                );

                if (stock === undefined) {
                    throw new DomainError(
                        "Product not found",
                        "NOT_FOUND"
                    );
                }

                if (stock < order.quantity) {
                    throw new DomainError(
                        "Insufficient inventory",
                        "INSUFFICIENT_STOCK"
                    );
                }

                this.inventory.set(
                    order.productId,
                    stock - order.quantity
                );

                const reservation = {
                    orderId: order.orderId,
                    productId: order.productId,
                    quantity: order.quantity,
                    status: "RESERVED"
                };

                this.reservations.set(
                    order.orderId,
                    reservation
                );

                this.outbox.add({
                    eventId: randomUUID(),
                    type: "InventoryReserved",
                    payload: clone(reservation),
                    timestamp: new Date().toISOString()
                });

                return clone(reservation);
            }
        );
    }

    async release(orderId) {
        const reservation = this.reservations.get(orderId);

        if (!reservation || reservation.status === "RELEASED") {
            return false;
        }

        return this.withProductLock(
            reservation.productId,
            async () => {
                if (reservation.status === "RELEASED") {
                    return false;
                }

                this.inventory.set(
                    reservation.productId,
                    this.inventory.get(reservation.productId) +
                    reservation.quantity
                );

                reservation.status = "RELEASED";

                this.outbox.add({
                    eventId: randomUUID(),
                    type: "InventoryReleased",
                    payload: clone(reservation),
                    timestamp: new Date().toISOString()
                });

                return true;
            }
        );
    }
}


// --------------------------------------------------
// Payment service
// --------------------------------------------------

class PaymentService {

    constructor(eventBus) {
        this.eventBus = eventBus;

        this.payments = new Map();
        this.paymentByOrder = new Map();

        this.breaker = new CircuitBreaker({
            failureThreshold: 3,
            resetTimeout: 3000
        });

        this.outbox = new Outbox(eventBus);
        this.providerAvailable = true;
    }

    async charge(order) {
        const existingId = this.paymentByOrder.get(
            order.orderId
        );

        if (existingId) {
            const existing = this.payments.get(existingId);

            if (existing.amount !== order.amount) {
                throw new DomainError(
                    "Payment idempotency conflict",
                    "IDEMPOTENCY_CONFLICT"
                );
            }

            return clone(existing);
        }

        return this.breaker.execute(async () => {
            if (!this.providerAvailable) {
                throw new DomainError(
                    "Payment provider unavailable",
                    "PROVIDER_UNAVAILABLE"
                );
            }

            const payment = {
                paymentId: randomUUID(),
                orderId: order.orderId,
                amount: order.amount,
                status: PaymentStatus.COMPLETED
            };

            this.payments.set(
                payment.paymentId,
                payment
            );

            this.paymentByOrder.set(
                order.orderId,
                payment.paymentId
            );

            this.outbox.add({
                eventId: randomUUID(),
                type: "PaymentCompleted",
                payload: clone(payment),
                timestamp: new Date().toISOString()
            });

            return clone(payment);
        });
    }

    async refund(orderId) {
        const paymentId = this.paymentByOrder.get(orderId);

        if (!paymentId) {
            return false;
        }

        const payment = this.payments.get(paymentId);

        if (payment.status === PaymentStatus.REFUNDED) {
            return false;
        }

        if (!this.providerAvailable) {
            throw new DomainError(
                "Refund provider unavailable",
                "PROVIDER_UNAVAILABLE"
            );
        }

        payment.status = PaymentStatus.REFUNDED;

        this.outbox.add({
            eventId: randomUUID(),
            type: "PaymentRefunded",
            payload: clone(payment),
            timestamp: new Date().toISOString()
        });

        return true;
    }
}


// --------------------------------------------------
// Order service and saga orchestration
// --------------------------------------------------

class OrderService {

    constructor(inventory, payment, eventBus) {
        this.inventory = inventory;
        this.payment = payment;
        this.eventBus = eventBus;

        this.orders = new Map();
        this.idempotency = new Map();

        this.outbox = new Outbox(eventBus);

        this.prices = new Map([
            ["LAPTOP", 75000],
            ["PHONE", 25000],
            ["TABLET", 35000]
        ]);
    }

    createOrder(request) {
        const customerId = validateText(
            request.customerId,
            "customerId"
        );

        const productId = validateText(
            request.productId,
            "productId"
        );

        const key = validateText(
            request.idempotencyKey,
            "idempotencyKey"
        );

        validateQuantity(request.quantity);

        if (!this.prices.has(productId)) {
            throw new DomainError(
                "Unknown product",
                "NOT_FOUND"
            );
        }

        if (this.idempotency.has(key)) {
            const previousId = this.idempotency.get(key);
            const previous = this.orders.get(previousId);

            if (
                previous.customerId !== customerId ||
                previous.productId !== productId ||
                previous.quantity !== request.quantity
            ) {
                throw new DomainError(
                    "Idempotency key reused for different request",
                    "IDEMPOTENCY_CONFLICT"
                );
            }

            return clone(previous);
        }

        const order = {
            orderId: randomUUID(),
            customerId,
            productId,
            quantity: request.quantity,
            amount: this.prices.get(productId) *
                request.quantity,
            status: OrderStatus.PENDING,
            createdAt: new Date().toISOString()
        };

        this.orders.set(order.orderId, order);
        this.idempotency.set(key, order.orderId);

        this.outbox.add({
            eventId: randomUUID(),
            type: "OrderCreated",
            payload: clone(order),
            timestamp: new Date().toISOString()
        });

        return clone(order);
    }

    async process(orderId) {
        const order = this.orders.get(orderId);

        if (!order) {
            throw new DomainError(
                "Order not found",
                "NOT_FOUND"
            );
        }

        if (order.status !== OrderStatus.PENDING) {
            return clone(order);
        }

        let inventoryReserved = false;

        try {
            await this.inventory.reserve(order);
            inventoryReserved = true;

            await this.payment.charge(order);

            order.status = OrderStatus.CONFIRMED;

            this.outbox.add({
                eventId: randomUUID(),
                type: "OrderConfirmed",
                payload: clone(order),
                timestamp: new Date().toISOString()
            });
        } catch (error) {
            const compensationErrors = [];

            try {
                await this.payment.refund(orderId);
            } catch (compensationError) {
                compensationErrors.push(
                    compensationError.message
                );
            }

            if (inventoryReserved) {
                try {
                    await this.inventory.release(orderId);
                } catch (compensationError) {
                    compensationErrors.push(
                        compensationError.message
                    );
                }
            }

            order.status = OrderStatus.CANCELLED;
            order.failureReason = error.message;
            order.compensationErrors = compensationErrors;

            this.outbox.add({
                eventId: randomUUID(),
                type: "OrderCancelled",
                payload: clone(order),
                timestamp: new Date().toISOString()
            });

            if (compensationErrors.length > 0) {
                throw new DomainError(
                    "Order failed and compensation requires reconciliation",
                    "COMPENSATION_REQUIRED"
                );
            }
        }

        return clone(order);
    }
}


// --------------------------------------------------
// API gateway
// --------------------------------------------------

class APIGateway {

    constructor(orderService) {
        this.orderService = orderService;

        this.requestCounts = new Map();
        this.windowMs = 60000;
        this.limit = 20;
    }

    rateLimit(clientId) {
        const now = Date.now();

        let entry = this.requestCounts.get(clientId);

        if (!entry || now - entry.start >= this.windowMs) {
            entry = {
                start: now,
                count: 0
            };
        }

        if (entry.count >= this.limit) {
            throw new DomainError(
                "Client request limit exceeded",
                "RATE_LIMITED"
            );
        }

        entry.count++;
        this.requestCounts.set(clientId, entry);
    }

    async submit(request) {
        const clientId = validateText(
            request.clientId,
            "clientId"
        );

        this.rateLimit(clientId);

        const order = this.orderService.createOrder({
            customerId: request.customerId,
            productId: request.productId,
            quantity: request.quantity,
            idempotencyKey: request.idempotencyKey
        });

        return this.orderService.process(order.orderId);
    }
}


// --------------------------------------------------
// Application composition
// --------------------------------------------------

class DistributedApplication {

    constructor() {
        this.eventBus = new EventBus();

        this.inventory = new InventoryService(
            this.eventBus
        );

        this.payment = new PaymentService(
            this.eventBus
        );

        this.orders = new OrderService(
            this.inventory,
            this.payment,
            this.eventBus
        );

        this.gateway = new APIGateway(this.orders);

        this.metrics = {
            requests: 0,
            confirmed: 0,
            cancelled: 0
        };
    }

    async flushOutboxes() {
        await Promise.all([
            this.inventory.outbox.relay(),
            this.payment.outbox.relay(),
            this.orders.outbox.relay()
        ]);

        return this.eventBus.drain();
    }

    health() {
        return {
            status: "UP",
            services: {
                gateway: "UP",
                orders: "UP",
                inventory: "UP",
                payments: "UP",
                eventBus: "UP"
            },
            eventQueue: this.eventBus.queue.length,
            deadLetters: this.eventBus.deadLetters.length
        };
    }
}


// --------------------------------------------------
// Executable scenario
// --------------------------------------------------

async function main() {
    const app = new DistributedApplication();

    console.log("DISTRIBUTED APPLICATION STARTED");

    const request = {
        customerId: "CUSTOMER-1001",
        productId: "LAPTOP",
        quantity: 2,
        idempotencyKey: "REQUEST-001",
        clientId: "CLIENT-01"
    };

    const firstOrder = await app.gateway.submit(request);

    console.log("\nFIRST ORDER");
    console.log(firstOrder);

    // Same request returns the existing order.
    const duplicate = await app.orders.createOrder({
        customerId: request.customerId,
        productId: request.productId,
        quantity: request.quantity,
        idempotencyKey: request.idempotencyKey
    });

    if (duplicate.orderId !== firstOrder.orderId) {
        throw new Error("Idempotency verification failed");
    }

    // Simulate a payment-provider outage.
    app.payment.providerAvailable = false;

    const failed = app.orders.createOrder({
        customerId: "CUSTOMER-1002",
        productId: "PHONE",
        quantity: 1,
        idempotencyKey: "REQUEST-002"
    });

    const failedResult = await app.orders.process(
        failed.orderId
    );

    console.log("\nFAILED TRANSACTION");
    console.log(failedResult);

    app.payment.providerAvailable = true;

    await app.flushOutboxes();

    console.log("\nINVENTORY");
    console.log(Object.fromEntries(app.inventory.inventory));

    console.log("\nPAYMENTS");
    console.log([...app.payment.payments.values()]);

    console.log("\nHEALTH");
    console.log(app.health());

    console.log("\nDEAD LETTERS");
    console.log(app.eventBus.deadLetters);

    console.log("\nEXECUTION COMPLETED");
}


main().catch(error => {
    console.error("APPLICATION FAILURE", {
        message: error.message,
        code: error.code ?? "UNEXPECTED_ERROR"
    });

    process.exitCode = 1;
});
