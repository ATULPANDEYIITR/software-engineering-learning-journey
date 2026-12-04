"use strict";

/*
 * Resilience Engineering
 * Asynchronous timeouts, exponential retries, circuit breakers,
 * event-driven monitoring, and idempotent request handling.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

class TransientError extends Error {
    constructor(message) {
        super(message);
        this.name = "TransientError";
    }
}

class PermanentError extends Error {
    constructor(message) {
        super(message);
        this.name = "PermanentError";
    }
}

class RequestTimeoutError extends TransientError {
    constructor(timeout) {
        super(`Request exceeded ${timeout} ms`);
        this.name = "RequestTimeoutError";
    }
}

class CircuitOpenError extends Error {
    constructor() {
        super("Circuit breaker is OPEN");
        this.name = "CircuitOpenError";
    }
}

class RetryPolicy {
    constructor({
        maxAttempts = 3,
        initialDelayMs = 100,
        maxDelayMs = 2000,
        multiplier = 2,
        jitter = 0.2,
        timeoutMs = 1500
    } = {}) {
        if (!Number.isInteger(maxAttempts) || maxAttempts < 1) {
            throw new RangeError("maxAttempts must be a positive integer");
        }

        if (initialDelayMs < 0 || maxDelayMs < 0) {
            throw new RangeError("Delays cannot be negative");
        }

        if (multiplier < 1 || jitter < 0 || jitter > 1) {
            throw new RangeError("Invalid retry configuration");
        }

        if (timeoutMs <= 0) {
            throw new RangeError("timeoutMs must be positive");
        }

        this.maxAttempts = maxAttempts;
        this.initialDelayMs = initialDelayMs;
        this.maxDelayMs = maxDelayMs;
        this.multiplier = multiplier;
        this.jitter = jitter;
        this.timeoutMs = timeoutMs;

        Object.freeze(this);
    }

    delay(attempt) {
        const base = Math.min(
            this.initialDelayMs *
                this.multiplier ** (attempt - 1),
            this.maxDelayMs
        );

        const variation =
            base * this.jitter * (2 * Math.random() - 1);

        return Math.max(0, base + variation);
    }
}

class CircuitBreaker extends EventEmitter {
    constructor({
        failureThreshold = 3,
        recoveryTimeoutMs = 5000,
        halfOpenMaxCalls = 1
    } = {}) {
        super();

        if (!Number.isInteger(failureThreshold) || failureThreshold < 1) {
            throw new RangeError("Invalid failure threshold");
        }

        if (recoveryTimeoutMs < 0 || halfOpenMaxCalls < 1) {
            throw new RangeError("Invalid circuit configuration");
        }

        this.failureThreshold = failureThreshold;
        this.recoveryTimeoutMs = recoveryTimeoutMs;
        this.halfOpenMaxCalls = halfOpenMaxCalls;

        this.state = "CLOSED";
        this.failures = 0;
        this.openedAt = null;
        this.probes = 0;
    }

    transition(nextState, reason) {
        const previous = this.state;

        if (previous === nextState) return;

        this.state = nextState;

        this.emit("stateChanged", {
            previous,
            current: nextState,
            reason,
            timestamp: new Date().toISOString()
        });
    }

    acquirePermit() {
        if (this.state === "CLOSED") {
            return true;
        }

        if (this.state === "OPEN") {
            const elapsed = Date.now() - this.openedAt;

            if (elapsed < this.recoveryTimeoutMs) {
                return false;
            }

            this.probes = 0;
            this.transition("HALF_OPEN", "Recovery interval elapsed");
        }

        if (this.state === "HALF_OPEN") {
            if (this.probes >= this.halfOpenMaxCalls) {
                return false;
            }

            this.probes++;
            return true;
        }

        return false;
    }

    recordSuccess() {
        this.failures = 0;
        this.probes = 0;
        this.openedAt = null;
        this.transition("CLOSED", "Successful operation");
    }

    recordFailure(error) {
        if (this.state === "HALF_OPEN") {
            this.openedAt = Date.now();
            this.probes = 0;
            this.transition("OPEN", "Recovery probe failed");
            return;
        }

        this.failures++;

        this.emit("failureRecorded", {
            failures: this.failures,
            message: error.message
        });

        if (this.failures >= this.failureThreshold) {
            this.openedAt = Date.now();
            this.transition("OPEN", "Failure threshold reached");
        }
    }

    snapshot() {
        return Object.freeze({
            state: this.state,
            failures: this.failures,
            probes: this.probes,
            openedAt: this.openedAt
        });
    }
}

function sleep(milliseconds) {
    return new Promise(resolve => setTimeout(resolve, milliseconds));
}

/*
 * The timeout races the operation and aborts its signal.
 * The transport must honor AbortSignal to stop underlying work.
 */
async function executeWithTimeout(operation, timeoutMs) {
    const controller = new AbortController();
    let timer;

    const operationPromise = Promise.resolve().then(
        () => operation(controller.signal)
    );

    const timeoutPromise = new Promise((_, reject) => {
        timer = setTimeout(() => {
            controller.abort();

            reject(new RequestTimeoutError(timeoutMs));
        }, timeoutMs);
    });

    try {
        return await Promise.race([
            operationPromise,
            timeoutPromise
        ]);
    } finally {
        clearTimeout(timer);
    }
}

class ResilientClient extends EventEmitter {
    constructor(policy, breaker) {
        super();

        this.policy = policy;
        this.breaker = breaker;
        this.metrics = {
            requests: 0,
            successes: 0,
            failures: 0,
            retries: 0,
            rejected: 0,
            timeouts: 0
        };

        this.breaker.on("stateChanged", event => {
            this.emit("circuit", event);
        });
    }

    async execute(operation, {
        requestId = randomUUID(),
        timeoutMs = this.policy.timeoutMs
    } = {}) {
        if (typeof operation !== "function") {
            throw new TypeError("operation must be a function");
        }

        if (timeoutMs <= 0) {
            throw new RangeError("timeoutMs must be positive");
        }

        this.metrics.requests++;

        const started = Date.now();

        if (!this.breaker.acquirePermit()) {
            this.metrics.rejected++;

            return {
                success: false,
                requestId,
                attempts: 0,
                error: "Circuit is OPEN or probe capacity is exhausted"
            };
        }

        for (
            let attempt = 1;
            attempt <= this.policy.maxAttempts;
            attempt++
        ) {
            this.emit("attemptStarted", {
                requestId,
                attempt
            });

            try {
                const value = await executeWithTimeout(
                    operation,
                    timeoutMs
                );

                this.breaker.recordSuccess();
                this.metrics.successes++;

                return {
                    success: true,
                    requestId,
                    attempts: attempt,
                    value,
                    durationMs: Date.now() - started
                };
            } catch (error) {
                const transient =
                    error instanceof TransientError ||
                    error instanceof RequestTimeoutError;

                if (error instanceof RequestTimeoutError) {
                    this.metrics.timeouts++;
                }

                this.emit("attemptFailed", {
                    requestId,
                    attempt,
                    error: error.message,
                    transient
                });

                if (!transient) {
                    this.metrics.failures++;

                    return {
                        success: false,
                        requestId,
                        attempts: attempt,
                        error: error.message,
                        durationMs: Date.now() - started
                    };
                }

                this.breaker.recordFailure(error);

                if (this.breaker.state === "OPEN") {
                    this.metrics.failures++;

                    return {
                        success: false,
                        requestId,
                        attempts: attempt,
                        error: "Circuit opened after failure",
                        durationMs: Date.now() - started
                    };
                }

                if (attempt === this.policy.maxAttempts) {
                    this.metrics.failures++;

                    return {
                        success: false,
                        requestId,
                        attempts: attempt,
                        error: error.message,
                        durationMs: Date.now() - started
                    };
                }

                this.metrics.retries++;

                const delay = this.policy.delay(attempt);

                this.emit("retryScheduled", {
                    requestId,
                    nextAttempt: attempt + 1,
                    delayMs: delay
                });

                await sleep(delay);
            }
        }

        this.metrics.failures++;

        return {
            success: false,
            requestId,
            attempts: this.policy.maxAttempts,
            error: "Retry limit exhausted"
        };
    }
}

/*
 * A minimal idempotent service.
 * Repeated keys return the original result instead of duplicating
 * the business operation.
 */
class PaymentService {
    constructor() {
        this.results = new Map();
        this.temporaryFailures = 2;
    }

    async charge({ idempotencyKey, amount }, signal) {
        if (!idempotencyKey || amount <= 0) {
            throw new PermanentError("Invalid payment request");
        }

        if (signal.aborted) {
            throw new RequestTimeoutError(0);
        }

        if (this.results.has(idempotencyKey)) {
            return this.results.get(idempotencyKey);
        }

        if (this.temporaryFailures > 0) {
            this.temporaryFailures--;
            throw new TransientError("Payment service unavailable");
        }

        const result = Object.freeze({
            transactionId: randomUUID(),
            amount,
            status: "COMPLETED"
        });

        this.results.set(idempotencyKey, result);

        return result;
    }
}

async function main() {
    const policy = new RetryPolicy({
        maxAttempts: 4,
        initialDelayMs: 50,
        maxDelayMs: 500,
        multiplier: 2,
        jitter: 0.1,
        timeoutMs: 1000
    });

    const breaker = new CircuitBreaker({
        failureThreshold: 5,
        recoveryTimeoutMs: 2000,
        halfOpenMaxCalls: 1
    });

    const client = new ResilientClient(policy, breaker);
    const payments = new PaymentService();

    client.on("circuit", event => {
        console.log("CIRCUIT:", event);
    });

    client.on("retryScheduled", event => {
        console.log("RETRY:", event);
    });

    client.on("attemptFailed", event => {
        console.log("FAILURE:", event);
    });

    const payment = await client.execute(
        signal => payments.charge({
            idempotencyKey: "ORDER-10001",
            amount: 2500
        }, signal)
    );

    console.log("\nPayment result:");
    console.log(payment);

    const repeated = await client.execute(
        signal => payments.charge({
            idempotencyKey: "ORDER-10001",
            amount: 2500
        }, signal)
    );

    console.log("\nIdempotency result:");
    console.log(repeated);

    console.log("\nCircuit snapshot:");
    console.log(breaker.snapshot());

    console.log("\nMetrics:");
    console.log(client.metrics);
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
