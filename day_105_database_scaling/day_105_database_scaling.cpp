#include <algorithm>
#include <cstdint>
#include <iostream>
#include <map>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Scalability Architecture Simulator
 *
 * C++17 implementation:
 * - Stateless request routing
 * - Hash-based horizontal sharding
 * - Three-way replication
 * - Quorum-based reads and writes
 * - Replica health management
 * - Version-based conflict resolution
 */

constexpr int SHARD_COUNT = 4;
constexpr int REPLICATION_FACTOR = 3;
constexpr int QUORUM = 2;

struct Record {
    std::optional<std::string> value;
    std::uint64_t version;
    bool deleted;
};

class Replica {
public:
    int shardId;
    int replicaId;
    bool healthy = true;

    std::map<std::string, Record> records;

    Replica(int shard, int replica)
        : shardId(shard), replicaId(replica) {}

    std::optional<Record> get(const std::string& key) const {
        auto it = records.find(key);

        if (it == records.end()) {
            return std::nullopt;
        }

        return it->second;
    }

    void put(const std::string& key, const Record& record) {
        auto it = records.find(key);

        if (it == records.end() ||
            record.version >= it->second.version) {
            records[key] = record;
        }
    }
};

class Shard {
private:
    std::vector<Replica> replicas;

public:
    explicit Shard(int shardId) {
        for (int i = 0; i < REPLICATION_FACTOR; ++i) {
            replicas.emplace_back(shardId, i);
        }
    }

    std::vector<Replica*> healthyReplicas() {
        std::vector<Replica*> result;

        for (auto& replica : replicas) {
            if (replica.healthy) {
                result.push_back(&replica);
            }
        }

        return result;
    }

    std::optional<Record> getRecord(const std::string& key) {
        auto healthy = healthyReplicas();

        if (static_cast<int>(healthy.size()) < QUORUM) {
            throw std::runtime_error("Read quorum unavailable.");
        }

        std::optional<Record> latest;

        for (const auto* replica : healthy) {
            auto record = replica->get(key);

            if (record &&
                (!latest || record->version > latest->version)) {
                latest = record;
            }
        }

        return latest;
    }

    std::uint64_t writeRecord(
        const std::string& key,
        std::optional<std::string> value,
        bool deleted
    ) {
        auto healthy = healthyReplicas();

        if (static_cast<int>(healthy.size()) < QUORUM) {
            throw std::runtime_error("Write quorum unavailable.");
        }

        auto current = getRecord(key);

        const std::uint64_t version =
            current ? current->version + 1 : 1;

        Record record{value, version, deleted};

        for (auto* replica : healthy) {
            replica->put(key, record);
        }

        return version;
    }

    void setReplicaHealth(int replicaId, bool healthy) {
        if (replicaId < 0 || replicaId >= REPLICATION_FACTOR) {
            throw std::invalid_argument("Invalid replica ID.");
        }

        replicas[replicaId].healthy = healthy;
    }

    int healthyCount() {
        return static_cast<int>(healthyReplicas().size());
    }
};

class StatelessService {
private:
    std::vector<Shard> shards;

    static std::uint64_t fnv1a64(const std::string& value) {
        std::uint64_t hash = 14695981039346656037ULL;

        for (unsigned char byte : value) {
            hash ^= byte;
            hash *= 1099511628211ULL;
        }

        return hash;
    }

    int routeShard(const std::string& key) const {
        if (key.empty()) {
            throw std::invalid_argument("Key cannot be empty.");
        }

        return static_cast<int>(
            fnv1a64(key) % SHARD_COUNT
        );
    }

    void validateKey(const std::string& key) const {
        if (key.empty() || key.size() > 256) {
            throw std::invalid_argument(
                "Key must contain 1-256 characters."
            );
        }
    }

public:
    StatelessService() {
        for (int i = 0; i < SHARD_COUNT; ++i) {
            shards.emplace_back(i);
        }
    }

    std::string put(
        const std::string& key,
        const std::string& value
    ) {
        validateKey(key);

        if (value.size() > 10000) {
            throw std::invalid_argument("Value exceeds 10000 characters.");
        }

        const int shardId = routeShard(key);

        const auto version = shards[shardId].writeRecord(
            key, value, false
        );

        return "STORED shard=" + std::to_string(shardId) +
               " version=" + std::to_string(version);
    }

    std::string get(const std::string& key) {
        validateKey(key);

        const int shardId = routeShard(key);
        auto record = shards[shardId].getRecord(key);

        if (!record || record->deleted) {
            return "NOT_FOUND";
        }

        return "VALUE " + record->value.value_or("") +
               " version=" + std::to_string(record->version) +
               " shard=" + std::to_string(shardId);
    }

    std::string remove(const std::string& key) {
        validateKey(key);

        const int shardId = routeShard(key);

        auto existing = shards[shardId].getRecord(key);

        if (!existing || existing->deleted) {
            return "NOT_FOUND";
        }

        auto version = shards[shardId].writeRecord(
            key, std::nullopt, true
        );

        return "DELETED version=" + std::to_string(version) +
               " shard=" + std::to_string(shardId);
    }

    std::string setHealth(
        int shardId,
        int replicaId,
        bool healthy
    ) {
        if (shardId < 0 || shardId >= SHARD_COUNT) {
            throw std::invalid_argument("Invalid shard ID.");
        }

        shards[shardId].setReplicaHealth(replicaId, healthy);

        return healthy ? "REPLICA_ONLINE" : "REPLICA_OFFLINE";
    }

    std::string status() {
        std::ostringstream output;

        for (int i = 0; i < SHARD_COUNT; ++i) {
            output << "SHARD " << i << ": "
                   << shards[i].healthyCount()
                   << "/" << REPLICATION_FACTOR
                   << " replicas healthy";

            if (i + 1 < SHARD_COUNT) {
                output << '\n';
            }
        }

        return output.str();
    }

    std::string execute(const std::string& line) {
        std::istringstream input(line);

        std::string command;
        std::string key;
        std::string value;

        if (!(input >> command)) {
            return "";
        }

        std::transform(
            command.begin(),
            command.end(),
            command.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::toupper(c));
            }
        );

        try {
            if (command == "PUT") {
                if (!(input >> key)) {
                    throw std::invalid_argument("Usage: PUT key value");
                }

                std::getline(input, value);

                if (value.empty()) {
                    throw std::invalid_argument("Value cannot be empty.");
                }

                const auto first = value.find_first_not_of(" \t");

                if (first == std::string::npos) {
                    throw std::invalid_argument("Value cannot be empty.");
                }

                value.erase(0, first);

                return put(key, value);
            }

            if (command == "GET" || command == "DELETE") {
                std::string extra;

                if (!(input >> key) || (input >> extra)) {
                    throw std::invalid_argument(
                        command == "GET"
                            ? "Usage: GET key"
                            : "Usage: DELETE key"
                    );
                }

                return command == "GET" ? get(key) : remove(key);
            }

            if (command == "FAIL" || command == "RECOVER") {
                int shardId;
                int replicaId;
                std::string extra;

                if (!(input >> shardId >> replicaId) || (input >> extra)) {
                    throw std::invalid_argument(
                        "Usage: FAIL/RECOVER shard_id replica_id"
                    );
                }

                return setHealth(
                    shardId,
                    replicaId,
                    command == "RECOVER"
                );
            }

            if (command == "STATUS") {
                std::string extra;

                if (input >> extra) {
                    throw std::invalid_argument("Usage: STATUS");
                }

                return status();
            }

            if (command == "EXIT") {
                return "EXIT";
            }

            return "ERROR: Unknown command.";

        } catch (const std::exception& error) {
            return std::string("ERROR: ") + error.what();
        }
    }
};

int main() {
    StatelessService service;

    std::cout << "Distributed Key-Value Cluster\n";
    std::cout << "Commands: PUT, GET, DELETE, FAIL, RECOVER, STATUS, EXIT\n";

    std::string line;

    while (std::getline(std::cin, line)) {
        const std::string result = service.execute(line);

        if (result == "EXIT") {
            break;
        }

        if (!result.empty()) {
            std::cout << result << '\n';
        }
    }

    return 0;
}
