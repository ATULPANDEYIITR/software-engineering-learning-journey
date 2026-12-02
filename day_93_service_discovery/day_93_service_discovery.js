"use strict";

/*
 * Dynamic Service Discovery Engine
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 *
 * Capabilities:
 * - Dynamic registration and deregistration
 * - Service registry and endpoint discovery
 * - Lease expiration
 * - Heartbeat monitoring
 * - Health state transitions
 * - Metadata-based filtering
 * - Weighted load balancing
 * - Event-driven notifications
 * - Concurrent request handling
 * - Graceful shutdown
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

// -------------------------------------------------------
// Domain definitions
// -------------------------------------------------------

const Status = Object.freeze({
    STARTING: "STARTING",
    HEALTHY: "HEALTHY",
    UNHEALTHY: "UNHEALTHY",
    DRAINING: "DRAINING"
});

class DiscoveryError extends Error {}
class ValidationError extends DiscoveryError {}
class ServiceUnavailableError extends DiscoveryError {}
class DuplicateInstanceError extends DiscoveryError {}

// -------------------------------------------------------
// Input validation
// -------------------------------------------------------

function validateInstance(input) {
    if (!input || typeof input !== "object") {
        throw new ValidationError("Instance must be an object");
    }

    const {
        service,
        host,
        port,
        version,
        ttl = 30000,
        weight = 1,
        metadata = {}
    } = input;

    if (typeof service !== "string" || !service.trim()) {
        throw new ValidationError("Invalid service name");
    }

    if (typeof host !== "string" || !host.trim()) {
        throw new ValidationError("Invalid host");
    }

    if (!Number.isInteger(port) || port < 1 || port > 65535) {
        throw new ValidationError("Invalid port");
    }

    if (typeof version !== "string" || !version.trim()) {
        throw new ValidationError("Invalid version");
    }

    if (!Number.isFinite(ttl) || ttl < 100) {
        throw new ValidationError("TTL must be at least 100 ms");
    }

    if (!Number.isInteger(weight) || weight < 1 || weight > 1000) {
        throw new ValidationError("Invalid instance weight");
    }

    if (
        metadata === null ||
        typeof metadata !== "object" ||
        Array.isArray(metadata)
    ) {
        throw new ValidationError("Metadata must be an object");
    }

    if (Object.keys(metadata).length > 50) {
        throw new ValidationError("Metadata limit exceeded");
    }

    for (const [key, value] of Object.entries(metadata)) {
        if (
            !key.trim() ||
            typeof value !== "string" ||
            key.length > 100 ||
            value.length > 500
        ) {
            throw new ValidationError("Invalid metadata entry");
        }
    }

    return {
        service: service.trim(),
        host: host.trim(),
        port,
        version: version.trim(),
        ttl,
        weight,
        metadata: Object.freeze({ ...metadata })
    };
}

// -------------------------------------------------------
// Service registry
// -------------------------------------------------------

class ServiceRegistry extends EventEmitter {

    #services = new Map();
    #instances = new Map();
    #roundRobin = new Map();
    #closed = false;

    constructor() {
        super();

        this.setMaxListeners(100);
    }

    #assertOpen() {
        if (this.#closed) {
            throw new DiscoveryError("Registry is closed");
        }
    }

    #emitEvent(type, instance) {
        this.emit("registry-event", {
            type,
            instanceId: instance.id,
            service: instance.service,
            timestamp: Date.now()
        });
    }

    register(input) {
        this.#assertOpen();

        const validated = validateInstance(input);
        const id = crypto.randomUUID();

        const instance = {
            ...validated,
            id,
            status: Status.HEALTHY,
            registeredAt: Date.now(),
            lastHeartbeat: Date.now()
        };

        const serviceInstances = this.#services.get(
            instance.service
        ) || new Map();

        if (serviceInstances.has(id)) {
            throw new DuplicateInstanceError(id);
        }

        serviceInstances.set(id, instance);

        this.#services.set(
            instance.service,
            serviceInstances
        );

        this.#instances.set(id, instance);

        this.#emitEvent("REGISTERED", instance);

        return id;
    }

    heartbeat(id) {
        this.#assertOpen();

        const instance = this.#instances.get(id);

        if (!instance) {
            throw new DiscoveryError("Instance does not exist");
        }

        if (
            instance.status === Status.DRAINING
        ) {
            throw new DiscoveryError(
                "Draining instance cannot receive heartbeats"
            );
        }

        instance.lastHeartbeat = Date.now();
        instance.status = Status.HEALTHY;

        this.#emitEvent("HEARTBEAT", instance);
    }

    setHealth(id, healthy) {
        this.#assertOpen();

        if (typeof healthy !== "boolean") {
            throw new ValidationError("Health must be boolean");
        }

        const instance = this.#instances.get(id);

        if (!instance) {
            throw new DiscoveryError("Unknown instance");
        }

        if (instance.status === Status.DRAINING) {
            throw new DiscoveryError("Instance is draining");
        }

        instance.status = healthy
            ? Status.HEALTHY
            : Status.UNHEALTHY;

        this.#emitEvent("HEALTH_CHANGED", instance);
    }

    deregister(id) {
        this.#assertOpen();

        const instance = this.#instances.get(id);

        if (!instance) return false;

        const group = this.#services.get(instance.service);

        group.delete(id);
        this.#instances.delete(id);

        if (group.size === 0) {
            this.#services.delete(instance.service);
        }

        this.#emitEvent("DEREGISTERED", instance);

        return true;
    }

    drain(id) {
        this.#assertOpen();

        const instance = this.#instances.get(id);

        if (!instance) {
            throw new DiscoveryError("Unknown instance");
        }

        instance.status = Status.DRAINING;

        this.#emitEvent("DRAINING", instance);
    }

    // ---------------------------------------------------
    // Discovery with predicates
    // ---------------------------------------------------

    discover(service, options = {}) {
        this.#assertOpen();

        const group = this.#services.get(service);

        if (!group) return [];

        const {
            version,
            metadata = {}
        } = options;

        return [...group.values()].filter(instance => {
            if (instance.status !== Status.HEALTHY) {
                return false;
            }

            if (
                version !== undefined &&
                instance.version !== version
            ) {
                return false;
            }

            return Object.entries(metadata).every(
                ([key, value]) =>
                    instance.metadata[key] === value
            );
        });
    }

    // ---------------------------------------------------
    // Round-robin discovery
    // ---------------------------------------------------

    resolve(service, options = {}) {
        const candidates = this.discover(service, options);

        if (candidates.length === 0) {
            throw new ServiceUnavailableError(
                `No healthy instance for ${service}`
            );
        }

        const current = this.#roundRobin.get(service) || 0;

        const selected = candidates[
            current % candidates.length
        ];

        this.#roundRobin.set(service, current + 1);

        return this.#endpoint(selected);
    }

    // ---------------------------------------------------
    // Weighted random selection
    // ---------------------------------------------------

    resolveWeighted(service) {
        const candidates = this.discover(service);

        if (!candidates.length) {
            throw new ServiceUnavailableError(service);
        }

        const totalWeight = candidates.reduce(
            (sum, instance) => sum + instance.weight,
            0
        );

        let position = Math.random() * totalWeight;

        for (const instance of candidates) {
            position -= instance.weight;

            if (position < 0) {
                return this.#endpoint(instance);
            }
        }

        return this.#endpoint(candidates.at(-1));
    }

    #endpoint(instance) {
        return Object.freeze({
            id: instance.id,
            service: instance.service,
            address: `${instance.host}:${instance.port}`,
            version: instance.version,
            metadata: instance.metadata
        });
    }

    // ---------------------------------------------------
    // Expiration
    // ---------------------------------------------------

    cleanupExpired() {
        this.#assertOpen();

        const now = Date.now();
        const expired = [];

        for (const instance of this.#instances.values()) {
            if (
                now - instance.lastHeartbeat > instance.ttl
            ) {
                expired.push(instance.id);
            }
        }

        for (const id of expired) {
            const instance = this.#instances.get(id);

            if (instance) {
                instance.status = "EXPIRED";
                this.deregister(id);
            }
        }

        return expired.length;
    }

    // ---------------------------------------------------
    // Registry monitoring
    // ---------------------------------------------------

    inventory() {
        this.#assertOpen();

        const result = {};

        for (const [service, instances] of this.#services) {
            const counts = {};

            for (const instance of instances.values()) {
                counts[instance.status] =
                    (counts[instance.status] || 0) + 1;
            }

            result[service] = counts;
        }

        return result;
    }

    async discoverAsync(service, options = {}) {
        // Yield control to the event loop before resolution.
        await new Promise(resolve => setImmediate(resolve));

        return this.discover(service, options);
    }

    close() {
        if (this.#closed) return;

        this.#closed = true;

        this.#services.clear();
        this.#instances.clear();
        this.#roundRobin.clear();

        this.removeAllListeners();
    }
}

// -------------------------------------------------------
// Periodic registry maintenance
// -------------------------------------------------------

class RegistryMonitor {

    #registry;
    #timer = null;

    constructor(registry) {
        this.#registry = registry;
    }

    start(intervalMs = 5000) {
        if (!Number.isInteger(intervalMs) || intervalMs < 100) {
            throw new ValidationError("Invalid monitoring interval");
        }

        if (this.#timer) return;

        this.#timer = setInterval(() => {
            try {
                const expired = this.#registry.cleanupExpired();

                if (expired > 0) {
                    console.log(`Expired instances: ${expired}`);
                }
            } catch (error) {
                console.error("Registry maintenance failed:", error.message);
            }
        }, intervalMs);

        this.#timer.unref();
    }

    stop() {
        if (this.#timer) {
            clearInterval(this.#timer);
            this.#timer = null;
        }
    }
}

// -------------------------------------------------------
// Demonstration and tests
// -------------------------------------------------------

async function main() {

    const registry = new ServiceRegistry();

    registry.on("registry-event", event => {
        console.log(
            `[EVENT] ${event.type}: ${event.service} (${event.instanceId})`
        );
    });

    const monitor = new RegistryMonitor(registry);

    try {
        console.log("\nREGISTERING SERVICES");

        const paymentA = registry.register({
            service: "payment-service",
            host: "10.10.0.11",
            port: 8080,
            version: "v1",
            ttl: 60000,
            weight: 3,
            metadata: {
                region: "asia",
                environment: "production"
            }
        });

        const paymentB = registry.register({
            service: "payment-service",
            host: "10.10.0.12",
            port: 8080,
            version: "v1",
            ttl: 60000,
            weight: 1,
            metadata: {
                region: "asia",
                environment: "production"
            }
        });

        registry.register({
            service: "inventory-service",
            host: "10.10.1.20",
            port: 9000,
            version: "v2",
            ttl: 60000,
            metadata: {
                region: "europe",
                environment: "staging"
            }
        });

        console.log("\nDISCOVERY");

        const instances = await registry.discoverAsync(
            "payment-service",
            {
                version: "v1",
                metadata: {
                    environment: "production"
                }
            }
        );

        console.log(instances.map(i => ({
            id: i.id,
            address: `${i.host}:${i.port}`
        })));

        console.log("\nROUND ROBIN");

        for (let i = 0; i < 4; i++) {
            console.log(registry.resolve("payment-service"));
        }

        console.log("\nWEIGHTED SELECTION");

        console.log(registry.resolveWeighted("payment-service"));

        console.log("\nHEALTH MANAGEMENT");

        registry.setHealth(paymentB, false);

        console.log(
            "Available:",
            registry.discover("payment-service").length
        );

        registry.setHealth(paymentB, true);
        registry.heartbeat(paymentA);

        console.log("\nGRACEFUL DRAINING");

        registry.drain(paymentB);

        console.log(
            "Available after draining:",
            registry.discover("payment-service").length
        );

        console.log("\nREGISTRY INVENTORY");

        console.log(JSON.stringify(registry.inventory(), null, 2));

        console.log("\nAUTOMATED VALIDATION");

        if (registry.discover("payment-service").length !== 1) {
            throw new Error("Discovery validation failed");
        }

        if (!registry.deregister(paymentB)) {
            throw new Error("Deregistration failed");
        }

        if (registry.deregister(paymentB)) {
            throw new Error("Duplicate deregistration accepted");
        }

        try {
            registry.resolve("unknown-service");
            throw new Error("Missing service was incorrectly resolved");
        } catch (error) {
            if (!(error instanceof ServiceUnavailableError)) {
                throw error;
            }
        }

        console.log("All tests passed.");

        monitor.start(5000);

    } finally {
        monitor.stop();
        registry.close();
    }
}

main().catch(error => {
    console.error("Application failure:", error);
    process.exitCode = 1;
});
