"use strict";

/*
 * Scalability Engineering
 * Event-driven horizontal and vertical scaling controller.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const fs = require("node:fs/promises");

class ValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "ValidationError";
    }
}

class ScalingError extends Error {
    constructor(message) {
        super(message);
        this.name = "ScalingError";
    }
}

const ScalingMode = Object.freeze({
    HORIZONTAL: "horizontal",
    VERTICAL: "vertical"
});

const ScalingAction = Object.freeze({
    OUT: "scale_out",
    IN: "scale_in",
    UP: "scale_up",
    DOWN: "scale_down",
    NONE: "no_change"
});

function validateNumber(value, name, minimum = 0) {
    if (
        typeof value !== "number" ||
        !Number.isFinite(value) ||
        value < minimum
    ) {
        throw new ValidationError(`${name} is invalid`);
    }
}

function validateMetrics(metrics) {
    validateNumber(metrics.incomingRps, "incomingRps");
    validateNumber(metrics.cpuPercent, "cpuPercent");
    validateNumber(metrics.memoryPercent, "memoryPercent");
    validateNumber(metrics.latencyMs, "latencyMs");
    validateNumber(metrics.errorRate, "errorRate");

    if (
        metrics.cpuPercent > 100 ||
        metrics.memoryPercent > 100 ||
        metrics.errorRate > 100
    ) {
        throw new ValidationError("Percentage exceeds 100");
    }
}

class Instance {
    constructor({
        id,
        cpuCores = 4,
        memoryGb = 16,
        monthlyCost = 200
    }) {
        if (!id || typeof id !== "string") {
            throw new ValidationError("Instance ID is required");
        }

        validateNumber(cpuCores, "cpuCores", 1);
        validateNumber(memoryGb, "memoryGb", 0.1);
        validateNumber(monthlyCost, "monthlyCost");

        this.id = id;
        this.cpuCores = cpuCores;
        this.memoryGb = memoryGb;
        this.monthlyCost = monthlyCost;
        this.active = true;
        this.requestsPerSecond = 0;
    }

    get capacity() {
        return this.cpuCores * 100;
    }
}

class Cluster {
    #instances = new Map();
    #sequence = 1;

    constructor() {
        this.events = [];
    }

    addInstance(config = {}) {
        const id = `node-${this.#sequence++}`;
        const instance = new Instance({ id, ...config });
        this.#instances.set(id, instance);
        return instance;
    }

    get activeInstances() {
        return [...this.#instances.values()].filter(
            instance => instance.active
        );
    }

    get totalCapacity() {
        return this.activeInstances.reduce(
            (sum, instance) => sum + instance.capacity,
            0
        );
    }

    get monthlyCost() {
        return this.activeInstances.reduce(
            (sum, instance) => sum + instance.monthlyCost,
            0
        );
    }

    distributeTraffic(incomingRps) {
        validateNumber(incomingRps, "incomingRps");

        const instances = this.activeInstances;
        const capacity = this.totalCapacity;

        if (capacity === 0) {
            throw new ScalingError("No active capacity");
        }

        for (const instance of instances) {
            instance.requestsPerSecond =
                incomingRps * instance.capacity / capacity;
        }
    }

    removeLeastLoaded() {
        const instances = this.activeInstances;

        if (instances.length <= 1) {
            throw new ScalingError(
                "Cannot remove the last active instance"
            );
        }

        const selected = instances.reduce(
            (least, current) =>
                current.requestsPerSecond < least.requestsPerSecond
                    ? current
                    : least
        );

        selected.active = false;
        selected.requestsPerSecond = 0;
        return selected;
    }

    record(event) {
        this.events.push(Object.freeze({
            timestamp: new Date().toISOString(),
            ...event,
            activeInstances: this.activeInstances.length,
            capacity: this.totalCapacity,
            monthlyCost: this.monthlyCost
        }));
    }

    snapshot() {
        return {
            instances: this.activeInstances.map(instance => ({
                id: instance.id,
                cpuCores: instance.cpuCores,
                memoryGb: instance.memoryGb,
                capacity: instance.capacity,
                requestsPerSecond: instance.requestsPerSecond
            })),
            totalCapacity: this.totalCapacity,
            monthlyCost: this.monthlyCost
        };
    }
}

class ScalingPolicy {
    constructor(options = {}) {
        this.cpuUpper = options.cpuUpper ?? 75;
        this.cpuLower = options.cpuLower ?? 30;
        this.memoryUpper = options.memoryUpper ?? 80;
        this.targetUtilization = options.targetUtilization ?? 60;
        this.latencyUpperMs = options.latencyUpperMs ?? 250;
        this.minInstances = options.minInstances ?? 2;
        this.maxInstances = options.maxInstances ?? 10;
        this.cooldownMs = options.cooldownMs ?? 60000;
        this.maxVerticalCores = options.maxVerticalCores ?? 32;
        this.maxVerticalMemoryGb =
            options.maxVerticalMemoryGb ?? 128;

        if (
            !(this.cpuLower > 0 &&
              this.cpuLower < this.cpuUpper &&
              this.cpuUpper <= 100)
        ) {
            throw new ValidationError("Invalid CPU thresholds");
        }

        if (
            this.minInstances < 1 ||
            this.maxInstances < this.minInstances
        ) {
            throw new ValidationError("Invalid instance limits");
        }

        if (this.cooldownMs < 0) {
            throw new ValidationError("Invalid cooldown");
        }
    }
}

class CapacityPlanner {
    static requiredInstances(
        incomingRps,
        capacityPerInstance,
        targetUtilization = 60
    ) {
        validateNumber(incomingRps, "incomingRps");
        validateNumber(capacityPerInstance, "capacityPerInstance", 1);

        if (!(targetUtilization > 0 && targetUtilization <= 100)) {
            throw new ValidationError("Invalid target utilization");
        }

        return Math.max(
            1,
            Math.ceil(
                incomingRps /
                (capacityPerInstance * targetUtilization / 100)
            )
        );
    }

    static distribute(incomingRps, weights) {
        validateNumber(incomingRps, "incomingRps");

        const totalWeight = weights.reduce((sum, value) => {
            validateNumber(value, "weight");
            return sum + value;
        }, 0);

        if (totalWeight <= 0) {
            throw new ScalingError("Distribution weights are empty");
        }

        return weights.map(
            weight => incomingRps * weight / totalWeight
        );
    }
}

class AutoscalingController extends EventEmitter {
    constructor(cluster, policy, clock = () => Date.now()) {
        super();
        this.cluster = cluster;
        this.policy = policy;
        this.clock = clock;
        this.lastScalingTime = -Infinity;
    }

    evaluate(metrics, mode) {
        validateMetrics(metrics);

        if (!Object.values(ScalingMode).includes(mode)) {
            throw new ValidationError("Unknown scaling mode");
        }

        if (
            this.clock() - this.lastScalingTime <
            this.policy.cooldownMs
        ) {
            return ScalingAction.NONE;
        }

        const count = this.cluster.activeInstances.length;

        if (count === 0) {
            throw new ScalingError("Cluster has no active instances");
        }

        const overloaded =
            metrics.cpuPercent >= this.policy.cpuUpper ||
            metrics.memoryPercent >= this.policy.memoryUpper ||
            metrics.latencyMs >= this.policy.latencyUpperMs;

        const underutilized =
            metrics.cpuPercent <= this.policy.cpuLower &&
            metrics.memoryPercent < 50 &&
            metrics.latencyMs < this.policy.latencyUpperMs / 2;

        let action = ScalingAction.NONE;
        let reason = "";

        if (mode === ScalingMode.HORIZONTAL) {
            if (
                overloaded &&
                count < this.policy.maxInstances
            ) {
                this.cluster.addInstance();
                action = ScalingAction.OUT;
                reason = "Capacity demand increased";
            } else if (
                underutilized &&
                count > this.policy.minInstances
            ) {
                this.cluster.removeLeastLoaded();
                action = ScalingAction.IN;
                reason = "Capacity demand decreased";
            }
        } else {
            const machine = [...this.cluster.activeInstances]
                .sort((a, b) => b.cpuCores - a.cpuCores)[0];

            if (overloaded) {
                if (
                    machine.cpuCores >= this.policy.maxVerticalCores ||
                    machine.memoryGb >= this.policy.maxVerticalMemoryGb
                ) {
                    return ScalingAction.NONE;
                }

                machine.cpuCores = Math.min(
                    machine.cpuCores * 2,
                    this.policy.maxVerticalCores
                );
                machine.memoryGb = Math.min(
                    machine.memoryGb * 2,
                    this.policy.maxVerticalMemoryGb
                );
                machine.monthlyCost *= 2;
                action = ScalingAction.UP;
                reason = "Machine resources increased";
            } else if (
                underutilized &&
                machine.cpuCores > 2 &&
                machine.memoryGb > 4
            ) {
                machine.cpuCores = Math.max(
                    2,
                    Math.floor(machine.cpuCores / 2)
                );
                machine.memoryGb = Math.max(
                    4,
                    machine.memoryGb / 2
                );
                machine.monthlyCost /= 2;
                action = ScalingAction.DOWN;
                reason = "Machine resources reduced";
            }
        }

        if (action !== ScalingAction.NONE) {
            this.lastScalingTime = this.clock();

            const event = {
                action,
                reason,
                mode
            };

            this.cluster.record(event);
            this.emit("scaled", event);
        }

        return action;
    }

    async evaluateAsync(metrics, mode) {
        // Yield execution so monitoring producers can continue.
        await new Promise(resolve => setImmediate(resolve));
        return this.evaluate(metrics, mode);
    }
}

class MonitoringService extends EventEmitter {
    constructor(controller) {
        super();
        this.controller = controller;

        this.on("metrics", ({ metrics, mode }) => {
            try {
                const action = controller.evaluate(metrics, mode);
                this.emit("evaluation", {
                    action,
                    snapshot: controller.cluster.snapshot()
                });
            } catch (error) {
                this.emit("monitoringError", error);
            }
        });
    }

    publish(metrics, mode) {
        this.emit("metrics", { metrics, mode });
    }
}

async function main() {
    const policy = new ScalingPolicy({
        minInstances: 2,
        maxInstances: 8,
        cooldownMs: 0
    });

    const cluster = new Cluster();
    cluster.addInstance();
    cluster.addInstance();

    const controller = new AutoscalingController(
        cluster,
        policy
    );

    const monitoring = new MonitoringService(controller);

    monitoring.on("evaluation", result => {
        console.log("Evaluation:", result.action);
        console.log("Cluster:", result.snapshot);
    });

    monitoring.on("monitoringError", error => {
        console.error("Monitoring failure:", error.message);
    });

    controller.on("scaled", event => {
        console.log("Scaling event:", event);
    });

    const workload = [
        {
            incomingRps: 400,
            cpuPercent: 45,
            memoryPercent: 40,
            latencyMs: 80,
            errorRate: 0.1
        },
        {
            incomingRps: 1200,
            cpuPercent: 92,
            memoryPercent: 90,
            latencyMs: 500,
            errorRate: 4
        },
        {
            incomingRps: 200,
            cpuPercent: 15,
            memoryPercent: 20,
            latencyMs: 40,
            errorRate: 0
        }
    ];

    for (const metrics of workload) {
        monitoring.publish(metrics, ScalingMode.HORIZONTAL);
        await new Promise(resolve => setImmediate(resolve));
    }

    console.log(
        "Required instances:",
        CapacityPlanner.requiredInstances(3000, 400, 60)
    );

    const distribution = CapacityPlanner.distribute(
        1000,
        [4, 2, 2]
    );
    console.log("Traffic distribution:", distribution);

    const report = {
        finalCluster: cluster.snapshot(),
        events: cluster.events
    };

    await fs.writeFile(
        "scalability_report.json",
        JSON.stringify(report, null, 2),
        { encoding: "utf8", mode: 0o600 }
    );

    console.log("Report saved.");

    // Validate that scaling limits and capacity calculations work.
    console.assert(
        CapacityPlanner.requiredInstances(1000, 400, 50) === 5
    );

    console.assert(cluster.activeInstances.length >= 2);
    console.log("Execution completed.");
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
