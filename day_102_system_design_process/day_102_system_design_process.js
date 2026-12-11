"use strict";

/**
 * SYSTEM DESIGN PROCESS
 *
 * Functional and non-functional requirement management,
 * event-driven requirement processing, quality evaluation,
 * architecture decisions, capacity planning and design gates.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const fs = require("node:fs/promises");
const path = require("node:path");
const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

// ============================================================
// CONSTANTS
// ============================================================

const RequirementType = Object.freeze({
    FUNCTIONAL: "functional",
    NON_FUNCTIONAL: "non_functional"
});

const Priority = Object.freeze({
    MUST: "must",
    SHOULD: "should",
    COULD: "could",
    WONT: "wont"
});

const Status = Object.freeze({
    PROPOSED: "proposed",
    APPROVED: "approved",
    IMPLEMENTED: "implemented",
    VERIFIED: "verified",
    REJECTED: "rejected"
});

const QualityAttribute = Object.freeze({
    PERFORMANCE: "performance",
    AVAILABILITY: "availability",
    SECURITY: "security",
    SCALABILITY: "scalability",
    RELIABILITY: "reliability",
    MAINTAINABILITY: "maintainability",
    OBSERVABILITY: "observability"
});

const VALID_TRANSITIONS = Object.freeze({
    proposed: ["approved", "rejected"],
    approved: ["implemented", "rejected"],
    implemented: ["verified", "approved"],
    verified: [],
    rejected: ["proposed"]
});

// ============================================================
// DOMAIN ERRORS
// ============================================================

class DesignError extends Error {
    constructor(message) {
        super(message);
        this.name = "DesignError";
    }
}

class ValidationError extends DesignError {
    constructor(message) {
        super(message);
        this.name = "ValidationError";
    }
}

class ConflictError extends DesignError {
    constructor(message) {
        super(message);
        this.name = "ConflictError";
    }
}

// ============================================================
// VALIDATION UTILITIES
// ============================================================

function requireText(value, field, minimumLength = 1) {
    if (
        typeof value !== "string" ||
        value.trim().length < minimumLength
    ) {
        throw new ValidationError(
            `${field} must contain at least ${minimumLength} characters.`
        );
    }

    return value.trim();
}

function requirePositiveNumber(value, field) {
    if (
        typeof value !== "number" ||
        !Number.isFinite(value) ||
        value <= 0
    ) {
        throw new ValidationError(
            `${field} must be a positive finite number.`
        );
    }

    return value;
}

function requireEnum(value, allowed, field) {
    if (!Object.values(allowed).includes(value)) {
        throw new ValidationError(`Invalid ${field}: ${value}`);
    }

    return value;
}

// ============================================================
// REQUIREMENT FACTORY
// ============================================================

function createRequirement(input) {
    const requirement = {
        id: requireText(input.id, "Requirement ID"),
        title: requireText(input.title, "Title"),
        description: requireText(input.description, "Description", 10),

        type: requireEnum(
            input.type,
            RequirementType,
            "requirement type"
        ),

        priority: requireEnum(
            input.priority,
            Priority,
            "priority"
        ),

        status: Status.PROPOSED,

        qualityAttribute: input.qualityAttribute ?? null,
        measurableTarget: input.measurableTarget ?? null,

        acceptanceCriteria: Array.isArray(input.acceptanceCriteria)
            ? [...input.acceptanceCriteria]
            : [],

        stakeholder: requireText(
            input.stakeholder ?? "Product Owner",
            "Stakeholder"
        ),

        dependencies: new Set(input.dependencies ?? []),

        effort: input.effort ?? 1,

        createdAt: new Date().toISOString()
    };

    if (
        !requirement.acceptanceCriteria.length ||
        requirement.acceptanceCriteria.some(
            item => typeof item !== "string" || !item.trim()
        )
    ) {
        throw new ValidationError(
            `${requirement.id} needs valid acceptance criteria.`
        );
    }

    requirePositiveNumber(requirement.effort, "Effort");

    if (requirement.type === RequirementType.NON_FUNCTIONAL) {
        requireEnum(
            requirement.qualityAttribute,
            QualityAttribute,
            "quality attribute"
        );

        requireText(
            requirement.measurableTarget,
            "Measurable target"
        );
    } else if (
        requirement.qualityAttribute !== null ||
        requirement.measurableTarget !== null
    ) {
        throw new ValidationError(
            "Functional requirements cannot contain NFR quality targets."
        );
    }

    return Object.freeze(requirement);
}

// ============================================================
// EVENT-DRIVEN REQUIREMENT SERVICE
// ============================================================

class RequirementService extends EventEmitter {
    #requirements = new Map();
    #revision = 0;

    get revision() {
        return this.#revision;
    }

    add(input) {
        const requirement = createRequirement(input);

        if (this.#requirements.has(requirement.id)) {
            throw new ConflictError(
                `Requirement ${requirement.id} already exists.`
            );
        }

        for (const dependency of requirement.dependencies) {
            if (dependency === requirement.id) {
                throw new ValidationError(
                    "A requirement cannot depend on itself."
                );
            }
        }

        this.#requirements.set(requirement.id, requirement);
        this.#revision++;

        this.emit("requirement:created", {
            id: requirement.id,
            revision: this.#revision
        });

        return requirement;
    }

    get(id) {
        const requirement = this.#requirements.get(id);

        if (!requirement) {
            throw new ValidationError(
                `Unknown requirement: ${id}`
            );
        }

        return requirement;
    }

    list(filter = {}) {
        return [...this.#requirements.values()].filter(item => {
            return (
                (!filter.type || item.type === filter.type) &&
                (!filter.priority || item.priority === filter.priority) &&
                (!filter.status || item.status === filter.status)
            );
        });
    }

    transition(id, nextStatus) {
        requireEnum(nextStatus, Status, "status");

        const current = this.get(id);

        if (!VALID_TRANSITIONS[current.status].includes(nextStatus)) {
            throw new ConflictError(
                `Invalid transition ${current.status} -> ${nextStatus}`
            );
        }

        const updated = Object.freeze({
            ...current,
            status: nextStatus
        });

        this.#requirements.set(id, updated);
        this.#revision++;

        this.emit("requirement:statusChanged", {
            id,
            previousStatus: current.status,
            nextStatus,
            revision: this.#revision
        });

        return updated;
    }

    validateDependencies() {
        const visited = new Set();
        const active = new Set();

        const visit = id => {
            if (active.has(id)) {
                throw new ConflictError(
                    `Circular dependency detected: ${id}`
                );
            }

            if (visited.has(id)) return;

            const requirement = this.get(id);

            active.add(id);

            for (const dependency of requirement.dependencies) {
                if (!this.#requirements.has(dependency)) {
                    throw new ValidationError(
                        `${id} depends on missing requirement ${dependency}`
                    );
                }

                visit(dependency);
            }

            active.delete(id);
            visited.add(id);
        };

        for (const id of this.#requirements.keys()) {
            visit(id);
        }

        return true;
    }

    traceability() {
        return [...this.#requirements.values()].map(item => ({
            id: item.id,
            title: item.title,
            type: item.type,
            priority: item.priority,
            status: item.status,
            dependencies: [...item.dependencies],
            acceptanceCriteria: [...item.acceptanceCriteria]
        }));
    }
}

// ============================================================
// QUALITY ATTRIBUTE POLICY ENGINE
// ============================================================

class QualityPolicy {
    constructor({
        attribute,
        target,
        unit,
        direction = "minimum"
    }) {
        requireEnum(attribute, QualityAttribute, "quality attribute");
        requirePositiveNumber(target, "Quality target");

        if (!["minimum", "maximum"].includes(direction)) {
            throw new ValidationError("Invalid quality comparison direction.");
        }

        this.attribute = attribute;
        this.target = target;
        this.unit = unit;
        this.direction = direction;

        Object.freeze(this);
    }

    evaluate(actual) {
        if (!Number.isFinite(actual) || actual < 0) {
            throw new ValidationError("Invalid measured value.");
        }

        return {
            attribute: this.attribute,
            target: this.target,
            actual,
            unit: this.unit,
            passed: this.direction === "minimum"
                ? actual >= this.target
                : actual <= this.target
        };
    }
}

// ============================================================
// CAPACITY MODEL
// ============================================================

class CapacityPlanner {
    static calculate({
        dailyUsers,
        requestsPerUser,
        peakMultiplier,
        averageLatencyMs,
        utilization = 0.70
    }) {
        requirePositiveNumber(dailyUsers, "Daily users");
        requirePositiveNumber(requestsPerUser, "Requests per user");
        requirePositiveNumber(peakMultiplier, "Peak multiplier");
        requirePositiveNumber(averageLatencyMs, "Average latency");

        if (peakMultiplier < 1 || utilization <= 0 || utilization > 1) {
            throw new ValidationError("Invalid capacity planning parameters.");
        }

        const dailyRequests = dailyUsers * requestsPerUser;
        const averageRps = dailyRequests / 86400;
        const peakRps = averageRps * peakMultiplier;

        // Little's Law: concurrent requests = arrival rate × response time.
        const concurrency = peakRps * averageLatencyMs / 1000;

        return Object.freeze({
            dailyRequests,
            averageRps,
            peakRps,
            estimatedConcurrency: Math.ceil(concurrency),
            recommendedConcurrency: Math.ceil(
                concurrency / utilization
            )
        });
    }
}

// ============================================================
// AVAILABILITY POLICY
// ============================================================

class AvailabilityPolicy {
    static downtimeBudget(slo, days = 30) {
        if (
            !Number.isFinite(slo) ||
            slo < 0 ||
            slo > 100 ||
            !Number.isInteger(days) ||
            days <= 0
        ) {
            throw new ValidationError("Invalid SLO calculation parameters.");
        }

        return days * 1440 * (1 - slo / 100);
    }

    static calculate(totalMinutes, downtimeMinutes) {
        requirePositiveNumber(totalMinutes, "Total minutes");

        if (
            !Number.isFinite(downtimeMinutes) ||
            downtimeMinutes < 0 ||
            downtimeMinutes > totalMinutes
        ) {
            throw new ValidationError("Invalid downtime.");
        }

        return 100 * (1 - downtimeMinutes / totalMinutes);
    }
}

// ============================================================
// ARCHITECTURE DECISION RECORDS
// ============================================================

class ArchitectureDecisionRegister {
    #decisions = new Map();

    add(decision) {
        const id = requireText(decision.id, "Decision ID");

        if (this.#decisions.has(id)) {
            throw new ConflictError(`Decision ${id} already exists.`);
        }

        const record = Object.freeze({
            id,
            title: requireText(decision.title, "Decision title"),
            context: requireText(decision.context, "Decision context", 10),
            decision: requireText(decision.decision, "Decision"),
            consequences: Object.freeze([...decision.consequences]),
            alternatives: Object.freeze([...decision.alternatives]),
            requirements: Object.freeze([...decision.requirements])
        });

        if (!record.consequences.length) {
            throw new ValidationError(
                "Consequences must be documented."
            );
        }

        this.#decisions.set(id, record);
        return record;
    }

    list() {
        return [...this.#decisions.values()];
    }
}

// ============================================================
// DESIGN GATE EVALUATION
// ============================================================

class DesignGate {
    static evaluate(service, qualityResults, decisions) {
        service.validateDependencies();

        const requirements = service.traceability();

        if (!requirements.length) {
            throw new ValidationError(
                "Cannot evaluate an empty requirement register."
            );
        }

        const approved = requirements.filter(item =>
            [
                Status.APPROVED,
                Status.IMPLEMENTED,
                Status.VERIFIED
            ].includes(item.status)
        ).length;

        const qualityPassed = qualityResults.every(
            result => result.passed
        );

        const report = {
            totalRequirements: requirements.length,
            approvedRequirements: approved,
            functionalRequirements: requirements.filter(
                item => item.type === RequirementType.FUNCTIONAL
            ).length,
            nonFunctionalRequirements: requirements.filter(
                item => item.type === RequirementType.NON_FUNCTIONAL
            ).length,
            qualityPassed,
            architectureDecisionCount: decisions.length,
            ready: approved === requirements.length &&
                qualityPassed &&
                decisions.length > 0
        };

        return Object.freeze(report);
    }
}

// ============================================================
// ASYNCHRONOUS DESIGN DOCUMENT STORAGE
// ============================================================

class DesignDocumentStore {
    static async save(filePath, document) {
        const destination = path.resolve(filePath);
        const directory = path.dirname(destination);

        await fs.mkdir(directory, { recursive: true });

        const temporary = path.join(
            directory,
            `.${path.basename(destination)}.${crypto.randomUUID()}.tmp`
        );

        try {
            await fs.writeFile(
                temporary,
                JSON.stringify(document, null, 2),
                {
                    encoding: "utf8",
                    flag: "wx",
                    mode: 0o600
                }
            );

            await fs.rename(temporary, destination);

        } catch (error) {
            await fs.unlink(temporary).catch(() => {});
            throw new DesignError(
                `Document persistence failed: ${error.message}`
            );
        }
    }
}

// ============================================================
// SAMPLE SYSTEM DESIGN
// ============================================================

function buildScenario() {
    const service = new RequirementService();

    service.on("requirement:created", event => {
        console.log(
            `[EVENT] Requirement ${event.id} created. Revision ${event.revision}`
        );
    });

    service.on("requirement:statusChanged", event => {
        console.log(
            `[EVENT] ${event.id}: ${event.previousStatus} -> ${event.nextStatus}`
        );
    });

    const requirements = [
        {
            id: "FR-001",
            title: "User authentication",
            description: "Users authenticate before accessing protected resources.",
            type: RequirementType.FUNCTIONAL,
            priority: Priority.MUST,
            stakeholder: "Security Team",
            acceptanceCriteria: [
                "Valid credentials create a session.",
                "Invalid credentials are rejected."
            ],
            effort: 8
        },
        {
            id: "FR-002",
            title: "Order processing",
            description: "Authenticated customers can submit orders.",
            type: RequirementType.FUNCTIONAL,
            priority: Priority.MUST,
            stakeholder: "Business Team",
            dependencies: ["FR-001"],
            acceptanceCriteria: [
                "Valid orders are persisted.",
                "Duplicate requests are handled idempotently."
            ],
            effort: 13
        },
        {
            id: "FR-003",
            title: "Order tracking",
            description: "Customers can retrieve their own order status.",
            type: RequirementType.FUNCTIONAL,
            priority: Priority.SHOULD,
            stakeholder: "Product Team",
            dependencies: ["FR-001", "FR-002"],
            acceptanceCriteria: [
                "Order history is paginated.",
                "Unauthorized records are not exposed."
            ],
            effort: 5
        },
        {
            id: "NFR-001",
            title: "Response latency",
            description: "The service must maintain predictable response latency.",
            type: RequirementType.NON_FUNCTIONAL,
            priority: Priority.MUST,
            qualityAttribute: QualityAttribute.PERFORMANCE,
            measurableTarget: "p95 latency <= 200 ms",
            stakeholder: "Engineering Team",
            acceptanceCriteria: [
                "p95 latency is at most 200 ms under 1000 RPS.",
                "Load testing includes peak traffic."
            ],
            effort: 8
        },
        {
            id: "NFR-002",
            title: "Availability",
            description: "The order processing service must meet its availability objective.",
            type: RequirementType.NON_FUNCTIONAL,
            priority: Priority.MUST,
            qualityAttribute: QualityAttribute.AVAILABILITY,
            measurableTarget: "Monthly availability >= 99.95%",
            stakeholder: "Operations Team",
            acceptanceCriteria: [
                "Monthly availability is measured.",
                "Recovery procedures are tested."
            ],
            effort: 13
        },
        {
            id: "NFR-003",
            title: "Transport security",
            description: "All external service communication must use encrypted transport.",
            type: RequirementType.NON_FUNCTIONAL,
            priority: Priority.MUST,
            qualityAttribute: QualityAttribute.SECURITY,
            measurableTarget: "TLS 1.2 or higher",
            stakeholder: "Security Team",
            acceptanceCriteria: [
                "Unencrypted external requests are rejected.",
                "Certificate validation is enabled."
            ],
            effort: 5
        },
        {
            id: "NFR-004",
            title: "Horizontal scaling",
            description: "The application must support increasing order volumes.",
            type: RequirementType.NON_FUNCTIONAL,
            priority: Priority.SHOULD,
            qualityAttribute: QualityAttribute.SCALABILITY,
            measurableTarget: "Three times baseline workload",
            stakeholder: "Architecture Team",
            acceptanceCriteria: [
                "Multiple application instances can process requests.",
                "Shared state does not prevent horizontal scaling."
            ],
            effort: 13
        }
    ];

    for (const requirement of requirements) {
        service.add(requirement);
    }

    service.validateDependencies();

    for (const requirement of service.traceability()) {
        service.transition(requirement.id, Status.APPROVED);
    }

    return service;
}

// ============================================================
// EXECUTION
// ============================================================

async function main() {
    console.log("SYSTEM DESIGN PROCESS");
    console.log("Functional and Non-Functional Requirements\n");

    const service = buildScenario();

    const policies = [
        new QualityPolicy({
            attribute: QualityAttribute.PERFORMANCE,
            target: 200,
            unit: "ms",
            direction: "maximum"
        }),
        new QualityPolicy({
            attribute: QualityAttribute.AVAILABILITY,
            target: 99.95,
            unit: "%"
        }),
        new QualityPolicy({
            attribute: QualityAttribute.SCALABILITY,
            target: 3,
            unit: "x"
        })
    ];

    const measurements = [
        policies[0].evaluate(185),
        policies[1].evaluate(99.97),
        policies[2].evaluate(3.5)
    ];

    const capacity = CapacityPlanner.calculate({
        dailyUsers: 100000,
        requestsPerUser: 20,
        peakMultiplier: 5,
        averageLatencyMs: 200,
        utilization: 0.70
    });

    const downtime = AvailabilityPolicy.downtimeBudget(
        99.95,
        30
    );

    const register = new ArchitectureDecisionRegister();

    register.add({
        id: "ADR-001",
        title: "Stateless application services",
        context: "Application instances must scale independently.",
        decision: "Use stateless application servers and centralized session storage.",
        consequences: [
            "Horizontal scaling becomes simpler.",
            "Centralized session infrastructure requires monitoring."
        ],
        alternatives: ["Local in-memory sessions"],
        requirements: ["FR-001", "NFR-004"]
    });

    register.add({
        id: "ADR-002",
        title: "Transactional relational persistence",
        context: "Order processing requires consistent durable writes.",
        decision: "Use PostgreSQL transactions and unique idempotency keys.",
        consequences: [
            "Transactional integrity is enforced.",
            "Database capacity and connection usage require monitoring."
        ],
        alternatives: ["Non-transactional document storage"],
        requirements: ["FR-002", "NFR-002"]
    });

    const decisions = register.list();

    const readiness = DesignGate.evaluate(
        service,
        measurements,
        decisions
    );

    console.log("\nQUALITY EVALUATION");
    console.table(measurements);

    console.log("\nCAPACITY ESTIMATE");
    console.table([capacity]);

    console.log(
        `Monthly downtime budget at 99.95%: ${downtime.toFixed(2)} minutes`
    );

    console.log("\nDESIGN READINESS");
    console.table([readiness]);

    const document = {
        generatedAt: new Date().toISOString(),
        revision: service.revision,
        requirements: service.traceability(),
        qualityMeasurements: measurements,
        capacity,
        availabilityBudgetMinutes: downtime,
        architectureDecisions: decisions,
        readiness
    };

    const output = path.resolve(
        process.cwd(),
        "system_design_document.json"
    );

    await DesignDocumentStore.save(output, document);

    console.log(`\nDesign document saved: ${output}`);

    // A failing measurement demonstrates that a design gate blocks readiness.
    const failedPerformance = policies[0].evaluate(350);

    if (failedPerformance.passed) {
        throw new DesignError("Performance failure test did not behave correctly.");
    }

    console.log("Failure-condition validation passed.");
}

main().catch(error => {
    console.error(`[FATAL] ${error.name}: ${error.message}`);
    process.exitCode = 1;
});
