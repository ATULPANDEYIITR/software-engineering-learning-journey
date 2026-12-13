import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Database Scaling Simulator
 *
 * Java 17 implementation demonstrating:
 * - Read replicas.
 * - Replication lag checks.
 * - Primary fallback.
 * - Monthly partitioning.
 * - Deterministic tenant-based sharding.
 * - Round-robin replica routing.
 */
public class DatabaseScalingSimulator {

    private static final Pattern IDENTIFIER =
            Pattern.compile("[A-Za-z0-9_-]{1,128}");

    private static final DateTimeFormatter PARTITION_FORMAT =
            DateTimeFormatter.ofPattern("'events_'yyyy_MM")
                    .withZone(ZoneOffset.UTC);

    static final class Replica {
        private final String replicaId;
        private final int shardId;
        private final int maxAllowedLagMs;

        private boolean healthy;
        private int lagMs;
        private long readsServed;

        Replica(
                String replicaId,
                int shardId,
                int lagMs,
                boolean healthy,
                int maxAllowedLagMs
        ) {
            this.replicaId = replicaId;
            this.shardId = shardId;
            this.lagMs = lagMs;
            this.healthy = healthy;
            this.maxAllowedLagMs = maxAllowedLagMs;
        }

        Map<String, Object> toMap() {
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("replicaId", replicaId);
            result.put("shardId", shardId);
            result.put("healthy", healthy);
            result.put("lagMs", lagMs);
            result.put("maxAllowedLagMs", maxAllowedLagMs);
            result.put("readsServed", readsServed);
            return result;
        }
    }

    static final class DatabaseRecord {
        final String recordId;
        final String tenantId;
        final Instant eventTime;
        final String partition;
        final Map<String, Object> payload;
        final int shardId;

        DatabaseRecord(
                String recordId,
                String tenantId,
                Instant eventTime,
                String partition,
                Map<String, Object> payload,
                int shardId
        ) {
            this.recordId = recordId;
            this.tenantId = tenantId;
            this.eventTime = eventTime;
            this.partition = partition;
            this.payload = Map.copyOf(payload);
            this.shardId = shardId;
        }
    }

    static final class ReadRoute {
        final String source;
        final String replicaId;
        final int shardId;
        final String reason;

        ReadRoute(
                String source,
                String replicaId,
                int shardId,
                String reason
        ) {
            this.source = source;
            this.replicaId = replicaId;
            this.shardId = shardId;
            this.reason = reason;
        }

        @Override
        public String toString() {
            return "source=" + source
                    + ", replica=" + replicaId
                    + ", shard=" + shardId
                    + (reason.isEmpty() ? "" : ", reason=" + reason);
        }
    }

    private final int shardCount;

    private final Map<String, DatabaseRecord> records =
            new LinkedHashMap<>();

    private final Map<String, List<String>> partitions =
            new LinkedHashMap<>();

    private final List<List<Replica>> replicas =
            new ArrayList<>();

    private final int[] replicaCursors;
    private final long[] primaryReads;
    private final long[] primaryWrites;

    public DatabaseScalingSimulator(int shardCount) {
        if (shardCount < 1 || shardCount > 1024) {
            throw new IllegalArgumentException(
                    "Shard count must be between 1 and 1024."
            );
        }

        this.shardCount = shardCount;
        this.replicaCursors = new int[shardCount];
        this.primaryReads = new long[shardCount];
        this.primaryWrites = new long[shardCount];

        for (int i = 0; i < shardCount; i++) {
            replicas.add(new ArrayList<>());
        }
    }

    private static String validateIdentifier(
            String value,
            String field
    ) {
        Objects.requireNonNull(value, field + " cannot be null.");

        String normalized = value.trim();

        if (!IDENTIFIER.matcher(normalized).matches()) {
            throw new IllegalArgumentException(
                    "Invalid " + field + "."
            );
        }

        return normalized;
    }

    private static long stableHash(String value) {
        // FNV-1a using Java's defined long overflow behavior.
        long hash = 0xcbf29ce484222325L;

        for (byte current : value.getBytes(java.nio.charset.StandardCharsets.UTF_8)) {
            hash ^= current & 0xffL;
            hash *= 0x100000001b3L;
        }

        return hash;
    }

    public int getShard(String tenantId) {
        String tenant = validateIdentifier(tenantId, "tenant ID");

        return (int) Long.remainderUnsigned(
                stableHash(tenant),
                shardCount
        );
    }

    private static Instant validateTimestamp(Instant timestamp) {
        Objects.requireNonNull(timestamp, "Timestamp cannot be null.");

        return timestamp;
    }

    private static String getPartition(Instant timestamp) {
        return PARTITION_FORMAT.format(timestamp);
    }

    public void addReplica(
            String replicaId,
            int shardId,
            int lagMs,
            boolean healthy,
            int maxAllowedLagMs
    ) {
        replicaId = validateIdentifier(replicaId, "replica ID");

        if (shardId < 0 || shardId >= shardCount) {
            throw new IllegalArgumentException("Invalid shard ID.");
        }

        if (lagMs < 0 || maxAllowedLagMs < 0) {
            throw new IllegalArgumentException(
                    "Replication lag cannot be negative."
            );
        }

        for (List<Replica> group : replicas) {
            for (Replica replica : group) {
                if (replica.replicaId.equals(replicaId)) {
                    throw new IllegalArgumentException(
                            "Duplicate replica ID."
                    );
                }
            }
        }

        replicas.get(shardId).add(
                new Replica(
                        replicaId,
                        shardId,
                        lagMs,
                        healthy,
                        maxAllowedLagMs
                )
        );
    }

    public void updateReplica(
            String replicaId,
            Boolean healthy,
            Integer lagMs
    ) {
        replicaId = validateIdentifier(replicaId, "replica ID");

        if (lagMs != null && lagMs < 0) {
            throw new IllegalArgumentException(
                    "Replication lag cannot be negative."
            );
        }

        for (List<Replica> group : replicas) {
            for (Replica replica : group) {
                if (replica.replicaId.equals(replicaId)) {
                    if (healthy != null) {
                        replica.healthy = healthy;
                    }

                    if (lagMs != null) {
                        replica.lagMs = lagMs;
                    }

                    return;
                }
            }
        }

        throw new IllegalArgumentException("Replica not found.");
    }

    public DatabaseRecord write(
            String recordId,
            String tenantId,
            Instant eventTime,
            Map<String, Object> payload
    ) {
        recordId = validateIdentifier(recordId, "record ID");
        tenantId = validateIdentifier(tenantId, "tenant ID");

        Objects.requireNonNull(payload, "Payload cannot be null.");

        if (records.containsKey(recordId)) {
            throw new IllegalArgumentException("Duplicate record ID.");
        }

        int shardId = getShard(tenantId);
        Instant timestamp = validateTimestamp(eventTime);
        String partition = getPartition(timestamp);

        DatabaseRecord record = new DatabaseRecord(
                recordId,
                tenantId,
                timestamp,
                partition,
                payload,
                shardId
        );

        records.put(recordId, record);

        partitions.computeIfAbsent(
                partition,
                key -> new ArrayList<>()
        ).add(recordId);

        primaryWrites[shardId]++;

        return record;
    }

    public ReadRoute routeRead(String tenantId) {
        int shardId = getShard(tenantId);
        List<Replica> group = replicas.get(shardId);

        if (!group.isEmpty()) {
            int start = replicaCursors[shardId] % group.size();

            for (int offset = 0; offset < group.size(); offset++) {
                int index = (start + offset) % group.size();
                Replica replica = group.get(index);

                if (
                        replica.healthy &&
                        replica.lagMs <= replica.maxAllowedLagMs
                ) {
                    replica.readsServed++;

                    replicaCursors[shardId] =
                            (index + 1) % group.size();

                    return new ReadRoute(
                            "replica",
                            replica.replicaId,
                            shardId,
                            ""
                    );
                }
            }
        }

        primaryReads[shardId]++;

        return new ReadRoute(
                "primary",
                null,
                shardId,
                "No healthy replica within the allowed lag."
        );
    }

    public Optional<DatabaseRecord> getRecord(String recordId) {
        recordId = validateIdentifier(recordId, "record ID");

        return Optional.ofNullable(records.get(recordId));
    }

    public List<DatabaseRecord> getPartitionRecords(String partition) {
        partition = validateIdentifier(partition, "partition name");

        List<String> recordIds = partitions.getOrDefault(
                partition,
                List.of()
        );

        List<DatabaseRecord> result = new ArrayList<>();

        for (String recordId : recordIds) {
            result.add(records.get(recordId));
        }

        return List.copyOf(result);
    }

    public void printStatistics() {
        System.out.println("\nSTATISTICS");
        System.out.println("Total records: " + records.size());
        System.out.println("Shard count: " + shardCount);
        System.out.println("Partition count: " + partitions.size());

        System.out.println("\nPARTITIONS");

        partitions.forEach(
                (name, ids) ->
                        System.out.println(name + ": " + ids.size())
        );

        System.out.println("\nSHARD STATISTICS");

        for (int shard = 0; shard < shardCount; shard++) {
            System.out.printf(
                    "Shard %d | Writes: %d | Primary reads: %d%n",
                    shard,
                    primaryWrites[shard],
                    primaryReads[shard]
            );

            for (Replica replica : replicas.get(shard)) {
                System.out.println("  " + replica.toMap());
            }
        }
    }

    public static void main(String[] args) {
        try {
            DatabaseScalingSimulator database =
                    new DatabaseScalingSimulator(4);

            database.addReplica("replica_0_a", 0, 15, true, 100);
            database.addReplica("replica_0_b", 0, 35, true, 100);
            database.addReplica("replica_1_a", 1, 20, true, 100);
            database.addReplica("replica_2_a", 2, 250, true, 100);
            database.addReplica("replica_3_a", 3, 10, true, 100);
            database.addReplica("replica_1_b", 1, 500, false, 100);

            Instant now = Instant.now();

            String[][] samples = {
                    {"order_001", "tenant_001", "1500"},
                    {"order_002", "tenant_002", "2500"},
                    {"order_003", "tenant_003", "3500"},
                    {"order_004", "tenant_004", "4500"},
                    {"order_005", "tenant_001", "1800"}
            };

            for (String[] sample : samples) {
                Map<String, Object> payload = Map.of(
                        "amount",
                        Integer.parseInt(sample[2])
                );

                DatabaseRecord record = database.write(
                        sample[0],
                        sample[1],
                        now,
                        payload
                );

                System.out.printf(
                        "WRITE %s: shard=%d, partition=%s%n",
                        record.recordId,
                        record.shardId,
                        record.partition
                );
            }

            System.out.println("\nREAD ROUTING");

            for (String tenant : List.of(
                    "tenant_001",
                    "tenant_002",
                    "tenant_003",
                    "tenant_004"
            )) {
                System.out.println(
                        tenant + " | " + database.routeRead(tenant)
                );
            }

            System.out.println("\nPARTITION QUERY");

            String partition = getPartition(now);

            for (DatabaseRecord record :
                    database.getPartitionRecords(partition)) {
                System.out.println(
                        record.recordId + " | "
                                + record.tenantId + " | "
                                + record.payload
                );
            }

            database.printStatistics();

            System.out.println("\nSIMULATION COMPLETED");

        } catch (RuntimeException exception) {
            System.err.println("ERROR: " + exception.getMessage());
            System.exit(1);
        }
    }
}
