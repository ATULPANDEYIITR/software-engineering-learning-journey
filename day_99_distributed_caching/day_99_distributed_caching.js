
"use strict";

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

class CacheError extends Error {}
class NodeUnavailableError extends CacheError {}
class CacheConsistencyError extends CacheError {}

class CacheNode {
    constructor(id, capacity = 1000) {
        if (!id || !Number.isInteger(capacity) || capacity < 1) {
            throw new TypeError("Invalid node configuration");
        }

        this.id = id;
        this.capacity = capacity;
        this.entries = new Map();
        this.available = true;
        this.metrics = { hits: 0, misses: 0, evictions: 0 };
    }

    checkAvailable() {
        if (!this.available) {
            throw new NodeUnavailableError(`${this.id} unavailable`);
        }
    }

    get(key, now = Date.now()) {
        this.checkAvailable();

        const entry = this.entries.get(key);

        if (!entry || entry.expiresAt <= now) {
            if (entry) this.entries.delete(key);
            this.metrics.misses++;
            return null;
        }

        this.entries.delete(key);
        this.entries.set(key, entry);
        this.metrics.hits++;

        return { ...entry };
    }

    set(key, entry) {
        this.checkAvailable();

        const current = this.entries.get(key);

        if (current && current.version > entry.version) {
            return false;
        }

        this.entries.delete(key);
        this.entries.set(key, { ...entry });

        if (this.entries.size > this.capacity) {
            const oldest = this.entries.keys().next().value;
            this.entries.delete(oldest);
            this.metrics.evictions++;
        }

        return true;
    }

    invalidate(key, version) {
        this.checkAvailable();

        const entry = this.entries.get(key);

        if (entry && entry.version <= version) {
            this.entries.delete(key);
        }
    }
}

class HashRing {
    constructor(replicas = 64) {
        this.replicas = replicas;
        this.positions = new Map();
        this.sorted = [];
    }

    hash(value) {
        return crypto
            .createHash("sha256")
            .update(value)
            .digest()
            .readBigUInt64BE(0);
    }

    add(id) {
        for (let i = 0; i < this.replicas; i++) {
            const position = this.hash(`${id}:${i}`);
            this.positions.set(position, id);
        }

        this.sorted = [...this.positions.keys()]
            .sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
    }

    remove(id) {
        for (const [position, owner] of this.positions) {
            if (owner === id) this.positions.delete(position);
        }

        this.sorted = [...this.positions.keys()]
            .sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
    }

    locate(key) {
        if (!this.sorted.length) {
            throw new NodeUnavailableError("Empty cache cluster");
        }

        const target = this.hash(key);
        let low = 0;
        let high = this.sorted.length;

        while (low < high) {
            const mid = Math.floor((low + high) / 2);

            if (this.sorted[mid] < target) low = mid + 1;
            else high = mid;
        }

        return this.positions.get(
            this.sorted[low % this.sorted.length]
        );
    }
}

class DistributedCache extends EventEmitter {
    constructor({
        nodes = 3,
        capacity = 1000,
        ttl = 30000,
        consistency = "eventual"
    } = {}) {
        super();

        if (!Number.isInteger(nodes) || nodes < 1 ||
            !Number.isInteger(ttl) || ttl <= 0 ||
            !["eventual", "strong"].includes(consistency)) {
            throw new TypeError("Invalid cluster configuration");
        }

        this.nodes = new Map();
        this.ring = new HashRing();
        this.database = new Map();
        this.versions = new Map();
        this.capacity = capacity;
        this.ttl = ttl;
        this.consistency = consistency;
        this.invalidationEvents = [];

        for (let i = 1; i <= nodes; i++) {
            this.addNode(`node-${i}`);
        }
    }

    addNode(id) {
        if (this.nodes.has(id)) {
            throw new CacheError("Duplicate node");
        }

        const node = new CacheNode(id, this.capacity);
        this.nodes.set(id, node);
        this.ring.add(id);
        this.emit("nodeAdded", { id });
    }

    async get(key) {
        if (typeof key !== "string" || !key.trim()) {
            throw new TypeError("Invalid cache key");
        }

        const node = this.nodes.get(this.ring.locate(key));
        const version = this.versions.get(key) || 0;

        try {
            const entry = node.get(key);

            if (entry && entry.version === version) {
                return structuredClone(entry.value);
            }
        } catch (error) {
            if (!(error instanceof NodeUnavailableError)) throw error;
            this.emit("nodeFailure", { node: node.id, operation: "get" });
        }

        if (!this.database.has(key)) {
            throw new CacheError(`Record not found: ${key}`);
        }

        const value = this.database.get(key);
        const entry = {
            value,
            version,
            expiresAt: Date.now() + this.ttl
        };

        try {
            node.set(key, entry);
        } catch (error) {
            this.emit("cacheWriteFailure", {
                node: node.id,
                error: error.message
            });
        }

        return structuredClone(value);
    }

    async put(key, value) {
        if (typeof key !== "string" || !key.trim()) {
            throw new TypeError("Invalid cache key");
        }

        // Clone before storing to prevent caller-side object mutation.
        const safeValue = structuredClone(value);
        const version = (this.versions.get(key) || 0) + 1;

        this.database.set(key, safeValue);
        this.versions.set(key, version);

        const failures = [];

        for (const node of this.nodes.values()) {
            try {
                node.invalidate(key, version);
            } catch (error) {
                failures.push(node.id);
            }
        }

        const event = {
            eventId: crypto.randomUUID(),
            key,
            version,
            failures,
            timestamp: Date.now()
        };

        this.invalidationEvents.push(event);
        this.emit("invalidate", event);

        if (failures.length && this.consistency === "strong") {
            throw new CacheConsistencyError(
                `Invalidation failed on: ${failures.join(", ")}`
            );
        }

        return version;
    }

    async delete(key) {
        if (!this.database.has(key)) return false;

        this.database.delete(key);
        const version = (this.versions.get(key) || 0) + 1;
        this.versions.set(key, version);

        const failures = [];

        for (const node of this.nodes.values()) {
            try {
                node.invalidate(key, version);
            } catch {
                failures.push(node.id);
            }
        }

        this.emit("delete", { key, version, failures });

        if (failures.length && this.consistency === "strong") {
            throw new CacheConsistencyError("Delete invalidation incomplete");
        }

        return true;
    }

    async repairNode(id) {
        const node = this.nodes.get(id);

        if (!node) throw new CacheError("Unknown node");

        node.available = true;

        // Rebuild current entries only. Expired entries are not restored.
        for (const [key, value] of this.database) {
            if (this.ring.locate(key) !== id) continue;

            const version = this.versions.get(key);
            node.set(key, {
                value,
                version,
                expiresAt: Date.now() + this.ttl
            });
        }

        this.emit("nodeRecovered", { id });
    }

    stats() {
        return [...this.nodes.values()].map(node => ({
            id: node.id,
            available: node.available,
            entries: node.entries.size,
            ...node.metrics
        }));
    }
}

async function main() {
    const cache = new DistributedCache({
        nodes: 3,
        capacity: 100,
        ttl: 10000,
        consistency: "eventual"
    });

    cache.on("invalidate", event => {
        console.log("Invalidation:", event.key, event.version);
    });

    cache.on("nodeFailure", event => {
        console.error("Node failure:", event);
    });

    await cache.put("customer:101", {
        name: "Aarav",
        balance: 5000
    });

    assert.equal((await cache.get("customer:101")).balance, 5000);

    await cache.put("customer:101", {
        name: "Aarav",
        balance: 6500
    });

    assert.equal((await cache.get("customer:101")).balance, 6500);

    const owner = cache.ring.locate("customer:101");
    cache.nodes.get(owner).available = false;

    assert.equal((await cache.get("customer:101")).balance, 6500);

    await cache.repairNode(owner);

    assert.equal(await cache.delete("customer:101"), true);

    await assert.rejects(
        () => cache.get("customer:101"),
        CacheError
    );

    console.log("Distributed cache tests passed.");
    console.log(cache.stats());
}

main().catch(error => {
    console.error("Fatal error:", error);
    process.exitCode = 1;
});
