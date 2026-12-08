
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

enum class Consistency {
    EVENTUAL,
    STRONG
};

enum class CacheResult {
    HIT,
    MISS,
    EXPIRED,
    NODE_UNAVAILABLE
};

struct CacheEntry {
    string value;
    uint64_t version;
    chrono::steady_clock::time_point expiresAt;
};

class CacheNode {
private:
    string id;
    size_t capacity;
    bool available = true;

    unordered_map<string, CacheEntry> entries;
    uint64_t hits = 0;
    uint64_t misses = 0;
    uint64_t evictions = 0;

public:
    CacheNode(const string& nodeId, size_t maxEntries)
        : id(nodeId), capacity(maxEntries) {
        if (id.empty() || capacity == 0) {
            throw invalid_argument("Invalid node configuration");
        }
    }

    const string& getId() const {
        return id;
    }

    void setAvailable(bool state) {
        available = state;
    }

    bool isAvailable() const {
        return available;
    }

    optional<CacheEntry> get(const string& key) {
        if (!available) {
            misses++;
            return nullopt;
        }

        auto it = entries.find(key);

        if (it == entries.end()) {
            misses++;
            return nullopt;
        }

        if (it->second.expiresAt <= chrono::steady_clock::now()) {
            entries.erase(it);
            misses++;
            return nullopt;
        }

        hits++;
        return it->second;
    }

    void put(const string& key, const CacheEntry& entry) {
        if (!available) {
            throw runtime_error("Cache node unavailable");
        }

        auto it = entries.find(key);

        if (it != entries.end() &&
            it->second.version > entry.version) {
            return;
        }

        entries[key] = entry;

        if (entries.size() > capacity) {
            auto oldest = min_element(
                entries.begin(),
                entries.end(),
                [](const auto& a, const auto& b) {
                    return a.second.expiresAt < b.second.expiresAt;
                }
            );

            if (oldest != entries.end()) {
                entries.erase(oldest);
                evictions++;
            }
        }
    }

    void invalidate(const string& key, uint64_t version) {
        if (!available) {
            throw runtime_error("Cache node unavailable");
        }

        auto it = entries.find(key);

        if (it != entries.end() && it->second.version <= version) {
            entries.erase(it);
        }
    }

    void invalidateAll() {
        entries.clear();
    }

    void printStats() const {
        cout << id
             << " hits=" << hits
             << " misses=" << misses
             << " evictions=" << evictions
             << " entries=" << entries.size()
             << " available=" << available
             << '\n';
    }
};

class ConsistentHashRing {
private:
    map<uint64_t, string> ring;
    size_t replicas;

    static uint64_t hash(const string& input) {
        // FNV-1a 64-bit hash for deterministic demonstration.
        uint64_t value = 14695981039346656037ULL;

        for (unsigned char c : input) {
            value ^= c;
            value *= 1099511628211ULL;
        }

        return value;
    }

public:
    explicit ConsistentHashRing(size_t virtualNodes = 64)
        : replicas(virtualNodes) {
        if (replicas == 0) {
            throw invalid_argument("Virtual nodes must be positive");
        }
    }

    void addNode(const string& id) {
        for (size_t i = 0; i < replicas; ++i) {
            ring[hash(id + ":" + to_string(i))] = id;
        }
    }

    void removeNode(const string& id) {
        for (auto it = ring.begin(); it != ring.end();) {
            if (it->second == id) {
                it = ring.erase(it);
            } else {
                ++it;
            }
        }
    }

    string locate(const string& key) const {
        if (ring.empty()) {
            throw runtime_error("No available cache nodes");
        }

        uint64_t position = hash(key);
        auto it = ring.lower_bound(position);

        if (it == ring.end()) {
            it = ring.begin();
        }

        return it->second;
    }
};

class DistributedCache {
private:
    unordered_map<string, unique_ptr<CacheNode>> nodes;
    ConsistentHashRing ring;

    unordered_map<string, string> database;
    unordered_map<string, uint64_t> versions;

    Consistency consistency;
    chrono::seconds ttl;

public:
    DistributedCache(
        size_t nodeCount,
        chrono::seconds expiration,
        Consistency mode
    ) : consistency(mode), ttl(expiration) {
        if (nodeCount == 0 || expiration.count() <= 0) {
            throw invalid_argument("Invalid cluster configuration");
        }

        for (size_t i = 1; i <= nodeCount; ++i) {
            addNode("node-" + to_string(i));
        }
    }

    void addNode(const string& id) {
        if (nodes.count(id)) {
            throw invalid_argument("Duplicate node");
        }

        nodes[id] = make_unique<CacheNode>(id, 1000);
        ring.addNode(id);
    }

    void removeNode(const string& id) {
        if (!nodes.count(id)) {
            throw invalid_argument("Unknown node");
        }

        if (nodes.size() <= 1) {
            throw runtime_error("Cannot remove final node");
        }

        nodes.erase(id);
        ring.removeNode(id);
    }

    void seed(const string& key, const string& value) {
        if (key.empty()) {
            throw invalid_argument("Empty database key");
        }

        database[key] = value;
        versions.try_emplace(key, 1);
    }

    string get(const string& key) {
        if (key.empty()) {
            throw invalid_argument("Empty cache key");
        }

        string owner = ring.locate(key);
        CacheNode& node = *nodes.at(owner);

        auto cached = node.get(key);
        uint64_t currentVersion = versions[key];

        if (cached && cached->version == currentVersion) {
            return cached->value;
        }

        auto db = database.find(key);

        if (db == database.end()) {
            throw out_of_range("Database record not found");
        }

        CacheEntry entry{
            db->second,
            currentVersion,
            chrono::steady_clock::now() + ttl
        };

        try {
            node.put(key, entry);
        } catch (const runtime_error&) {
            // Database remains the authoritative source.
        }

        return db->second;
    }

    void invalidateReplicas(
        const string& key,
        uint64_t version
    ) {
        vector<string> failed;

        for (auto& [id, node] : nodes) {
            try {
                node->invalidate(key, version);
            } catch (const runtime_error&) {
                failed.push_back(id);
            }
        }

        if (!failed.empty() && consistency == Consistency::STRONG) {
            throw runtime_error(
                "Strong invalidation incomplete"
            );
        }
    }

    uint64_t put(const string& key, const string& value) {
        if (key.empty()) {
            throw invalid_argument("Empty cache key");
        }

        uint64_t version = versions[key] + 1;

        // Commit authoritative data before invalidating cached copies.
        database[key] = value;
        versions[key] = version;

        invalidateReplicas(key, version);
        return version;
    }

    bool erase(const string& key) {
        auto it = database.find(key);

        if (it == database.end()) {
            return false;
        }

        database.erase(it);
        uint64_t version = ++versions[key];

        invalidateReplicas(key, version);
        return true;
    }

    void setNodeAvailability(
        const string& id,
        bool available
    ) {
        if (!nodes.count(id)) {
            throw invalid_argument("Unknown node");
        }

        nodes.at(id)->setAvailable(available);
    }

    void printStatistics() const {
        cout << "\nCluster statistics\n";

        for (const auto& [id, node] : nodes) {
            node->printStats();
        }
    }
};

int main() {
    try {
        DistributedCache cache(
            3,
            chrono::seconds(30),
            Consistency::EVENTUAL
        );

        cache.seed("inventory:1001", "75");
        cache.seed("inventory:1002", "120");

        cout << "Initial value: "
             << cache.get("inventory:1001") << '\n';

        uint64_t version = cache.put("inventory:1001", "60");

        cout << "Updated version: " << version << '\n';
        cout << "Updated value: "
             << cache.get("inventory:1001") << '\n';

        string owner = "node-1";
        cache.setNodeAvailability(owner, false);

        cout << "Read with unavailable node: "
             << cache.get("inventory:1002") << '\n';

        cache.setNodeAvailability(owner, true);

        cache.erase("inventory:1002");

        try {
            cache.get("inventory:1002");
        } catch (const out_of_range& error) {
            cout << "Expected missing record: "
                 << error.what() << '\n';
        }

        cache.addNode("node-4");
        cache.removeNode("node-4");

        cache.printStatistics();

        cout << "\nDistributed cache demonstration completed.\n";
    } catch (const exception& error) {
        cerr << "Application error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
