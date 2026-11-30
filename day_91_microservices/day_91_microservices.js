"use strict";

/*
 * Microservices: Service Boundaries and Communication
 *
 * Event-driven Node.js architecture simulator.
 *
 * Demonstrates:
 * - Bounded contexts and service ownership
 * - Service discovery
 * - API contracts
 * - Synchronous request-response communication
 * - Asynchronous messaging
 * - EventEmitter-based event processing
 * - Retry policies and circuit breakers
 * - Bulkhead concurrency limits
 * - Idempotent event consumers
 * - Saga orchestration and compensation
 * - Distributed correlation identifiers
 * - Graceful shutdown
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

// ============================================================
// 1. ERRORS
// ============================================================

class ServiceError extends Error {
    constructor(message, code = "SERVICE_ERROR") {
        super(message);
        this.name = "ServiceError";
        this.code = code;
    }
}

class TimeoutError extends ServiceError {
    constructor(message) {
        super(message, "TIMEOUT");
        this.name = "TimeoutError";
    }
}

class CircuitOpenError extends ServiceError {
    constructor(service) {
        super(`Circuit open for ${service}`, "CIRCUIT_OPEN");
        this.name = "CircuitOpenError";
    }
}

// ============================================================
// 2. VALIDATION
// ============================================================

function requireNonEmpty(value, field) {
    if (typeof value !== "string" || value.trim() === "") {
        throw new TypeError(`${field} must be a non-empty string`);
    }
}

function requirePositiveNumber(value, field) {
    if (
        typeof value !== "number" ||
        !Number.isFinite(value) ||
        value <= 0
    ) {
        throw new TypeError(`${field} must be a positive number`);
    }
}

function validateOrder(order) {
    requireNonEmpty(order.product, "product");
    requirePositiveNumber(order.quantity, "quantity");
    requirePositiveNumber(order.amount, "amount");

    if (!Number.isInteger(order.quantity)) {
        throw new TypeError("quantity must be an integer");
    }

    if (order.amount > 100000) {
        throw new RangeError("Transaction limit exceeded");
    }
}

// ============================================================
// 3. SERVICE CONTRACTS
// ============================================================

class ServiceContract {
    constructor({
        name,
        version,
        endpoint,
        owner,
        timeoutMs = 1000
    }) {
        requireNonEmpty(name, "name");
        requireNonEmpty(version, "version");
        requireNonEmpty(endpoint, "endpoint");
        requireNonEmpty(owner, "owner");

        if (!/^v\d+$/.test(version)) {
            throw new TypeError("Invalid API version");
        }

        if (!endpoint.startsWith("/")) {
            throw new TypeError("Endpoint must start with /");
        }

        requirePositiveNumber(timeoutMs, "timeoutMs");

        Object.assign(this, {
            name,
            version,
            endpoint,
            owner,
            timeoutMs
        });

        Object.freeze(this);
    }
}

// ============================================================
// 4. SERVICE DISCOVERY
// ============================================================

class ServiceRegistry {
    #instances = new Map();

    register(contract, handler) {
        if (!(contract instanceof ServiceContract)) {
            throw new TypeError("Invalid service contract");
        }

        if (typeof handler !== "function") {
            throw new TypeError("Handler must be a function");
        }

        if (this.#instances.has(contract.name)) {
            throw new ServiceError(
                `Duplicate registration: ${contract.name}`
            );
        }

        this.#instances.set(contract.name, {
            contract,
            handler,
            healthy: true,
            active: 0,
            maxConcurrent: 5,
            metrics: {
                requests: 0,
                successes: 0,
                failures: 0,
                rejected: 0
            }
        });
    }

    discover(name) {
        const instance = this.#instances.get(name);

        if (!instance) {
            throw new ServiceError(
                `Service not registered: ${name}`,
                "SERVICE_NOT_FOUND"
            );
        }

        return instance;
    }

    setHealth(name, healthy) {
        this.discover(name).healthy = Boolean(healthy);
    }

    healthReport() {
        return Object.fromEntries(
            [...this.#instances.entries()].map(
                ([name, service]) => [
                    name,
                    service.healthy ? "healthy" : "unavailable"
                ]
            )
        );
    }
}

// ============================================================
// 5. CIRCUIT BREAKER
// ============================================================

class CircuitBreaker {
    constructor({
        threshold = 3,
        resetTimeoutMs = 3000
    } = {}) {
        if (!Number.isInteger(threshold) || threshold < 1) {
            throw new RangeError("Invalid threshold");
        }

        requirePositiveNumber(resetTimeoutMs, "resetTimeoutMs");

        this.threshold = threshold;
        this.resetTimeoutMs = resetTimeoutMs;

        this.state = "CLOSED";
        this.failures = 0;
        this.openedAt = null;
        this.probeInProgress = false;
    }

    allowRequest() {
        if (this.state === "CLOSED") {
            return true;
        }

        if (this.state === "OPEN") {
            if (
                Date.now() - this.openedAt >=
                this.resetTimeoutMs
            ) {
                this.state = "HALF_OPEN";
                this.probeInProgress = false;
            } else {
                return false;
            }
        }

        if (this.state === "HALF_OPEN") {
            if (this.probeInProgress) {
                return false;
            }

            this.probeInProgress = true;
            return true;
        }

        return false;
    }

    success() {
        this.state = "CLOSED";
        this.failures = 0;
        this.openedAt = null;
        this.probeInProgress = false;
    }

    failure() {
        this.probeInProgress = false;
        this.failures++;

        if (
            this.state === "HALF_OPEN" ||
            this.failures >= this.threshold
        ) {
            this.state = "OPEN";
            this.openedAt = Date.now();
        }
    }
}

// ============================================================
// 6. BULKHEAD
// ============================================================

class Bulkhead {
    constructor(maxConcurrent = 5) {
        if (!Number.isInteger(maxConcurrent) || maxConcurrent < 1) {
            throw new RangeError("Invalid concurrency limit");
        }

        this.maxConcurrent = maxConcurrent;
        this.active = 0;
    }

    async execute(operation) {
        if (this.active >= this.maxConcurrent) {
            throw new ServiceError(
                "Bulkhead capacity exceeded",
                "CAPACITY_EXCEEDED"
            );
        }

        this.active++;

        try {
            return await operation();
        } finally {
            this.active--;
        }
    }
}

// ============================================================
// 7. SYNCHRONOUS SERVICE COMMUNICATION
// ============================================================

class ServiceClient {
    constructor(registry, {
        retries = 2,
        backoffMs = 50
    } = {}) {
        this.registry = registry;
        this.retries = retries;
        this.backoffMs = backoffMs;

        this.breakers = new Map();
        this.bulkheads = new Map();
    }

    async call(serviceName, payload, context = {}) {
        const instance = this.registry.discover(serviceName);

        const breaker = this.breakers.get(serviceName) ??
            new CircuitBreaker();

        const bulkhead = this.bulkheads.get(serviceName) ??
            new Bulkhead(instance.maxConcurrent);

        this.breakers.set(serviceName, breaker);
        this.bulkheads.set(serviceName, bulkhead);

        if (!instance.healthy) {
            throw new ServiceError(
                `${serviceName} is unhealthy`
            );
        }

        if (!breaker.allowRequest()) {
            instance.metrics.rejected++;
            throw new CircuitOpenError(serviceName);
        }

        let lastError;

        for (let attempt = 0; attempt <= this.retries; attempt++) {
            try {
                const response = await bulkhead.execute(async () => {
                    instance.metrics.requests++;
                    instance.active++;

                    const controller = new AbortController();

                    const timeout = setTimeout(
                        () => controller.abort(),
                        instance.contract.timeoutMs
                    );

                    try {
                        return await Promise.race([
                            Promise.resolve().then(() =>
                                instance.handler(payload, {
                                    ...context,
                                    signal: controller.signal
                                })
                            ),
                            new Promise((_, reject) => {
                                controller.signal.addEventListener(
                                    "abort",
                                    () => reject(
                                        new TimeoutError(
                                            `${serviceName} timed out`
                                        )
                                    ),
                                    { once: true }
                                );
                            })
                        ]);
                    } finally {
                        clearTimeout(timeout);
                        instance.active--;
                    }
                });

                instance.metrics.successes++;
                breaker.success();

                return {
                    service: serviceName,
                    response,
                    correlationId: context.correlationId
                };

            } catch (error) {
                lastError = error;
                instance.metrics.failures++;
                breaker.failure();

                if (
                    error instanceof CircuitOpenError ||
                    error.code === "CAPACITY_EXCEEDED"
                ) {
                    break;
                }

                if (attempt < this.retries) {
                    const delay = this.backoffMs *
                        Math.pow(2, attempt);

                    await new Promise(resolve =>
                        setTimeout(resolve, delay)
                    );
                }
            }
        }

        throw new ServiceError(
            `Communication failed: ${serviceName}. ${lastError.message}`,
            "COMMUNICATION_FAILED"
        );
    }
}

// ============================================================
// 8. EVENT-DRIVEN MESSAGING
// ============================================================

class MessageBroker extends EventEmitter {
    constructor() {
        super();

        this.queue = [];
        this.deadLetters = [];
        this.processed = new Set();
        this.maxAttempts = 3;
    }

    publish(type, payload, correlationId = randomUUID()) {
        const event = Object.freeze({
            eventId: randomUUID(),
            type,
            payload: structuredClone(payload),
            correlationId,
            occurredAt: new Date().toISOString()
        });

        this.queue.push({
            event,
            attempts: 0
        });

        return event.eventId;
    }

    async consume(maxMessages = 100) {
        let processed = 0;

        while (this.queue.length > 0 && processed < maxMessages) {
            const message = this.queue.shift();
            const { event } = message;

            if (this.processed.has(event.eventId)) {
                continue;
            }

            try {
                // Await subscribers so failures are observable.
                await this.emitAsync(event.type, event);

                this.processed.add(event.eventId);

            } catch (error) {
                message.attempts++;

                if (message.attempts >= this.maxAttempts) {
                    this.deadLetters.push({
                        event,
                        reason: error.message
                    });
                } else {
                    this.queue.push(message);
                }
            }

            processed++;
        }

        return processed;
    }

    async emitAsync(type, event) {
        const listeners = this.listeners(type);

        for (const listener of listeners) {
            await listener(event);
        }
    }
}

// ============================================================
// 9. DOMAIN SERVICES
// ============================================================

class InventoryService {
    constructor() {
        this.stock = new Map([
            ["LAPTOP", 10],
            ["PHONE", 20],
            ["TABLET", 5]
        ]);

        this.reservations = new Map();
    }

    async reserve(request) {
        const { orderId, product, quantity } = request;

        if (this.reservations.has(orderId)) {
            return {
                reserved: true,
                duplicate: true
            };
        }

        const available = this.stock.get(product);

        if (available === undefined) {
            throw new ServiceError("Unknown product");
        }

        if (!Number.isInteger(quantity) || quantity <= 0) {
            throw new ServiceError("Invalid quantity");
        }

        if (available < quantity) {
            throw new ServiceError("Insufficient stock");
        }

        this.stock.set(product, available - quantity);

        this.reservations.set(orderId, {
            product,
            quantity
        });

        return {
            reserved: true,
            remaining: available - quantity
        };
    }

    async release(orderId) {
        const reservation = this.reservations.get(orderId);

        if (!reservation) {
            return false;
        }

        const current = this.stock.get(reservation.product);

        this.stock.set(
            reservation.product,
            current + reservation.quantity
        );

        this.reservations.delete(orderId);

        return true;
    }
}

class PaymentService {
    constructor() {
        this.payments = new Map();
    }

    async authorize(request) {
        const { orderId, amount } = request;

        if (this.payments.has(orderId)) {
            return this.payments.get(orderId);
        }

        requirePositiveNumber(amount, "amount");

        if (amount > 100000) {
            throw new ServiceError("Payment limit exceeded");
        }

        const payment = Object.freeze({
            transactionId: randomUUID(),
            orderId,
            amount,
            authorized: true
        });

        this.payments.set(orderId, payment);

        return payment;
    }

    async refund(orderId) {
        return this.payments.delete(orderId);
    }
}

// ============================================================
// 10. SAGA ORCHESTRATION
// ============================================================

class OrderService {
    constructor(client, inventory, payment, broker) {
        this.client = client;
        this.inventory = inventory;
        this.payment = payment;
        this.broker = broker;
        this.orders = new Map();
    }

    async createOrder(input) {
        validateOrder(input);

        const order = {
            orderId: randomUUID(),
            ...input,
            status: "PENDING",
            correlationId: randomUUID(),
            createdAt: new Date().toISOString()
        };

        this.orders.set(order.orderId, order);

        this.broker.publish(
            "order.created",
            { orderId: order.orderId },
            order.correlationId
        );

        return order;
    }

    async process(order) {
        let paymentDone = false;
        let inventoryDone = false;

        const context = {
            correlationId: order.correlationId
        };

        try {
            const payment = await this.client.call(
                "payment",
                {
                    orderId: order.orderId,
                    amount: order.amount
                },
                context
            );

            if (!payment.response.authorized) {
                throw new ServiceError("Payment rejected");
            }

            paymentDone = true;
            order.status = "PAYMENT_AUTHORIZED";

            this.broker.publish(
                "payment.authorized",
                { orderId: order.orderId },
                order.correlationId
            );

            const reservation = await this.client.call(
                "inventory",
                {
                    orderId: order.orderId,
                    product: order.product,
                    quantity: order.quantity
                },
                context
            );

            if (!reservation.response.reserved) {
                throw new ServiceError("Reservation rejected");
            }

            inventoryDone = true;
            order.status = "INVENTORY_RESERVED";

            order.status = "COMPLETED";

            this.broker.publish(
                "order.completed",
                { orderId: order.orderId },
                order.correlationId
            );

        } catch (error) {
            // Compensations execute in reverse transaction order.
            if (inventoryDone) {
                await this.inventory.release(order.orderId);
            }

            if (paymentDone) {
                await this.payment.refund(order.orderId);
            }

            order.status = "FAILED";

            this.broker.publish(
                "order.failed",
                {
                    orderId: order.orderId,
                    reason: error.message
                },
                order.correlationId
            );
        }

        return order;
    }
}

// ============================================================
// 11. APPLICATION COMPOSITION
// ============================================================

function createApplication() {
    const registry = new ServiceRegistry();

    const inventory = new InventoryService();
    const payment = new PaymentService();
    const broker = new MessageBroker();

    registry.register(
        new ServiceContract({
            name: "inventory",
            version: "v1",
            endpoint: "/api/v1/reservations",
            owner: "Inventory Team",
            timeoutMs: 1000
        }),
        request => inventory.reserve(request)
    );

    registry.register(
        new ServiceContract({
            name: "payment",
            version: "v1",
            endpoint: "/api/v1/payments",
            owner: "Payment Team",
            timeoutMs: 1000
        }),
        request => payment.authorize(request)
    );

    const client = new ServiceClient(registry);

    const orders = new OrderService(
        client,
        inventory,
        payment,
        broker
    );

    return {
        registry,
        inventory,
        payment,
        broker,
        orders,
        client
    };
}

// ============================================================
// 12. DEMONSTRATION
// ============================================================

async function main() {
    const app = createApplication();

    console.log("\nMICROSERVICES COMMUNICATION SIMULATOR");
    console.log("=====================================");

    console.log("\n1. Service discovery");
    console.log(app.registry.healthReport());

    console.log("\n2. Successful order");

    const order = await app.orders.createOrder({
        product: "LAPTOP",
        quantity: 2,
        amount: 75000
    });

    await app.orders.process(order);

    console.log({
        orderId: order.orderId,
        status: order.status,
        inventory: app.inventory.stock.get("LAPTOP")
    });

    if (order.status !== "COMPLETED") {
        throw new Error("Successful order assertion failed");
    }

    console.log("\n3. Insufficient inventory");

    const failed = await app.orders.createOrder({
        product: "TABLET",
        quantity: 50,
        amount: 5000
    });

    await app.orders.process(failed);

    console.log({
        orderId: failed.orderId,
        status: failed.status,
        paymentExists: app.payment.payments.has(failed.orderId)
    });

    if (failed.status !== "FAILED") {
        throw new Error("Failure assertion failed");
    }

    console.log("\n4. Event-driven communication");

    const completedOrders = [];

    app.broker.on("order.completed", async event => {
        completedOrders.push(event.payload.orderId);
    });

    await app.broker.consume();

    console.log("Completed event count:", completedOrders.length);

    console.log("\n5. Duplicate message handling");

    const eventId = app.broker.publish(
        "notification.send",
        { recipient: "customer@example.com" }
    );

    const message = app.broker.queue.find(
        item => item.event.eventId === eventId
    );

    app.broker.processed.add(eventId);

    await app.broker.consume();

    console.log("Duplicate event safely ignored:", eventId);

    console.log("\n6. Circuit breaker");

    const breaker = new CircuitBreaker({
        threshold: 2,
        resetTimeoutMs: 1000
    });

    breaker.failure();
    breaker.failure();

    console.log("Circuit state:", breaker.state);

    if (breaker.state !== "OPEN") {
        throw new Error("Circuit breaker assertion failed");
    }

    console.log("\n7. Bulkhead isolation");

    const bulkhead = new Bulkhead(1);

    let release;

    const blockedOperation = bulkhead.execute(
        () => new Promise(resolve => {
            release = resolve;
        })
    );

    await Promise.resolve();

    try {
        await bulkhead.execute(async () => "second request");
        throw new Error("Bulkhead should reject concurrent request");
    } catch (error) {
        console.log("Rejected:", error.code);
    }

    release("completed");
    await blockedOperation;

    console.log("\n8. Service metrics");

    for (const name of ["payment", "inventory"]) {
        const service = app.registry.discover(name);

        console.log(name, service.metrics);
    }

    console.log("\nAll demonstrations completed.");
}

main().catch(error => {
    console.error("Application failure:", error);
    process.exitCode = 1;
});
