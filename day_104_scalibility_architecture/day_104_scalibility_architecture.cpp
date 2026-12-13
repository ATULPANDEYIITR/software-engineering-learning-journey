#include <algorithm>
#include <cstdint>
#include <ctime>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Database Scaling Simulator
 *
 * C++17 implementation of:
 * 1. Read replica routing.
 * 2. Replication lag validation.
 * 3. Primary fallback.
 * 4. Monthly partitioning.
 * 5. Deterministic tenant-based sharding.
 * 6. Round-robin replica selection.
 */

struct Replica {
    std::string id;
    int shardId;
    int lagMs;
    int maxAllowedLagMs;
    bool healthy;
    std::uint64_t readsServed = 0;
};

struct Record {
    std::string id;
    std::string tenantId;
    std::string eventTime;
    std::string partition;
    std::string payload;
    int shardId;
};

struct ReadRoute {
    std::string source;
    std::optional<std::string> replicaId;
    int shardId;
    std::string reason;
};

class DatabaseScalingSimulator {
private:
    int shardCount;

    std::unordered_map<std::string, Record> records;
    std::map<std::string, std::vector<std::string>> partitions;
    std::vector<std::vector<Replica>> replicas;
    std::vector<std::size_t> replicaCursors;
    std::vector<std::uint64_t> primaryReads;
    std::vector<std::uint64_t> primaryWrites;

    static void validateIdentifier(
        const std::string& value,
        const std::string& field
    ) {
        static const std::regex pattern("^[A-Za-z0-9_-]{1,128}$");

        if (!std::regex_match(value, pattern)) {
            throw std::invalid_argument("Invalid " + field + ".");
        }
    }

    static std::uint64_t stableHash(const std::string& value) {
        // Unsigned overflow is defined modulo 2^64.
        std::uint64_t hash = 14695981039346656037ULL;

        for (unsigned char byte : value) {
            hash ^= byte;
            hash *= 1099511628211ULL;
        }

        return hash;
    }

    static std::string validateEventTime(const std::string& value) {
        static const std::regex pattern(
            R"(^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})Z$)"
        );

        std::smatch match;

        if (!std::regex_match(value, match, pattern)) {
            throw std::invalid_argument(
                "Timestamp must use YYYY-MM-DDTHH:MM:SSZ format."
            );
        }

        int year = std::stoi(match[1]);
        int month = std::stoi(match[2]);
        int day = std::stoi(match[3]);
        int hour = std::stoi(match[4]);
        int minute = std::stoi(match[5]);
        int second = std::stoi(match[6]);

        if (
            month < 1 || month > 12 ||
            day < 1 || day > 31 ||
            hour > 23 || minute > 59 || second > 59
        ) {
            throw std::invalid_argument("Invalid timestamp.");
        }

        static const int monthDays[] = {
            31, 28, 31, 30, 31, 30,
            31, 31, 30, 31, 30, 31
        };

        bool leap = (year % 4 == 0 && year % 100 != 0) ||
                    (year % 400 == 0);

        int maximumDay = monthDays[month - 1];

        if (month == 2 && leap) {
            maximumDay = 29;
        }

        if (day > maximumDay) {
            throw std::invalid_argument("Invalid calendar date.");
        }

        return value;
    }

    static std::string getPartition(const std::string& eventTime) {
        return "events_" + eventTime.substr(0, 4) + "_" +
               eventTime.substr(5, 2);
    }

public:
    explicit DatabaseScalingSimulator(int count)
        : shardCount(count) {
        if (count < 1 || count > 1024) {
            throw std::invalid_argument(
                "Shard count must be between 1 and 1024."
            );
        }

        replicas.resize(count);
        replicaCursors.resize(count, 0);
        primaryReads.resize(count, 0);
        primaryWrites.resize(count, 0);
    }

    int getShard(const std::string& tenantId) const {
        validateIdentifier(tenantId, "tenant ID");
        return static_cast<int>(stableHash(tenantId) % shardCount);
    }

    void addReplica(
        const std::string& replicaId,
        int shardId,
        int lagMs = 0,
        bool healthy = true,
        int maxAllowedLagMs = 100
    ) {
        validateIdentifier(replicaId, "replica ID");

        if (shardId < 0 || shardId >= shardCount) {
            throw std::out_of_range("Invalid shard ID.");
        }

        if (lagMs < 0 || maxAllowedLagMs < 0) {
            throw std::invalid_argument("Replication lag cannot be negative.");
        }

        for (const auto& group : replicas) {
            for (const auto& replica : group) {
                if (replica.id == replicaId) {
                    throw std::invalid_argument("Duplicate replica ID.");
                }
            }
        }

        replicas[shardId].push_back({
            replicaId,
            shardId,
            lagMs,
            maxAllowedLagMs,
            healthy,
            0
        });
    }

    void updateReplica(
        const std::string& replicaId,
        std::optional<bool> healthy = std::nullopt,
        std::optional<int> lagMs = std::nullopt
    ) {
        validateIdentifier(replicaId, "replica ID");

        if (lagMs && *lagMs < 0) {
            throw std::invalid_argument("Replication lag cannot be negative.");
        }

        for (auto& group : replicas) {
            for (auto& replica : group) {
                if (replica.id == replicaId) {
                    if (healthy) {
                        replica.healthy = *healthy;
                    }

                    if (lagMs) {
                        replica.lagMs = *lagMs;
                    }

                    return;
                }
            }
        }

        throw std::runtime_error("Replica not found.");
    }

    Record write(
        const std::string& recordId,
        const std::string& tenantId,
        const std::string& eventTime,
        const std::string& payload
    ) {
        validateIdentifier(recordId, "record ID");
        validateIdentifier(tenantId, "tenant ID");

        if (records.find(recordId) != records.end()) {
            throw std::invalid_argument("Duplicate record ID.");
        }

        if (payload.size() > 1024 * 1024) {
            throw std::invalid_argument("Payload exceeds 1 MB.");
        }

        std::string timestamp = validateEventTime(eventTime);
        int shardId = getShard(tenantId);
        std::string partition = getPartition(timestamp);

        Record record{
            recordId,
            tenantId,
            timestamp,
            partition,
            payload,
            shardId
        };

        records.emplace(recordId, record);
        partitions[partition].push_back(recordId);
        primaryWrites[shardId]++;

        return record;
    }

    ReadRoute routeRead(const std::string& tenantId) {
        int shardId = getShard(tenantId);
        auto& group = replicas[shardId];

        if (!group.empty()) {
            std::size_t start = replicaCursors[shardId] % group.size();

            for (std::size_t offset = 0; offset < group.size(); offset++) {
                std::size_t index = (start + offset) % group.size();
                Replica& replica = group[index];

                if (
                    replica.healthy &&
                    replica.lagMs <= replica.maxAllowedLagMs
                ) {
                    replica.readsServed++;

                    replicaCursors[shardId] =
                        (index + 1) % group.size();

                    return {
                        "replica",
                        replica.id,
                        shardId,
                        ""
                    };
                }
            }
        }

        primaryReads[shardId]++;

        return {
            "primary",
            std::nullopt,
            shardId,
            "No healthy replica within the allowed lag."
        };
    }

    std::optional<Record> getRecord(const std::string& recordId) const {
        validateIdentifier(recordId, "record ID");

        auto iterator = records.find(recordId);

        if (iterator == records.end()) {
            return std::nullopt;
        }

        return iterator->second;
    }

    std::vector<Record> getPartitionRecords(
        const std::string& partitionName
    ) const {
        validateIdentifier(partitionName, "partition name");

        std::vector<Record> result;
        auto iterator = partitions.find(partitionName);

        if (iterator == partitions.end()) {
            return result;
        }

        for (const auto& recordId : iterator->second) {
            result.push_back(records.at(recordId));
        }

        return result;
    }

    void printStatistics() const {
        std::cout << "\nSTATISTICS\n";

        std::cout << "Total records: " << records.size() << '\n';
        std::cout << "Shard count: " << shardCount << '\n';
        std::cout << "Partition count: " << partitions.size() << '\n';

        std::cout << "\nPARTITIONS\n";

        for (const auto& [name, ids] : partitions) {
            std::cout << name << ": " << ids.size() << '\n';
        }

        std::cout << "\nSHARD STATISTICS\n";

        for (int shard = 0; shard < shardCount; shard++) {
            std::cout
                << "Shard " << shard
                << " | Writes: " << primaryWrites[shard]
                << " | Primary reads: " << primaryReads[shard]
                << '\n';

            for (const auto& replica : replicas[shard]) {
                std::cout
                    << "  Replica: " << replica.id
                    << " | Healthy: "
                    << (replica.healthy ? "yes" : "no")
                    << " | Lag: " << replica.lagMs << " ms"
                    << " | Reads: " << replica.readsServed
                    << '\n';
            }
        }
    }
};

int main() {
    try {
        DatabaseScalingSimulator database(4);

        database.addReplica("replica_0_a", 0, 15);
        database.addReplica("replica_0_b", 0, 35);
        database.addReplica("replica_1_a", 1, 20);
        database.addReplica("replica_2_a", 2, 250);
        database.addReplica("replica_3_a", 3, 10);
        database.addReplica("replica_1_b", 1, 500, false);

        const std::vector<std::tuple<
            std::string, std::string, std::string
        >> samples = {
            {"order_001", "tenant_001", "{\"amount\":1500}"},
            {"order_002", "tenant_002", "{\"amount\":2500}"},
            {"order_003", "tenant_003", "{\"amount\":3500}"},
            {"order_004", "tenant_004", "{\"amount\":4500}"},
            {"order_005", "tenant_001", "{\"amount\":1800}"}
        };

        for (const auto& [id, tenant, payload] : samples) {
            Record record = database.write(
                id,
                tenant,
                "2026-12-13T12:00:00Z",
                payload
            );

            std::cout
                << "WRITE " << record.id
                << ": shard=" << record.shardId
                << ", partition=" << record.partition
                << '\n';
        }

        std::cout << "\nREAD ROUTING\n";

        for (const auto& tenant : {
            "tenant_001",
            "tenant_002",
            "tenant_003",
            "tenant_004"
        }) {
            ReadRoute route = database.routeRead(tenant);

            std::cout
                << tenant
                << " | source=" << route.source
                << " | shard=" << route.shardId;

            if (route.replicaId) {
                std::cout << " | replica=" << *route.replicaId;
            }

            if (!route.reason.empty()) {
                std::cout << " | reason=" << route.reason;
            }

            std::cout << '\n';
        }

        std::cout << "\nPARTITION QUERY\n";

        for (const auto& record :
            database.getPartitionRecords("events_2026_12")) {
            std::cout
                << record.id << " | "
                << record.tenantId << " | "
                << record.payload << '\n';
        }

        database.printStatistics();

        std::cout << "\nSIMULATION COMPLETED\n";

    } catch (const std::exception& exception) {
        std::cerr << "ERROR: " << exception.what() << '\n';
        return 1;
    }

    return 0;
}
