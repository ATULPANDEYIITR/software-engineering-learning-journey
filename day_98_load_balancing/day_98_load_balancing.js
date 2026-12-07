"use strict";

/**
 * Load Balancing: Algorithms, Health Checks, and Failover
 *
 * Node.js standard-library implementation.
 *
 * Features:
 * - Round Robin
 * - Weighted Round Robin
 * - Least Connections
 * - Consistent Hashing
 * - Asynchronous backend processing
 * - Health monitoring
 * - Automatic failover
 * - Event-driven state changes
 * - Request metrics
 *
 * Runtime: Node.js 18+
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const fs = require("node:fs/promises");

const Health = Object.freeze({
    HEALTHY: "healthy",
    UNHEALTHY: "unhealthy",
    RECOVERING: "recovering",
    DISABLED: "disabled"
});

const Algorithm = Object.freeze({
    ROUND_ROBIN: "round_robin",
    WEIGHTED_ROUND_ROBIN: "weighted_round_robin",
    LEAST_CONNECTIONS: "least_connections",
    CONSISTENT_HASH: "consistent_hash"
});

class LoadBalancerError extends Error {}

class NoHealthyServersError extends LoadBalancerError {}

class RequestFailureError extends LoadBalancerError {}

/**
 * Backend representation.
 */
class Backend {
    constructor({
        id,
        host,
        port,
        weight = 1,
        maxConnections = 100,
        latencyMs = 10
    }) {
        if (!id || !host) {
            throw new TypeError("Backend ID and host are required");
        }

        if (!Number.isInteger(port) || port < 1 || port > 65535) {
            throw new RangeError("Invalid backend port");
        }

        if (!Number.isInteger(weight) || weight <= 0) {
            throw new RangeError("Weight must be positive");
        }

        if (!Number.isInteger(maxConnections) || maxConnections <= 0) {
            throw new RangeError("Invalid connection limit");
        }

        if (!Number.isFinite(latencyMs) || latencyMs < 0) {
            throw new RangeError("Invalid latency");
        }

        this.id = id;
        this.host = host;
        this.port = port;
        this.weight = weight;
        this.maxConnections = maxConnections;
        this.latencyMs = latencyMs;

        this.status = Health.HEALTHY;
        this.activeConnections = 0;
        this.consecutiveFailures = 0;
        this.consecutiveSuccesses = 0;

        this.totalRequests = 0;
        this.totalFailures = 0;
        this.available = true;
    }

    get eligible() {
        return (
            this.status === Health.HEALTHY &&
            this.activeConnections < this.maxConnections
        );
    }

    async process(request) {
        if (!this.available) {
            throw new Error(`Backend ${this.id} unavailable`);
        }

        // Simulates asynchronous network and application processing.
        await new Promise(resolve => setTimeout(resolve, this.latencyMs));

        return {
            backend: this.id,
            requestId: request.id,
            path: request.path,
            statusCode: 200
        };
    }
}

/**
 * Health monitor with configurable thresholds.
 */
class HealthMonitor extends EventEmitter {
    constructor({
        failureThreshold = 2,
        recoveryThreshold = 2
    } = {}) {
        super();

        if (failureThreshold < 1 || recoveryThreshold < 1) {
            throw new RangeError("Health thresholds must be positive");
        }

        this.failureThreshold = failureThreshold;
        this.recoveryThreshold = recoveryThreshold;
    }

    async probe(backend, probeFunction = null) {
        if (backend.status === Health.DISABLED) {
            return backend.status;
        }

        let healthy;

        try {
            healthy = probeFunction
                ? await probeFunction(backend)
                : backend.available;
        } catch {
            healthy = false;
        }

        const previous = backend.status;

        if (healthy) {
            backend.consecutiveFailures = 0;
            backend.consecutiveSuccesses++;

            if (backend.status !== Health.HEALTHY) {
                if (
                    backend.consecutiveSuccesses >=
                    this.recoveryThreshold
                ) {
                    backend.status = Health.HEALTHY;
                    backend.consecutiveSuccesses = 0;
                } else {
                    backend.status = Health.RECOVERING;
                }
            }
        } else {
            backend.consecutiveSuccesses = 0;
            backend.consecutiveFailures++;

            if (
                backend.consecutiveFailures >= this.failureThreshold
            ) {
                backend.status = Health.UNHEALTHY;
            }
        }

        if (previous !== backend.status) {
            this.emit("statusChanged", {
                backend: backend.id,
                previous,
                current: backend.status
            });
        }

        return backend.status;
    }
}

/**
 * Consistent hashing ring.
 */
class HashRing {
    constructor(virtualNodes = 100) {
        if (!Number.isInteger(virtualNodes) || virtualNodes <= 0) {
            throw new RangeError("Invalid virtual node count");
        }

        this.virtualNodes = virtualNodes;
        this.nodes = [];
    }

    hash(value) {
        const digest = crypto
            .createHash("sha256")
            .update(value)
            .digest();

        return digest.readBigUInt64BE(0);
    }

    rebuild(backends) {
        this.nodes = [];

        for (const backend of backends) {
            if (!backend.eligible) continue;

            for (let i = 0; i < this.virtualNodes; i++) {
                this.nodes.push({
                    position: this.hash(`${backend.id}:${i}`),
                    backend
                });
            }
        }

        this.nodes.sort((a, b) => {
            if (a.position < b.position) return -1;
            if (a.position > b.position) return 1;
            return a.backend.id.localeCompare(b.backend.id);
        });
    }

    select(key) {
        if (this.nodes.length === 0) return null;

        const position = this.hash(key);

        let low = 0;
        let high = this.nodes.length;

        // Binary search: O(log N).
        while (low < high) {
            const mid = Math.floor((low + high) / 2);

            if (this.nodes[mid].position < position) {
                low = mid + 1;
            } else {
                high = mid;
            }
        }

        return this.nodes[low % this.nodes.length].backend;
    }
}

class Metrics {
    constructor() {
        this.totalRequests = 0;
        this.successfulRequests = 0;
        this.failedRequests = 0;
        this.failoverAttempts = 0;
        this.failoverSuccesses = 0;
        this.totalLatencyMs = 0;
    }

    report() {
        return {
            totalRequests: this.totalRequests,
            successfulRequests: this.successfulRequests,
            failedRequests: this.failedRequests,
            failoverAttempts: this.failoverAttempts,
            failoverSuccesses: this.failoverSuccesses,
            successRate: this.totalRequests
                ? Number(
                    (
                        this.successfulRequests /
                        this.totalRequests *
                        100
                    ).toFixed(2)
                )
                : 0,
            averageLatencyMs: this.successfulRequests
                ? Number(
                    (
                        this.totalLatencyMs /
                        this.successfulRequests
                    ).toFixed(2)
                )
                : 0
        };
    }
}

class LoadBalancer extends EventEmitter {
    constructor({
        backends,
        algorithm = Algorithm.ROUND_ROBIN,
        failureThreshold = 2,
        recoveryThreshold = 2,
        maxFailoverAttempts = 2
    }) {
        super();

        if (!Array.isArray(backends) || backends.length === 0) {
            throw new TypeError("At least one backend is required");
        }

        this.backends = new Map();

        for (const backend of backends) {
            if (this.backends.has(backend.id)) {
                throw new Error(`Duplicate backend: ${backend.id}`);
            }

            this.backends.set(backend.id, backend);
        }

        if (!Object.values(Algorithm).includes(algorithm)) {
            throw new Error("Unsupported algorithm");
        }

        if (
            !Number.isInteger(maxFailoverAttempts) ||
            maxFailoverAttempts < 0
        ) {
            throw new RangeError("Invalid failover limit");
        }

        this.algorithm = algorithm;
        this.maxFailoverAttempts = maxFailoverAttempts;

        this.monitor = new HealthMonitor({
            failureThreshold,
            recoveryThreshold
        });

        this.ring = new HashRing();
        this.ring.rebuild([...this.backends.values()]);

        this.roundRobinIndex = 0;
        this.currentWeights = new Map();

        for (const backend of backends) {
            this.currentWeights.set(backend.id, 0);
        }

        this.metrics = new Metrics();

        this.monitor.on("statusChanged", event => {
            this.emit("health", event);
            this.ring.rebuild([...this.backends.values()]);
        });
    }

    get availableBackends() {
        return [...this.backends.values()].filter(
            backend => backend.eligible
        );
    }

    selectBackend(request, excluded = new Set()) {
        const candidates = this.availableBackends.filter(
            backend => !excluded.has(backend.id)
        );

        if (candidates.length === 0) {
            throw new NoHealthyServersError(
                "No eligible backend available"
            );
        }

        switch (this.algorithm) {
            case Algorithm.ROUND_ROBIN: {
                const selected =
                    candidates[
                        this.roundRobinIndex % candidates.length
                    ];

                this.roundRobinIndex++;
                return selected;
            }

            case Algorithm.WEIGHTED_ROUND_ROBIN: {
                const totalWeight = candidates.reduce(
                    (sum, backend) => sum + backend.weight,
                    0
                );

                let selected = null;
                let highest = -Infinity;

                for (const backend of candidates) {
                    const value =
                        this.currentWeights.get(backend.id) +
                        backend.weight;

                    this.currentWeights.set(backend.id, value);

                    if (value > highest) {
                        highest = value;
                        selected = backend;
                    }
                }

                this.currentWeights.set(
                    selected.id,
                    this.currentWeights.get(selected.id) -
                    totalWeight
                );

                return selected;
            }

            case Algorithm.LEAST_CONNECTIONS:
                return candidates.sort((a, b) => {
                    const first =
                        a.activeConnections / a.weight;
                    const second =
                        b.activeConnections / b.weight;

                    return first - second ||
                        a.id.localeCompare(b.id);
                })[0];

            case Algorithm.CONSISTENT_HASH: {
                this.ring.rebuild(candidates);
                const selected = this.ring.select(
                    request.clientKey || request.clientIp
                );

                if (selected && !excluded.has(selected.id)) {
                    return selected;
                }

                return candidates[0];
            }

            default:
                throw new Error("Unknown balancing algorithm");
        }
    }

    async runHealthChecks(probeFunction = null) {
        const results = await Promise.all(
            [...this.backends.values()].map(
                backend => this.monitor.probe(
                    backend,
                    probeFunction
                )
            )
        );

        return results;
    }

    validateRequest(request) {
        if (
            !request ||
            typeof request.id !== "string" ||
            !request.id.trim()
        ) {
            throw new TypeError("Request ID is required");
        }

        if (
            typeof request.path !== "string" ||
            !request.path.startsWith("/")
        ) {
            throw new TypeError("Request path must start with /");
        }

        const method = (request.method || "GET").toUpperCase();

        return {
            ...request,
            method,
            retrySafe: ["GET", "HEAD", "OPTIONS"].includes(method)
        };
    }

    async dispatch(input) {
        const request = this.validateRequest(input);

        this.metrics.totalRequests++;

        const started = process.hrtime.bigint();
        const attempted = new Set();

        const maxAttempts = request.retrySafe
            ? 1 + this.maxFailoverAttempts
            : 1;

        try {
            for (let attempt = 0; attempt < maxAttempts; attempt++) {
                const backend = this.selectBackend(
                    request,
                    attempted
                );

                attempted.add(backend.id);

                if (attempt > 0) {
                    this.metrics.failoverAttempts++;
                }

                backend.activeConnections++;
                backend.totalRequests++;

                try {
                    const response = await backend.process(request);

                    backend.consecutiveFailures = 0;
                    this.metrics.successfulRequests++;

                    if (attempt > 0) {
                        this.metrics.failoverSuccesses++;
                    }

                    const elapsed = Number(
                        process.hrtime.bigint() - started
                    ) / 1e6;

                    this.metrics.totalLatencyMs += elapsed;

                    this.emit("requestCompleted", {
                        requestId: request.id,
                        backend: backend.id,
                        elapsedMs: elapsed
                    });

                    return response;

                } catch (error) {
                    backend.totalFailures++;
                    backend.consecutiveFailures++;
                    backend.consecutiveSuccesses = 0;

                    if (
                        backend.consecutiveFailures >=
                        this.monitor.failureThreshold
                    ) {
                        backend.status = Health.UNHEALTHY;
                        this.ring.rebuild(this.availableBackends);

                        this.emit("health", {
                            backend: backend.id,
                            current: Health.UNHEALTHY
                        });
                    }

                    this.emit("backendFailure", {
                        backend: backend.id,
                        message: error.message
                    });

                    if (!request.retrySafe) {
                        throw error;
                    }
                } finally {
                    backend.activeConnections--;
                }
            }

            throw new RequestFailureError(
                `All attempts failed for ${request.id}`
            );

        } catch (error) {
            this.metrics.failedRequests++;

            if (error instanceof LoadBalancerError) {
                throw error;
            }

            throw new RequestFailureError(error.message);
        }
    }

    serverReport() {
        return [...this.backends.values()].map(backend => ({
            id: backend.id,
            endpoint: `${backend.host}:${backend.port}`,
            status: backend.status,
            weight: backend.weight,
            activeConnections: backend.activeConnections,
            totalRequests: backend.totalRequests,
            totalFailures: backend.totalFailures
        }));
    }

    async saveReport(filename) {
        const report = {
            generatedAt: new Date().toISOString(),
            metrics: this.metrics.report(),
            backends: this.serverReport()
        };

        // File permissions restrict access to the owner.
        await fs.writeFile(
            filename,
            JSON.stringify(report, null, 2),
            { mode: 0o600 }
        );

        return report;
    }
}

async function runTests() {
    const backend = new Backend({
        id: "test-1",
        host: "127.0.0.1",
        port: 8080
    });

    const monitor = new HealthMonitor({
        failureThreshold: 2,
        recoveryThreshold: 2
    });

    backend.available = false;

    await monitor.probe(backend);
    await monitor.probe(backend);

    if (backend.status !== Health.UNHEALTHY) {
        throw new Error("Health failure test failed");
    }

    backend.available = true;

    await monitor.probe(backend);
    await monitor.probe(backend);

    if (backend.status !== Health.HEALTHY) {
        throw new Error("Recovery test failed");
    }

    const balancer = new LoadBalancer({
        backends: [
            new Backend({
                id: "a",
                host: "10.0.0.1",
                port: 8080,
                weight: 3
            }),
            new Backend({
                id: "b",
                host: "10.0.0.2",
                port: 8080,
                weight: 1
            })
        ],
        algorithm: Algorithm.LEAST_CONNECTIONS
    });

    const result = await balancer.dispatch({
        id: "TEST-1",
        path: "/health",
        method: "GET"
    });

    if (result.statusCode !== 200) {
        throw new Error("Dispatch test failed");
    }

    console.log("All JavaScript tests passed.");
}

async function main() {
    await runTests();

    const balancer = new LoadBalancer({
        backends: [
            new Backend({
                id: "backend-1",
                host: "10.0.0.11",
                port: 8080,
                weight: 5,
                latencyMs: 15
            }),
            new Backend({
                id: "backend-2",
                host: "10.0.0.12",
                port: 8080,
                weight: 3,
                latencyMs: 25
            }),
            new Backend({
                id: "backend-3",
                host: "10.0.0.13",
                port: 8080,
                weight: 2,
                latencyMs: 10
            })
        ],
        algorithm: Algorithm.WEIGHTED_ROUND_ROBIN,
        maxFailoverAttempts: 2
    });

    balancer.on("health", event => {
        console.log("HEALTH EVENT", event);
    });

    balancer.on("backendFailure", event => {
        console.error("BACKEND FAILURE", event);
    });

    console.log("\nNORMAL TRAFFIC");

    for (let i = 1; i <= 6; i++) {
        const result = await balancer.dispatch({
            id: `REQ-${i}`,
            path: "/api/orders",
            method: "GET",
            clientKey: `customer-${i}`
        });

        console.log(result);
    }

    console.log("\nSIMULATED FAILURE");

    balancer.backends.get("backend-1").available = false;

    await balancer.runHealthChecks();
    await balancer.runHealthChecks();

    for (let i = 7; i <= 10; i++) {
        try {
            console.log(
                await balancer.dispatch({
                    id: `REQ-${i}`,
                    path: "/api/products",
                    method: "GET"
                })
            );
        } catch (error) {
            console.error(error.message);
        }
    }

    console.log("\nRECOVERY");

    balancer.backends.get("backend-1").available = true;

    await balancer.runHealthChecks();
    await balancer.runHealthChecks();

    console.log("\nMETRICS");
    console.log(balancer.metrics.report());

    console.log("\nBACKENDS");
    console.table(balancer.serverReport());

    await balancer.saveReport("load_balancer_report.json");
}

main().catch(error => {
    console.error("Application failure:", error);
    process.exitCode = 1;
});
