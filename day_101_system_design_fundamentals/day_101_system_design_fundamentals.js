'use strict';

/**
 * System Design Fundamentals
 * Requirements, constraints, workload estimation, and feasibility.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const fs = require('node:fs/promises');
const path = require('node:path');

const DAY_SECONDS = 86_400;
const MONTH_MINUTES = 30 * 24 * 60;

const RequirementType = Object.freeze({
    FUNCTIONAL: 'functional',
    NON_FUNCTIONAL: 'non_functional',
    CONSTRAINT: 'constraint',
});

const Priority = Object.freeze({
    MUST: 'must',
    SHOULD: 'should',
    COULD: 'could',
});

const Risk = Object.freeze({
    LOW: 'low',
    MEDIUM: 'medium',
    HIGH: 'high',
});

class DesignError extends Error {
    constructor(message, code = 'DESIGN_ERROR') {
        super(message);
        this.name = 'DesignError';
        this.code = code;
    }
}

function requirePositiveInteger(value, name) {
    if (!Number.isSafeInteger(value) || value <= 0) {
        throw new DesignError(
            `${name} must be a positive safe integer`,
            'INVALID_INPUT'
        );
    }
}

function requireFiniteNonNegative(value, name) {
    if (!Number.isFinite(value) || value < 0) {
        throw new DesignError(
            `${name} must be finite and non-negative`,
            'INVALID_INPUT'
        );
    }
}

class Requirement {
    constructor({
        id,
        description,
        type,
        priority,
        target,
        acceptanceCriteria,
    }) {
        if (typeof id !== 'string' || !id.trim()) {
            throw new DesignError('Requirement ID is mandatory');
        }

        if (typeof description !== 'string' || !description.trim()) {
            throw new DesignError('Requirement description is mandatory');
        }

        if (!Object.values(RequirementType).includes(type)) {
            throw new DesignError('Unknown requirement type');
        }

        if (!Object.values(Priority).includes(priority)) {
            throw new DesignError('Unknown priority');
        }

        if (!target?.trim() || !acceptanceCriteria?.trim()) {
            throw new DesignError(
                'Target and acceptance criteria are mandatory'
            );
        }

        Object.assign(this, {
            id: id.trim(),
            description: description.trim(),
            type,
            priority,
            target: target.trim(),
            acceptanceCriteria: acceptanceCriteria.trim(),
        });

        Object.freeze(this);
    }
}

class RequirementRegistry {
    #requirements = new Map();

    add(requirement) {
        if (!(requirement instanceof Requirement)) {
            throw new DesignError('Expected a Requirement instance');
        }

        if (this.#requirements.has(requirement.id)) {
            throw new DesignError(
                `Duplicate requirement: ${requirement.id}`,
                'DUPLICATE_ID'
            );
        }

        this.#requirements.set(requirement.id, requirement);
    }

    get(id) {
        return this.#requirements.get(id) ?? null;
    }

    list() {
        return [...this.#requirements.values()];
    }

    coverage() {
        const result = Object.fromEntries(
            Object.values(RequirementType).map(type => [type, 0])
        );

        for (const requirement of this.#requirements.values()) {
            result[requirement.type] += 1;
        }

        return result;
    }

    assertComplete() {
        const coverage = this.coverage();
        const missing = Object.entries(coverage)
            .filter(([, count]) => count === 0)
            .map(([type]) => type);

        if (missing.length) {
            throw new DesignError(
                `Missing requirement categories: ${missing.join(', ')}`
            );
        }
    }
}

class WorkloadModel {
    constructor({
        dailyActiveUsers,
        requestsPerUser,
        peakMultiplier,
        requestBytes,
        responseBytes,
        storageBytesPerUser,
        replicationFactor,
        annualGrowthRate,
        availabilityTarget,
    }) {
        requirePositiveInteger(dailyActiveUsers, 'dailyActiveUsers');
        requirePositiveInteger(requestsPerUser, 'requestsPerUser');
        requirePositiveInteger(requestBytes, 'requestBytes');
        requirePositiveInteger(responseBytes, 'responseBytes');
        requirePositiveInteger(storageBytesPerUser, 'storageBytesPerUser');
        requirePositiveInteger(replicationFactor, 'replicationFactor');

        if (!Number.isFinite(peakMultiplier) || peakMultiplier < 1) {
            throw new DesignError('peakMultiplier must be >= 1');
        }

        if (!Number.isFinite(annualGrowthRate) ||
            annualGrowthRate < 0 || annualGrowthRate > 5) {
            throw new DesignError('Invalid annual growth rate');
        }

        if (!Number.isFinite(availabilityTarget) ||
            availabilityTarget <= 0 || availabilityTarget >= 1) {
            throw new DesignError('Invalid availability target');
        }

        Object.assign(this, {
            dailyActiveUsers,
            requestsPerUser,
            peakMultiplier,
            requestBytes,
            responseBytes,
            storageBytesPerUser,
            replicationFactor,
            annualGrowthRate,
            availabilityTarget,
        });

        Object.freeze(this);
    }

    estimate() {
        const dailyRequests =
            this.dailyActiveUsers * this.requestsPerUser;

        const averageRps = dailyRequests / DAY_SECONDS;
        const peakRps = averageRps * this.peakMultiplier;

        const annualStorage =
            this.dailyActiveUsers *
            this.storageBytesPerUser *
            365;

        let projectedStorage = 0;
        for (let year = 0; year < 3; year++) {
            projectedStorage += annualStorage *
                (1 + this.annualGrowthRate) ** year;
        }

        return Object.freeze({
            dailyRequests,
            averageRps,
            peakRps,
            inboundBytesPerSecond: peakRps * this.requestBytes,
            outboundBytesPerSecond: peakRps * this.responseBytes,
            annualStorageBytes: annualStorage,
            threeYearStorageBytes: Math.ceil(projectedStorage),
            replicatedThreeYearStorageBytes:
                Math.ceil(projectedStorage * this.replicationFactor),
            monthlyDowntimeMinutes:
                MONTH_MINUTES * (1 - this.availabilityTarget),
        });
    }
}

class CostModel {
    constructor({
        computeHours,
        computeHourlyRate,
        storageGb,
        storageRate,
        networkGb,
        networkRate,
    }) {
        const fields = {
            computeHours,
            computeHourlyRate,
            storageGb,
            storageRate,
            networkGb,
            networkRate,
        };

        for (const [name, value] of Object.entries(fields)) {
            requireFiniteNonNegative(value, name);
        }

        this.fields = Object.freeze({ ...fields });
    }

    monthlyEstimate() {
        const c = this.fields;

        return (
            c.computeHours * c.computeHourlyRate +
            c.storageGb * c.storageRate +
            c.networkGb * c.networkRate
        );
    }
}

class DependencyGraph {
    #dependencies = new Map();

    addTask(task, dependencies = []) {
        if (typeof task !== 'string' || !task.trim()) {
            throw new DesignError('Task name cannot be empty');
        }

        if (this.#dependencies.has(task)) {
            throw new DesignError(`Duplicate task: ${task}`);
        }

        if (!Array.isArray(dependencies) ||
            dependencies.some(item =>
                typeof item !== 'string' || !item.trim()
            )) {
            throw new DesignError('Invalid task dependencies');
        }

        this.#dependencies.set(task, new Set(dependencies));
    }

    topologicalOrder() {
        const visiting = new Set();
        const visited = new Set();
        const order = [];

        for (const [task, dependencies] of this.#dependencies) {
            for (const dependency of dependencies) {
                if (!this.#dependencies.has(dependency)) {
                    throw new DesignError(
                        `Unknown dependency ${dependency} for ${task}`
                    );
                }
            }
        }

        const visit = task => {
            if (visiting.has(task)) {
                throw new DesignError(
                    `Dependency cycle detected at ${task}`,
                    'DEPENDENCY_CYCLE'
                );
            }

            if (visited.has(task)) return;

            visiting.add(task);

            for (const dependency of this.#dependencies.get(task)) {
                visit(dependency);
            }

            visiting.delete(task);
            visited.add(task);
            order.push(task);
        };

        for (const task of this.#dependencies.keys()) {
            visit(task);
        }

        return order;
    }
}

class ScenarioEvaluator {
    constructor({ capacityLimitRps, budgetLimit, latencyLimitMs }) {
        requireFiniteNonNegative(capacityLimitRps, 'capacityLimitRps');
        requireFiniteNonNegative(budgetLimit, 'budgetLimit');
        requireFiniteNonNegative(latencyLimitMs, 'latencyLimitMs');

        this.capacityLimitRps = capacityLimitRps;
        this.budgetLimit = budgetLimit;
        this.latencyLimitMs = latencyLimitMs;
    }

    evaluate({ peakRps, monthlyCost, p95LatencyMs }) {
        const measurements = { peakRps, monthlyCost, p95LatencyMs };

        for (const [name, value] of Object.entries(measurements)) {
            requireFiniteNonNegative(value, name);
        }

        return Object.freeze({
            capacity: peakRps <= this.capacityLimitRps,
            budget: monthlyCost <= this.budgetLimit,
            latency: p95LatencyMs <= this.latencyLimitMs,
            feasible:
                peakRps <= this.capacityLimitRps &&
                monthlyCost <= this.budgetLimit &&
                p95LatencyMs <= this.latencyLimitMs,
        });
    }
}

function percentile(values, percentage) {
    if (!Array.isArray(values) || values.length === 0) {
        throw new DesignError('Percentile requires nonempty data');
    }

    if (!Number.isFinite(percentage) ||
        percentage < 0 || percentage > 100) {
        throw new DesignError('Invalid percentile');
    }

    const sorted = [...values];

    if (sorted.some(value => !Number.isFinite(value))) {
        throw new DesignError('Percentile values must be finite');
    }

    sorted.sort((a, b) => a - b);

    return sorted[
        Math.max(0, Math.ceil(percentage / 100 * sorted.length) - 1)
    ];
}

function estimateEffort(tasks, contingency = 0.20) {
    if (!tasks || typeof tasks !== 'object' || Array.isArray(tasks)) {
        throw new DesignError('Tasks must be an object');
    }

    if (!Number.isFinite(contingency) ||
        contingency < 0 || contingency > 1) {
        throw new DesignError('Invalid contingency rate');
    }

    const entries = Object.entries(tasks);

    if (!entries.length) {
        throw new DesignError('At least one task is required');
    }

    let baseHours = 0;

    for (const [task, hours] of entries) {
        if (!task.trim()) {
            throw new DesignError('Task name cannot be empty');
        }

        requireFiniteNonNegative(hours, `hours for ${task}`);
        baseHours += hours;
    }

    return {
        baseHours,
        contingencyHours: baseHours * contingency,
        totalHours: baseHours * (1 + contingency),
    };
}

async function writeReport(report, filename) {
    const destination = path.resolve(filename);
    const temporary = `${destination}.${process.pid}.tmp`;

    try {
        await fs.mkdir(path.dirname(destination), { recursive: true });

        await fs.writeFile(
            temporary,
            JSON.stringify(report, null, 2),
            { encoding: 'utf8', flag: 'wx', mode: 0o600 }
        );

        await fs.rename(temporary, destination);
    } catch (error) {
        await fs.rm(temporary, { force: true }).catch(() => {});

        throw new DesignError(
            `Unable to write report: ${error.message}`,
            'REPORT_IO_ERROR'
        );
    }
}

function buildRequirements() {
    const registry = new RequirementRegistry();

    const data = [
        ['FR-001', 'Submit orders', 'functional', 'must',
            '10,000 orders/day', 'Each valid order receives a unique ID.'],
        ['FR-002', 'Retrieve order status', 'functional', 'must',
            '5,000 read requests/second',
            'Authorized users retrieve their orders.'],
        ['NFR-001', 'Response latency', 'non_functional', 'must',
            'P95 <= 200 ms', 'P95 remains within the limit at peak load.'],
        ['NFR-002', 'Availability', 'non_functional', 'must',
            '99.95%', 'Monthly availability reaches the target.'],
        ['CON-001', 'Regional deployment', 'constraint', 'must',
            'Approved regions', 'Deployment passes infrastructure review.'],
        ['CON-002', 'Data encryption', 'constraint', 'must',
            'Transit and at-rest encryption',
            'Security validation confirms encryption.'],
    ];

    for (const [id, description, type, priority, target, acceptanceCriteria]
        of data) {
        registry.add(new Requirement({
            id,
            description,
            type,
            priority,
            target,
            acceptanceCriteria,
        }));
    }

    registry.assertComplete();
    return registry;
}

function runTests() {
    const model = new WorkloadModel({
        dailyActiveUsers: 100_000,
        requestsPerUser: 20,
        peakMultiplier: 4,
        requestBytes: 2_000,
        responseBytes: 8_000,
        storageBytesPerUser: 50_000,
        replicationFactor: 3,
        annualGrowthRate: 0.25,
        availabilityTarget: 0.9995,
    });

    const result = model.estimate();

    console.assert(result.dailyRequests === 2_000_000);
    console.assert(result.peakRps > result.averageRps);
    console.assert(result.replicatedThreeYearStorageBytes >
        result.threeYearStorageBytes);

    console.assert(percentile([10, 20, 30, 40], 95) === 40);
    console.assert(estimateEffort({ design: 100 }).totalHours === 120);

    const graph = new DependencyGraph();
    graph.addTask('requirements');
    graph.addTask('architecture', ['requirements']);
    graph.addTask('implementation', ['architecture']);
    graph.addTask('testing', ['implementation']);

    const order = graph.topologicalOrder();
    console.assert(order.indexOf('requirements') <
        order.indexOf('implementation'));

    const cyclic = new DependencyGraph();
    cyclic.addTask('A', ['B']);
    cyclic.addTask('B', ['A']);

    try {
        cyclic.topologicalOrder();
        throw new Error('Cycle detection failed');
    } catch (error) {
        if (error.code !== 'DEPENDENCY_CYCLE') throw error;
    }

    console.log('All JavaScript tests passed.');
}

async function main() {
    runTests();

    const requirements = buildRequirements();

    const workload = new WorkloadModel({
        dailyActiveUsers: 100_000,
        requestsPerUser: 20,
        peakMultiplier: 4,
        requestBytes: 2_000,
        responseBytes: 8_000,
        storageBytesPerUser: 50_000,
        replicationFactor: 3,
        annualGrowthRate: 0.25,
        availabilityTarget: 0.9995,
    });

    const capacity = workload.estimate();

    const costs = new CostModel({
        computeHours: 2_000,
        computeHourlyRate: 0.12,
        storageGb: 2_000,
        storageRate: 0.02,
        networkGb: 5_000,
        networkRate: 0.05,
    });

    const monthlyCost = costs.monthlyEstimate();

    const evaluator = new ScenarioEvaluator({
        capacityLimitRps: 2_000,
        budgetLimit: 1_000,
        latencyLimitMs: 200,
    });

    const feasibility = evaluator.evaluate({
        peakRps: capacity.peakRps,
        monthlyCost,
        p95LatencyMs: 180,
    });

    const dependencies = new DependencyGraph();
    dependencies.addTask('requirements');
    dependencies.addTask('architecture', ['requirements']);
    dependencies.addTask('implementation', ['architecture']);
    dependencies.addTask('testing', ['implementation']);
    dependencies.addTask('deployment', ['testing']);

    const report = {
        system: 'Enterprise Order Management Platform',
        generatedAt: new Date().toISOString(),
        requirements: requirements.list(),
        requirementCoverage: requirements.coverage(),
        workload: workload,
        capacity,
        monthlyCost,
        effort: estimateEffort({
            requirementsAnalysis: 80,
            architecture: 120,
            implementation: 400,
            testing: 140,
            deployment: 60,
        }),
        feasibility,
        projectExecutionOrder: dependencies.topologicalOrder(),
        assumptions: [
            'Traffic is evenly distributed over 24 hours before peak scaling.',
            'Storage projections assume constant annual growth.',
            'Storage estimates exclude backups and indexes.',
            'Cost inputs are illustrative and not vendor quotations.',
        ],
    };

    await writeReport(report, 'system_design_assessment.json');

    console.log(JSON.stringify({
        system: report.system,
        dailyRequests: capacity.dailyRequests,
        averageRps: capacity.averageRps.toFixed(2),
        peakRps: capacity.peakRps.toFixed(2),
        monthlyCost: monthlyCost.toFixed(2),
        feasibility,
        report: 'system_design_assessment.json',
    }, null, 2));
}

main().catch(error => {
    console.error(`[${error.code || 'ERROR'}] ${error.message}`);
    process.exitCode = 1;
});
