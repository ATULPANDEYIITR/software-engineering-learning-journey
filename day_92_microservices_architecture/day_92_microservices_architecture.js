"use strict";

/*
 * Microservices Architecture: Decomposition and Ownership
 *
 * Node.js 18+
 * Standard library only.
 *
 * Engineering focus:
 * - Capability-based service decomposition
 * - Team and data ownership
 * - Dependency graph management
 * - API contract compatibility
 * - Asynchronous messaging
 * - Event-driven workflows
 * - Idempotent event consumers
 * - Circuit breaker behavior
 * - Architecture policy evaluation
 * - Graceful failure handling
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

// ==========================================================
// 1. DOMAIN MODEL
// ==========================================================

const ServiceState = Object.freeze({
    ACTIVE: "ACTIVE",
    DEGRADED: "DEGRADED",
    FAILED: "FAILED"
});

const Communication = Object.freeze({
    SYNC: "SYNC",
    ASYNC: "ASYNC"
});

class ArchitectureError extends Error {
    constructor(message) {
        super(message);
        this.name = "ArchitectureError";
    }
}

class Microservice {
    constructor({
        name,
        context,
        owner,
        database,
        capabilities,
        state = ServiceState.ACTIVE
    }) {
        this.name = name;
        this.context = context;
        this.owner = owner;
        this.database = database;
        this.capabilities = new Set(capabilities);
        this.state = state;
        this.dependencies = new Set();

        this.validate();
    }

    validate() {
        if (!/^[a-z][a-z0-9-]{1,49}$/.test(this.name)) {
            throw new ArchitectureError(
                `Invalid service name: ${this.name}`
            );
        }

        if (!this.context || !this.owner || !this.database) {
            throw new ArchitectureError(
                "Context, owner and database are mandatory"
            );
        }

        if (this.capabilities.size === 0) {
            throw new ArchitectureError(
                "At least one capability is required"
            );
        }
    }
}

// ==========================================================
// 2. ARCHITECTURE GRAPH
// ==========================================================

class ArchitectureGraph {
    #services = new Map();

    register(service) {
        if (this.#services.has(service.name)) {
            throw new ArchitectureError(
                `Duplicate service: ${service.name}`
            );
        }

        this.#services.set(service.name, service);
    }

    get(name) {
        const service = this.#services.get(name);

        if (!service) {
            throw new ArchitectureError(
                `Unknown service: ${name}`
            );
        }

        return service;
    }

    get services() {
        return [...this.#services.values()];
    }

    addDependency(consumer, provider) {
        if (consumer === provider) {
            throw new ArchitectureError(
                "Self-dependencies are prohibited"
            );
        }

        const source = this.get(consumer);
        this.get(provider);

        source.dependencies.add(provider);

        if (this.hasCycle()) {
            source.dependencies.delete(provider);

            throw new ArchitectureError(
                "Dependency cycle detected"
            );
        }
    }

    hasCycle() {
        const visited = new Set();
        const active = new Set();

        const visit = (name) => {
            if (active.has(name)) return true;
            if (visited.has(name)) return false;

            active.add(name);

            for (const dependency of this.get(name).dependencies) {
                if (visit(dependency)) return true;
            }

            active.delete(name);
            visited.add(name);

            return false;
        };

        return this.services.some(
            service => visit(service.name)
        );
    }

    topologicalOrder() {
        const indegree = new Map();
        const dependents = new Map();

        for (const service of this.services) {
            indegree.set(service.name, 0);
            dependents.set(service.name, []);
        }

        for (const service of this.services) {
            for (const provider of service.dependencies) {
                indegree.set(
                    service.name,
                    indegree.get(service.name) + 1
                );

                dependents.get(provider).push(service.name);
            }
        }

        const queue = this.services
            .filter(service => indegree.get(service.name) === 0)
            .map(service => service.name);

        const result = [];

        while (queue.length) {
            const current = queue.shift();
            result.push(current);

            for (const consumer of dependents.get(current)) {
                const next = indegree.get(consumer) - 1;

                indegree.set(consumer, next);

                if (next === 0) queue.push(consumer);
            }
        }

        if (result.length !== this.services.length) {
            throw new ArchitectureError(
                "Cannot order a cyclic dependency graph"
            );
        }

        return result;
    }
}

// ==========================================================
// 3. DATA OWNERSHIP POLICY
// ==========================================================

class DataOwnershipPolicy {
    #ownership = new Map();

    assign(table, owner) {
        if (this.#ownership.has(table)) {
            throw new ArchitectureError(
                `${table} already has an owner`
            );
        }

        this.#ownership.set(table, owner);
    }

    authorize(service, table, operation) {
        if (!["READ", "WRITE"].includes(operation)) {
            throw new ArchitectureError(
                "Unsupported database operation"
            );
        }

        const owner = this.#ownership.get(table);

        if (!owner) {
            throw new ArchitectureError(
                `No owner defined for ${table}`
            );
        }

        if (owner !== service) {
            throw new ArchitectureError(
                `${service} cannot access ${table} directly`
            );
        }

        return true;
    }

    report() {
        return Object.fromEntries(this.#ownership);
    }
}

// ==========================================================
// 4. API CONTRACTS
// ==========================================================

class ContractManager {
    #contracts = new Map();

    register({
        provider,
        consumer,
        method,
        path,
        version,
        communication
    }) {
        if (!Object.values(Communication).includes(communication)) {
            throw new ArchitectureError(
                "Invalid communication type"
            );
        }

        if (!/^v[1-9]\d*$/.test(version)) {
            throw new ArchitectureError(
                "Invalid API version"
            );
        }

        if (!path.startsWith("/")) {
            throw new ArchitectureError(
                "API path must start with /"
            );
        }

        if (!["GET", "POST", "PUT", "PATCH", "DELETE"].includes(method)) {
            throw new ArchitectureError(
                "Unsupported HTTP method"
            );
        }

        const key = `${provider}:${consumer}:${method}:${path}:${version}`;

        if (this.#contracts.has(key)) {
            throw new ArchitectureError(
                "Duplicate API contract"
            );
        }

        this.#contracts.set(key, {
            provider,
            consumer,
            method,
            path,
            version,
            communication
        });
    }

    find(provider, consumer, path) {
        return [...this.#contracts.values()].filter(
            contract =>
                contract.provider === provider &&
                contract.consumer === consumer &&
                contract.path === path
        );
    }
}

// ==========================================================
// 5. EVENT DELIVERY
// ==========================================================

class MessageBroker extends EventEmitter {
    constructor() {
        super();
        this.setMaxListeners(100);
    }

    publish(event) {
        this.emit(event.type, Object.freeze(event));
    }
}

class EventConsumer {
    #processed = new Set();

    constructor(name, handler) {
        this.name = name;
        this.handler = handler;
    }

    async consume(event) {
        const key = `${this.name}:${event.id}`;

        if (this.#processed.has(key)) {
            return {
                status: "DUPLICATE_IGNORED",
                eventId: event.id
            };
        }

        // Mark processed only after successful handling.
        await this.handler(event);

        this.#processed.add(key);

        return {
            status: "PROCESSED",
            eventId: event.id
        };
    }
}

// ==========================================================
// 6. OUTBOX SIMULATION
// ==========================================================

class Outbox {
    #events = [];

    add(type, source, payload) {
        if (!type || !source || !payload) {
            throw new ArchitectureError(
                "Invalid event data"
            );
        }

        const event = {
            id: crypto.randomUUID(),
            type,
            source,
            payload: structuredClone(payload),
            createdAt: new Date().toISOString(),
            status: "PENDING",
            attempts: 0
        };

        this.#events.push(event);

        return event;
    }

    async dispatch(broker) {
        const results = [];

        for (const event of this.#events) {
            if (event.status === "PUBLISHED") continue;

            event.attempts++;

            try {
                broker.publish(event);
                event.status = "PUBLISHED";

                results.push({
                    id: event.id,
                    status: "PUBLISHED"
                });
            } catch (error) {
                event.status = "FAILED";

                results.push({
                    id: event.id,
                    status: "FAILED",
                    error: error.message
                });
            }
        }

        return results;
    }

    get events() {
        return structuredClone(this.#events);
    }
}

// ==========================================================
// 7. CIRCUIT BREAKER
// ==========================================================

class CircuitBreaker {
    constructor({
        failureThreshold = 3,
        resetTimeoutMs = 5000
    } = {}) {
        if (
            !Number.isInteger(failureThreshold) ||
            failureThreshold < 1 ||
            resetTimeoutMs < 0
        ) {
            throw new RangeError(
                "Invalid circuit breaker configuration"
            );
        }

        this.failureThreshold = failureThreshold;
        this.resetTimeoutMs = resetTimeoutMs;
        this.failures = 0;
        this.state = "CLOSED";
        this.openedAt = 0;
    }

    async execute(operation) {
        if (this.state === "OPEN") {
            if (
                Date.now() - this.openedAt <
                this.resetTimeoutMs
            ) {
                throw new ArchitectureError(
                    "Circuit is open"
                );
            }

            this.state = "HALF_OPEN";
        }

        try {
            const result = await operation();

            this.failures = 0;
            this.state = "CLOSED";

            return result;
        } catch (error) {
            this.failures++;

            if (
                this.failures >= this.failureThreshold ||
                this.state === "HALF_OPEN"
            ) {
                this.state = "OPEN";
                this.openedAt = Date.now();
            }

            throw error;
        }
    }
}

// ==========================================================
// 8. ARCHITECTURE POLICY ENGINE
// ==========================================================

class ArchitecturePolicyEngine {
    constructor(graph, ownership) {
        this.graph = graph;
        this.ownership = ownership;
    }

    evaluate() {
        const violations = [];

        for (const service of this.graph.services) {
            if (!service.owner) {
                violations.push(
                    `${service.name}: no accountable team`
                );
            }

            if (service.dependencies.size > 4) {
                violations.push(
                    `${service.name}: excessive coupling`
                );
            }

            if (service.state === ServiceState.FAILED) {
                violations.push(
                    `${service.name}: failed`
                );
            }
        }

        if (this.graph.hasCycle()) {
            violations.push("Circular dependency detected");
        }

        return {
            valid: violations.length === 0,
            violations
        };
    }
}

// ==========================================================
// 9. APPLICATION
// ==========================================================

async function main() {
    const graph = new ArchitectureGraph();

    const definitions = [
        {
            name: "customer-service",
            context: "Customer Management",
            owner: "Customer Platform",
            database: "customer_db",
            capabilities: ["registration", "profiles"]
        },
        {
            name: "order-service",
            context: "Order Management",
            owner: "Commerce Team",
            database: "order_db",
            capabilities: ["orders", "cancellations"]
        },
        {
            name: "inventory-service",
            context: "Inventory Management",
            owner: "Supply Chain Team",
            database: "inventory_db",
            capabilities: ["reservation", "stock-control"]
        },
        {
            name: "payment-service",
            context: "Payment Processing",
            owner: "Financial Platform",
            database: "payment_db",
            capabilities: ["authorization", "refunds"]
        },
        {
            name: "notification-service",
            context: "Customer Communication",
            owner: "Communication Team",
            database: "notification_db",
            capabilities: ["email", "order-events"]
        }
    ];

    for (const definition of definitions) {
        graph.register(new Microservice(definition));
    }

    graph.addDependency(
        "order-service",
        "customer-service"
    );

    graph.addDependency(
        "order-service",
        "inventory-service"
    );

    graph.addDependency(
        "order-service",
        "payment-service"
    );

    graph.addDependency(
        "notification-service",
        "order-service"
    );

    console.log(
        "Dependency order:",
        graph.topologicalOrder()
    );

    const ownership = new DataOwnershipPolicy();

    ownership.assign("customers", "customer-service");
    ownership.assign("orders", "order-service");
    ownership.assign("inventory", "inventory-service");
    ownership.assign("payments", "payment-service");

    assert.throws(
        () => ownership.authorize(
            "order-service",
            "customers",
            "WRITE"
        ),
        ArchitectureError
    );

    const contracts = new ContractManager();

    contracts.register({
        provider: "customer-service",
        consumer: "order-service",
        method: "GET",
        path: "/api/v1/customers/{id}",
        version: "v1",
        communication: Communication.SYNC
    });

    const broker = new MessageBroker();
    const outbox = new Outbox();

    const receivedNotifications = [];

    const notificationConsumer = new EventConsumer(
        "notification-service",
        async event => {
            if (!event.payload.orderId) {
                throw new ArchitectureError(
                    "Order identifier is required"
                );
            }

            receivedNotifications.push({
                orderId: event.payload.orderId,
                type: event.type
            });
        }
    );

    broker.on("OrderCreated", async event => {
        await notificationConsumer.consume(event);
    });

    outbox.add(
        "OrderCreated",
        "order-service",
        {
            orderId: "ORD-1001",
            customerId: "CUS-101",
            amount: 2500
        }
    );

    console.log(
        "Outbox dispatch:",
        await outbox.dispatch(broker)
    );

    // A duplicate delivery does not duplicate the notification.
    const storedEvent = outbox.events[0];

    console.log(
        "Duplicate delivery:",
        await notificationConsumer.consume(storedEvent)
    );

    console.log(
        "Notifications:",
        receivedNotifications
    );

    const circuit = new CircuitBreaker({
        failureThreshold: 2,
        resetTimeoutMs: 1000
    });

    for (let attempt = 1; attempt <= 2; attempt++) {
        try {
            await circuit.execute(async () => {
                throw new Error("Payment provider unavailable");
            });
        } catch (error) {
            console.log(
                `Payment attempt ${attempt}:`,
                error.message
            );
        }
    }

    console.log("Circuit state:", circuit.state);

    const policy = new ArchitecturePolicyEngine(
        graph,
        ownership
    );

    console.log(
        "Architecture policy:",
        policy.evaluate()
    );

    console.log(
        "Data ownership:",
        ownership.report()
    );
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
