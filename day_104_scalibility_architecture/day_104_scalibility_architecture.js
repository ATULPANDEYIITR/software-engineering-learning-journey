"use strict";

/**
 * Database Scaling Simulator
 *
 * Demonstrates:
 * - Read replica routing.
 * - Replication lag checks.
 * - Primary database fallback.
 * - Time-based partitioning.
 * - Deterministic tenant-based sharding.
 * - Round-robin replica selection.
 *
 * Requires Node.js 18+.
 */

const crypto = require("crypto");

class DatabaseScalingSimulator {
    constructor(shardCount = 4) {
        if (!Number.isInteger(shardCount) || shardCount < 1 || shardCount > 1024) {
            throw new RangeError("Shard count must be between 1 and 1024.");
        }

        this.shardCount = shardCount;
        this.records = new Map();
        this.partitions = new Map();
        this.replicas = new Map();
        this.replicaCursors = new Map();
        this.primaryReads = new Map();
        this.primaryWrites = new Map();

        for (let i = 0; i < shardCount; i++) {
            this.replicas.set(i, []);
            this.replicaCursors.set(i, 0);
            this.primaryReads.set(i, 0);
            this.primaryWrites.set(i, 0);
        }
    }

    static validateIdentifier(value, field) {
        if (typeof value !== "string") {
            throw new TypeError(`${field} must be a string.`);
        }

        const normalized = value.trim();

        if (
            normalized.length < 1 ||
            normalized.length > 128 ||
            !/^[A-Za-z0-9_-]+$/.test(normalized)
        ) {
            throw new Error(`Invalid ${field}.`);
        }

        return normalized;
    }

    static stableHash(value) {
        // FNV-1a, unsigned 64-bit arithmetic.
        const bytes = Buffer.from(value, "utf8");
        let hash = 14695981039346656037n;

        for (const byte of bytes) {
            hash ^= BigInt(byte);
            hash = BigInt.asUintN(64, hash * 1099511628211n);
        }

        return hash;
    }

    getShard(tenantId) {
        const tenant = DatabaseScalingSimulator.validateIdentifier(
            tenantId,
            "tenant ID"
        );

        return Number(
            DatabaseScalingSimulator.stableHash(tenant) %
            BigInt(this.shardCount)
        );
    }

    static getPartition(eventTime) {
        if (!(eventTime instanceof Date) || Number.isNaN(eventTime.getTime())) {
            throw new TypeError("A valid Date object is required.");
        }

        const year = eventTime.getUTCFullYear();
        const month = String(eventTime.getUTCMonth() + 1).padStart(2, "0");

        return `events_${year}_${month}`;
    }

    addReplica(
        replicaId,
        shardId,
        lagMs = 0,
        healthy = true,
        maxAllowedLagMs = 100
    ) {
        replicaId = DatabaseScalingSimulator.validateIdentifier(
            replicaId,
            "replica ID"
        );

        if (!Number.isInteger(shardId) || shardId < 0 || shardId >= this.shardCount) {
            throw new RangeError("Invalid shard ID.");
        }

        if (
            !Number.isInteger(lagMs) ||
            lagMs < 0 ||
            !Number.isInteger(maxAllowedLagMs) ||
            maxAllowedLagMs < 0
        ) {
            throw new RangeError("Replication lag values must be non-negative integers.");
        }

        if (typeof healthy !== "boolean") {
            throw new TypeError("Health status must be boolean.");
        }

        for (const replicas of this.replicas.values()) {
            if (replicas.some(replica => replica.replicaId === replicaId)) {
                throw new Error("Replica ID already exists.");
            }
        }

        this.replicas.get(shardId).push({
            replicaId,
            shardId,
            lagMs,
            healthy,
            maxAllowedLagMs,
            readsServed: 0
        });
    }

    updateReplica(replicaId, updates = {}) {
        replicaId = DatabaseScalingSimulator.validateIdentifier(
            replicaId,
            "replica ID"
        );

        for (const replicas of this.replicas.values()) {
            const replica = replicas.find(item => item.replicaId === replicaId);

            if (replica) {
                if (updates.healthy !== undefined) {
                    if (typeof updates.healthy !== "boolean") {
                        throw new TypeError("Health status must be boolean.");
                    }
                    replica.healthy = updates.healthy;
                }

                if (updates.lagMs !== undefined) {
                    if (!Number.isInteger(updates.lagMs) || updates.lagMs < 0) {
                        throw new RangeError("Lag must be a non-negative integer.");
                    }
                    replica.lagMs = updates.lagMs;
                }

                return;
            }
        }

        throw new Error(`Replica not found: ${replicaId}`);
    }

    write(recordId, tenantId, eventTime, payload) {
        recordId = DatabaseScalingSimulator.validateIdentifier(
            recordId,
            "record ID"
        );

        tenantId = DatabaseScalingSimulator.validateIdentifier(
            tenantId,
            "tenant ID"
        );

        if (this.records.has(recordId)) {
            throw new Error("Duplicate record ID.");
        }

        if (
            payload === null ||
            typeof payload !== "object" ||
            Array.isArray(payload)
        ) {
            throw new TypeError("Payload must be an object.");
        }

        // Reject non-JSON values and cyclic references.
        const serialized = JSON.stringify(payload);

        if (serialized === undefined) {
            throw new TypeError("Payload must be JSON serializable.");
        }

        const safePayload = JSON.parse(serialized);
        const shardId = this.getShard(tenantId);
        const partition = DatabaseScalingSimulator.getPartition(eventTime);

        const record = Object.freeze({
            recordId,
            tenantId,
            eventTime: eventTime.toISOString(),
            payload: safePayload,
            shardId,
            partition
        });

        this.records.set(recordId, record);

        if (!this.partitions.has(partition)) {
            this.partitions.set(partition, []);
        }

        this.partitions.get(partition).push(recordId);
        this.primaryWrites.set(
            shardId,
            this.primaryWrites.get(shardId) + 1
        );

        return record;
    }

    routeRead(tenantId) {
        const shardId = this.getShard(tenantId);
        const replicas = this.replicas.get(shardId);

        if (replicas.length > 0) {
            const start = this.replicaCursors.get(shardId);

            for (let offset = 0; offset < replicas.length; offset++) {
                const index = (start + offset) % replicas.length;
                const replica = replicas[index];

                if (
                    replica.healthy &&
                    replica.lagMs <= replica.maxAllowedLagMs
                ) {
                    replica.readsServed++;

                    this.replicaCursors.set(
                        shardId,
                        (index + 1) % replicas.length
                    );

                    return {
                        source: "replica",
                        replicaId: replica.replicaId,
                        shardId,
                        replicationLagMs: replica.lagMs
                    };
                }
            }
        }

        this.primaryReads.set(
            shardId,
            this.primaryReads.get(shardId) + 1
        );

        return {
            source: "primary",
            replicaId: null,
            shardId,
            reason: "No healthy replica within the allowed lag."
        };
    }

    getRecord(recordId) {
        recordId = DatabaseScalingSimulator.validateIdentifier(
            recordId,
            "record ID"
        );

        return this.records.get(recordId) ?? null;
    }

    getPartitionRecords(partitionName) {
        partitionName = DatabaseScalingSimulator.validateIdentifier(
            partitionName,
            "partition name"
        );

        const ids = this.partitions.get(partitionName) ?? [];

        return ids.map(id => this.records.get(id));
    }

    statistics() {
        const replicaStats = {};

        for (const [shardId, replicas] of this.replicas) {
            replicaStats[shardId] = replicas.map(replica => ({ ...replica }));
        }

        return {
            totalRecords: this.records.size,
            shardCount: this.shardCount,
            partitionCount: this.partitions.size,
            partitions: Object.fromEntries(
                [...this.partitions.entries()].map(
                    ([name, ids]) => [name, ids.length]
                )
            ),
            primaryWrites: Object.fromEntries(this.primaryWrites),
            primaryReads: Object.fromEntries(this.primaryReads),
            replicas: replicaStats
        };
    }
}

function main() {
    const database = new DatabaseScalingSimulator(4);

    database.addReplica("replica_0_a", 0, 15);
    database.addReplica("replica_0_b", 0, 35);
    database.addReplica("replica_1_a", 1, 20);
    database.addReplica("replica_2_a", 2, 250);
    database.addReplica("replica_3_a", 3, 10);

    database.addReplica("replica_1_b", 1, 500, false);

    const now = new Date();

    const samples = [
        ["order_001", "tenant_001", { amount: 1500 }],
        ["order_002", "tenant_002", { amount: 2500 }],
        ["order_003", "tenant_003", { amount: 3500 }],
        ["order_004", "tenant_004", { amount: 4500 }],
        ["order_005", "tenant_001", { amount: 1800 }]
    ];

    for (const [recordId, tenantId, payload] of samples) {
        const record = database.write(recordId, tenantId, now, payload);

        console.log(
            `WRITE ${record.recordId}: ` +
            `shard=${record.shardId}, partition=${record.partition}`
        );
    }

    console.log("\nREAD ROUTING");

    for (const tenantId of [
        "tenant_001",
        "tenant_002",
        "tenant_003",
        "tenant_004"
    ]) {
        console.log(
            tenantId,
            JSON.stringify(database.routeRead(tenantId))
        );
    }

    console.log("\nPARTITION QUERY");

    const partition = DatabaseScalingSimulator.getPartition(now);

    for (const record of database.getPartitionRecords(partition)) {
        console.log(record);
    }

    console.log("\nSTATISTICS");
    console.log(JSON.stringify(database.statistics(), null, 2));

    console.log("\nSIMULATION COMPLETED");
}

if (require.main === module) {
    try {
        main();
    } catch (error) {
        console.error(`ERROR: ${error.message}`);
        process.exitCode = 1;
    }
}

module.exports = { DatabaseScalingSimulator };
