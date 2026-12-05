"use strict";

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

const ComponentState = Object.freeze({
    HEALTHY: "HEALTHY",
    DEGRADED: "DEGRADED",
    FAILED: "FAILED",
    RECOVERING: "RECOVERING"
});

const CircuitState = Object.freeze({
    CLOSED: "CLOSED",
    OPEN: "OPEN",
    HALF_OPEN: "HALF_OPEN"
});

class ServiceError extends Error {
    constructor(message, code = "SERVICE_ERROR") {
        super(message);
        this.name = "ServiceError";
        this.code = code;
    }
}

class Component {
    constructor({ name, capacity, latencyMs }) {
        if (!name || !Number.isInteger(capacity) || capacity <= 0) {
            throw new TypeError("Invalid component configuration");
        }

        if (!Number.isFinite(latencyMs) || latencyMs < 0) {
            throw new TypeError("Invalid latency");
        }

        this.name = name;
        this.capacity = capacity;
        this.latencyMs = latencyMs;
        this.state = ComponentState.HEALTHY;
        this.active = 0;
        this.failNext = false;
        this.metrics = {
            successes: 0,
            failures: 0
        };
    }

    async execute(request) {
        if (
            this.state !== ComponentState.HEALTHY &&
            this.state !== ComponentState.DEGRADED
        ) {
            this.metrics.failures++;
            throw new ServiceError(
                `${this.name} is unavailable`,
                "UNAVAILABLE"
            );
        }

        if (this.active >= this.capacity) {
            this.metrics.failures++;
            throw new ServiceError(
                `${this.name} is overloaded`,
                "OVERLOAD"
            );
        }

        this.active++;

        try {
            if (this.failNext) {
                this.failNext = false;
                throw new ServiceError(
                    "Simulated component failure",
                    "INJECTED_FAILURE"
                );
            }

            // A real implementation would use a network timeout and
            // an asynchronous dependency call here.
            await Promise.resolve();

            this.metrics.successes++;

            return {
                requestId: request.id,
                component: this.name,
                latencyMs: this.latencyMs,
                state: this.state
            };
        } catch (error) {
            this.metrics.failures++;
            throw error;
        } finally {
            this.active--;
        }
    }

    fail() {
        this.state = ComponentState.FAILED;
    }

    degrade() {
        this.state = ComponentState.DEGRADED;
    }

    recover() {
        this.state = ComponentState.RECOVERING;
        this.failNext = false;
        this.state = ComponentState.HEALTHY;
    }
}

class CircuitBreaker {
    constructor({ threshold = 3, resetAfterMs = 5000 } = {}) {
        if (
            !Number.isInteger(threshold) ||
            threshold < 1 ||
            !Number.isFinite(resetAfterMs) ||
            resetAfterMs < 0
        ) {
            throw new TypeError("Invalid circuit breaker policy");
        }

        this.threshold = threshold;
        this.resetAfterMs = resetAfterMs;
        this.state = CircuitState.CLOSED;
        this.failures = 0;
        this.openedAt = null;
    }

    canExecute(now = Date.now()) {
        if (this.state === CircuitState.CLOSED) {
            return true;
        }

        if (this.state === CircuitState.HALF_OPEN) {
            return true;
        }

        if (now - this.openedAt >= this.resetAfterMs) {
            this.state = CircuitState.HALF_OPEN;
            return true;
        }

        return false;
    }

    success() {
        this.failures = 0;
        this.state = CircuitState.CLOSED;
        this.openedAt = null;
    }

    failure(now = Date.now()) {
        this.failures++;

        if (
            this.state === CircuitState.HALF_OPEN ||
            this.failures >= this.threshold
        ) {
            this.state = CircuitState.OPEN;
            this.openedAt = now;
        }
    }
}

class RetryPolicy {
    constructor({ maxAttempts = 3, baseDelayMs = 100, maxDelayMs = 2000 } = {}) {
        if (
            !Number.isInteger(maxAttempts) ||
            maxAttempts < 1 ||
            baseDelayMs < 0 ||
            maxDelayMs < baseDelayMs
        ) {
            throw new TypeError("Invalid retry configuration");
        }

        this.maxAttempts = maxAttempts;
        this.baseDelayMs = baseDelayMs;
        this.maxDelayMs = maxDelayMs;
    }

    delay(attempt) {
        return Math.min(
            this.maxDelayMs,
            this.baseDelayMs * (2 ** attempt)
        );
    }
}

class FaultToleranceController extends EventEmitter {
    constructor(components, breaker, retryPolicy) {
        super();

        if (!Array.isArray(components) || components.length === 0) {
            throw new TypeError("At least one component is required");
        }

        const names = components.map(component => component.name);

        if (new Set(names).size !== names.length) {
            throw new TypeError("Component names must be unique");
        }

        this.components = components;
        this.breaker = breaker;
        this.retryPolicy = retryPolicy;
        this.cursor = 0;

        this.metrics = {
            requests: 0,
            failovers: 0,
            fallbacks: 0
        };

        this.fallbackCache = new Map();
    }

    registerFallback(key, value) {
        if (!key || value === undefined) {
            throw new TypeError("Fallback key and value are required");
        }

        this.fallbackCache.set(key, structuredClone(value));
    }

    selectComponent() {
        const count = this.components.length;

        for (let offset = 0; offset < count; offset++) {
            const index = (this.cursor + offset) % count;
            const component = this.components[index];

            if (
                component.state === ComponentState.HEALTHY ||
                component.state === ComponentState.DEGRADED
            ) {
                if (index !== this.cursor) {
                    this.metrics.failovers++;
                    this.emit("failover", {
                        component: component.name
                    });
                }

                this.cursor = index;
                return component;
            }
        }

        return null;
    }

    async process(payload, options = {}) {
        if (!payload || typeof payload !== "object") {
            throw new TypeError("Request payload must be an object");
        }

        const request = {
            id: options.requestId || randomUUID(),
            payload
        };

        this.metrics.requests++;

        if (!this.breaker.canExecute()) {
            return this.fallback(
                request,
                "Circuit breaker prevents dependency execution"
            );
        }

        for (
            let attempt = 0;
            attempt < this.retryPolicy.maxAttempts;
            attempt++
        ) {
            const component = this.selectComponent();

            if (!component) {
                break;
            }

            try {
                const result = await component.execute(request);

                this.breaker.success();

                const response = {
                    success: true,
                    mode: component.state === ComponentState.DEGRADED
                        ? "degraded"
                        : "normal",
                    attempts: attempt + 1,
                    data: result
                };

                this.emit("request:success", response);
                return response;
            } catch (error) {
                this.breaker.failure();

                this.emit("request:failure", {
                    requestId: request.id,
                    component: component.name,
                    error: error.message,
                    attempt: attempt + 1
                });

                if (this.breaker.state === CircuitState.OPEN) {
                    break;
                }

                if (attempt + 1 < this.retryPolicy.maxAttempts) {
                    await new Promise(resolve =>
                        setTimeout(
                            resolve,
                            this.retryPolicy.delay(attempt)
                        )
                    );
                }
            }
        }

        return this.fallback(request, "All execution attempts failed");
    }

    fallback(request, reason) {
        this.metrics.fallbacks++;

        const cached = this.fallbackCache.get(
            request.payload.resource
        );

        const response = {
            success: cached !== undefined,
            mode: "fallback",
            reason,
            data: cached === undefined
                ? { message: "Essential service temporarily unavailable" }
                : structuredClone(cached)
        };

        this.emit("degraded:response", {
            requestId: request.id,
            reason,
            cached: cached !== undefined
        });

        return response;
    }

    recover() {
        for (const component of this.components) {
            component.recover();
        }

        this.breaker.success();
        this.cursor = 0;

        this.emit("system:recovered");
    }

    report() {
        return {
            metrics: { ...this.metrics },
            circuitState: this.breaker.state,
            components: this.components.map(component => ({
                name: component.name,
                state: component.state,
                metrics: { ...component.metrics }
            }))
        };
    }
}

async function main() {
    const primary = new Component({
        name: "primary-api",
        capacity: 100,
        latencyMs: 20
    });

    const replica = new Component({
        name: "secondary-api",
        capacity: 100,
        latencyMs: 35
    });

    const controller = new FaultToleranceController(
        [primary, replica],
        new CircuitBreaker({
            threshold: 3,
            resetAfterMs: 5000
        }),
        new RetryPolicy({
            maxAttempts: 2,
            baseDelayMs: 10
        })
    );

    controller.on("failover", event => {
        console.log("FAILOVER:", event.component);
    });

    controller.on("request:failure", event => {
        console.log("REQUEST FAILURE:", event);
    });

    controller.on("degraded:response", event => {
        console.log("DEGRADED MODE:", event);
    });

    controller.registerFallback("product-catalog", {
        products: ["Product A", "Product B"],
        source: "cached"
    });

    console.log("\n1. Normal operation");

    console.log(await controller.process({
        resource: "product-catalog"
    }));

    console.log("\n2. Primary failure");

    primary.fail();

    console.log(await controller.process({
        resource: "product-catalog"
    }));

    console.log("\n3. All replicas unavailable");

    replica.fail();

    console.log(await controller.process({
        resource: "product-catalog"
    }));

    console.log("\n4. Recovery");

    controller.recover();

    console.log(await controller.process({
        resource: "product-catalog"
    }));

    console.log("\nOPERATIONAL REPORT");
    console.log(JSON.stringify(controller.report(), null, 2));
}

main().catch(error => {
    console.error("Fatal execution error:", error);
    process.exitCode = 1;
});
