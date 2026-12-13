"use strict";

/*
 * Scalability Architecture Simulator
 *
 * Features:
 * - Stateless request processing
 * - Consistent deterministic hash routing
 * - Horizontal sharding
 * - Three-way replication
 * - Quorum-based operations
 * - Replica failure and recovery
 *
 * Requires Node.js 18+
 */

const SHARD_COUNT = 4;
const REPLICATION_FACTOR = 3;
const QUORUM = Math.floor(REPLICATION_FACTOR / 2) + 1;

function fnv1a64(value) {
    let hash = 14695981039346656037n;
    const prime = 1099511628211n;
    const mask = (1n << 64n) - 1n;

    for (const byte of Buffer.from(value, "utf8")) {
        hash ^= BigInt(byte);
        hash = (hash * prime) & mask;
    }

    return hash;
}

function routeShard(key) {
    if (typeof key !== "string" || key.length === 0) {
        throw new Error("Key cannot be empty.");
    }

    return Number(fnv1a64(key) % BigInt(SHARD_COUNT));
}

class Replica {
    constructor(shardId, replicaId) {
        this.shardId = shardId;
        this.replicaId = replicaId;
        this.nodeId = `shard-${shardId}-replica-${replicaId}`;
        this.healthy = true;
        this.records = new Map();
    }

    get(key) {
        return this.records.get(key) ?? null;
    }

    put(key, record) {
        const current = this.records.get(key);

        if (!current || record.version >= current.version) {
            this.records.set(key, { ...record });
        }
    }
}

class Shard {
    constructor(shardId) {
        this.shardId = shardId;

        this.replicas = Array.from(
            { length: REPLICATION_FACTOR },
            (_, index) => new Replica(shardId, index)
        );
    }

    healthyReplicas() {
        return this.replicas.filter(replica => replica.healthy);
    }

    getRecord(key) {
        const healthy = this.healthyReplicas();

        if (healthy.length < QUORUM) {
            throw new Error("Read quorum unavailable.");
        }

        const records = healthy
            .map(replica => replica.get(key))
            .filter(record => record !== null);

        if (records.length === 0) {
            return null;
        }

        return records.reduce(
            (latest, current) =>
                current.version > latest.version ? current : latest
        );
    }

    writeRecord(key, value, deleted) {
        const healthy = this.healthyReplicas();

        if (healthy.length < QUORUM) {
            throw new Error("Write quorum unavailable.");
        }

        const current = this.getRecord(key);
        const version = current ? current.version + 1 : 1;

        const record = {
            value,
            version,
            deleted
        };

        for (const replica of healthy) {
            replica.put(key, record);
        }

        return version;
    }

    setReplicaHealth(replicaId, healthy) {
        if (
            !Number.isInteger(replicaId) ||
            replicaId < 0 ||
            replicaId >= REPLICATION_FACTOR
        ) {
            throw new Error("Invalid replica ID.");
        }

        this.replicas[replicaId].healthy = healthy;
    }
}

class StatelessService {
    constructor() {
        this.shards = Array.from(
            { length: SHARD_COUNT },
            (_, index) => new Shard(index)
        );
    }

    put(key, value) {
        if (typeof key !== "string" || key.length < 1 || key.length > 256) {
            throw new Error("Key must contain 1-256 characters.");
        }

        if (typeof value !== "string" || value.length > 10000) {
            throw new Error("Invalid value or value exceeds 10000 characters.");
        }

        const shardId = routeShard(key);

        const version = this.shards[shardId].writeRecord(
            key,
            value,
            false
        );

        return `STORED shard=${shardId} version=${version}`;
    }

    get(key) {
        const shardId = routeShard(key);
        const record = this.shards[shardId].getRecord(key);

        if (!record || record.deleted) {
            return "NOT_FOUND";
        }

        return `VALUE ${record.value} version=${record.version} shard=${shardId}`;
    }

    delete(key) {
        const shardId = routeShard(key);
        const shard = this.shards[shardId];

        const existing = shard.getRecord(key);

        if (!existing || existing.deleted) {
            return "NOT_FOUND";
        }

        const version = shard.writeRecord(key, null, true);

        return `DELETED version=${version} shard=${shardId}`;
    }

    setHealth(shardId, replicaId, healthy) {
        if (
            !Number.isInteger(shardId) ||
            shardId < 0 ||
            shardId >= SHARD_COUNT
        ) {
            throw new Error("Invalid shard ID.");
        }

        this.shards[shardId].setReplicaHealth(
            replicaId,
            healthy
        );

        return healthy ? "REPLICA_ONLINE" : "REPLICA_OFFLINE";
    }

    status() {
        return this.shards.map(shard => {
            const healthy = shard.healthyReplicas().length;

            return `SHARD ${shard.shardId}: ${healthy}/${REPLICATION_FACTOR} replicas healthy`;
        }).join("\n");
    }

    execute(line) {
        const input = line.trim();

        if (!input) return "";

        const match = input.match(/^(\S+)(?:\s+(\S+))?(?:\s+([\s\S]*))?$/);

        if (!match) return "ERROR: Invalid command.";

        const [, rawCommand, key, value] = match;
        const command = rawCommand.toUpperCase();

        try {
            switch (command) {
                case "PUT":
                    if (key === undefined || value === undefined) {
                        throw new Error("Usage: PUT key value");
                    }
                    return this.put(key, value);

                case "GET":
                    if (key === undefined || value !== undefined) {
                        throw new Error("Usage: GET key");
                    }
                    return this.get(key);

                case "DELETE":
                    if (key === undefined || value !== undefined) {
                        throw new Error("Usage: DELETE key");
                    }
                    return this.delete(key);

                case "FAIL":
                case "RECOVER": {
                    if (key === undefined || value === undefined) {
                        throw new Error(`Usage: ${command} shard_id replica_id`);
                    }

                    const shardId = Number(key);
                    const replicaId = Number(value);

                    if (!Number.isInteger(shardId) ||
                        !Number.isInteger(replicaId)) {
                        throw new Error("Shard and replica IDs must be integers.");
                    }

                    return this.setHealth(
                        shardId,
                        replicaId,
                        command === "RECOVER"
                    );
                }

                case "STATUS":
                    return this.status();

                case "EXIT":
                    return "EXIT";

                default:
                    return "ERROR: Unknown command.";
            }
        } catch (error) {
            return `ERROR: ${error.message}`;
        }
    }
}

async function main() {
    const readline = require("node:readline");

    const service = new StatelessService();

    const terminal = readline.createInterface({
        input: process.stdin,
        output: process.stdout,
        terminal: false
    });

    console.log("Distributed Key-Value Cluster");
    console.log("Commands: PUT, GET, DELETE, FAIL, RECOVER, STATUS, EXIT");

    for await (const line of terminal) {
        const result = service.execute(line);

        if (result === "EXIT") {
            terminal.close();
            break;
        }

        if (result) {
            console.log(result);
        }
    }
}

if (require.main === module) {
    main().catch(error => {
        console.error(`Fatal error: ${error.message}`);
        process.exitCode = 1;
    });
}

module.exports = {
    StatelessService,
    routeShard,
    fnv1a64
};
