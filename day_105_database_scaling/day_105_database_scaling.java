import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/*
 * Scalability Architecture Simulator
 *
 * Java 17 implementation:
 * - Stateless request processing
 * - Deterministic hash-based sharding
 * - Three-way data replication
 * - Quorum-based consistency
 * - Replica failure and recovery
 * - Version-based conflict resolution
 */

public class ScalabilityArchitecture {

    private static final int SHARD_COUNT = 4;
    private static final int REPLICATION_FACTOR = 3;
    private static final int QUORUM = 2;

    private record Record(
        String value,
        long version,
        boolean deleted
    ) {}

    private static long fnv1a64(String value) {
        long hash = 14695981039346656037L;

        for (byte b : value.getBytes(StandardCharsets.UTF_8)) {
            hash ^= Byte.toUnsignedLong(b);
            hash *= 1099511628211L;
        }

        return hash;
    }

    private static int routeShard(String key) {
        if (key == null || key.isEmpty()) {
            throw new IllegalArgumentException("Key cannot be empty.");
        }

        return (int) Long.remainderUnsigned(
            fnv1a64(key),
            SHARD_COUNT
        );
    }

    private static class Replica {
        private final int shardId;
        private final int replicaId;

        private boolean healthy = true;

        private final Map<String, Record> records = new HashMap<>();

        Replica(int shardId, int replicaId) {
            this.shardId = shardId;
            this.replicaId = replicaId;
        }

        Optional<Record> get(String key) {
            return Optional.ofNullable(records.get(key));
        }

        void put(String key, Record record) {
            Record current = records.get(key);

            if (current == null ||
                record.version() >= current.version()) {
                records.put(key, record);
            }
        }
    }

    private static class Shard {
        private final int shardId;
        private final List<Replica> replicas = new ArrayList<>();

        Shard(int shardId) {
            this.shardId = shardId;

            for (int i = 0; i < REPLICATION_FACTOR; i++) {
                replicas.add(new Replica(shardId, i));
            }
        }

        private List<Replica> healthyReplicas() {
            return replicas.stream()
                .filter(replica -> replica.healthy)
                .toList();
        }

        Optional<Record> getRecord(String key) {
            List<Replica> healthy = healthyReplicas();

            if (healthy.size() < QUORUM) {
                throw new IllegalStateException(
                    "Read quorum unavailable."
                );
            }

            return healthy.stream()
                .map(replica -> replica.get(key))
                .flatMap(Optional::stream)
                .max((first, second) ->
                    Long.compare(first.version(), second.version())
                );
        }

        long writeRecord(
            String key,
            String value,
            boolean deleted
        ) {
            List<Replica> healthy = healthyReplicas();

            if (healthy.size() < QUORUM) {
                throw new IllegalStateException(
                    "Write quorum unavailable."
                );
            }

            Optional<Record> current = getRecord(key);

            long version = current
                .map(record -> record.version() + 1)
                .orElse(1L);

            Record record = new Record(
                value,
                version,
                deleted
            );

            for (Replica replica : healthy) {
                replica.put(key, record);
            }

            return version;
        }

        void setReplicaHealth(int replicaId, boolean healthy) {
            if (replicaId < 0 || replicaId >= REPLICATION_FACTOR) {
                throw new IllegalArgumentException("Invalid replica ID.");
            }

            replicas.get(replicaId).healthy = healthy;
        }

        int healthyCount() {
            return healthyReplicas().size();
        }
    }

    private static class StatelessService {
        private final List<Shard> shards = new ArrayList<>();

        StatelessService() {
            for (int i = 0; i < SHARD_COUNT; i++) {
                shards.add(new Shard(i));
            }
        }

        private void validateKey(String key) {
            if (key == null || key.isEmpty() || key.length() > 256) {
                throw new IllegalArgumentException(
                    "Key must contain 1-256 characters."
                );
            }
        }

        String put(String key, String value) {
            validateKey(key);

            if (value == null || value.isEmpty() || value.length() > 10000) {
                throw new IllegalArgumentException(
                    "Value must contain 1-10000 characters."
                );
            }

            int shardId = routeShard(key);

            long version = shards.get(shardId).writeRecord(
                key,
                value,
                false
            );

            return "STORED shard=" + shardId +
                " version=" + version;
        }

        String get(String key) {
            validateKey(key);

            int shardId = routeShard(key);

            Optional<Record> record =
                shards.get(shardId).getRecord(key);

            if (record.isEmpty() || record.get().deleted()) {
                return "NOT_FOUND";
            }

            Record result = record.get();

            return "VALUE " + result.value() +
                " version=" + result.version() +
                " shard=" + shardId;
        }

        String delete(String key) {
            validateKey(key);

            int shardId = routeShard(key);
            Shard shard = shards.get(shardId);

            Optional<Record> existing = shard.getRecord(key);

            if (existing.isEmpty() || existing.get().deleted()) {
                return "NOT_FOUND";
            }

            long version = shard.writeRecord(key, null, true);

            return "DELETED version=" + version +
                " shard=" + shardId;
        }

        String setHealth(
            int shardId,
            int replicaId,
            boolean healthy
        ) {
            if (shardId < 0 || shardId >= SHARD_COUNT) {
                throw new IllegalArgumentException("Invalid shard ID.");
            }

            shards.get(shardId).setReplicaHealth(
                replicaId,
                healthy
            );

            return healthy ? "REPLICA_ONLINE" : "REPLICA_OFFLINE";
        }

        String status() {
            StringBuilder result = new StringBuilder();

            for (int i = 0; i < SHARD_COUNT; i++) {
                if (i > 0) {
                    result.append('\n');
                }

                result.append("SHARD ")
                    .append(i)
                    .append(": ")
                    .append(shards.get(i).healthyCount())
                    .append("/")
                    .append(REPLICATION_FACTOR)
                    .append(" replicas healthy");
            }

            return result.toString();
        }

        String execute(String line) {
            String input = line.trim();

            if (input.isEmpty()) {
                return "";
            }

            String[] parts = input.split("\\s+", 3);
            String command = parts[0].toUpperCase();

            try {
                switch (command) {
                    case "PUT":
                        if (parts.length != 3) {
                            throw new IllegalArgumentException(
                                "Usage: PUT key value"
                            );
                        }

                        return put(parts[1], parts[2]);

                    case "GET":
                    case "DELETE":
                        if (parts.length != 2) {
                            throw new IllegalArgumentException(
                                "Usage: " + command + " key"
                            );
                        }

                        return command.equals("GET")
                            ? get(parts[1])
                            : delete(parts[1]);

                    case "FAIL":
                    case "RECOVER":
                        if (parts.length != 3) {
                            throw new IllegalArgumentException(
                                "Usage: " + command +
                                " shard_id replica_id"
                            );
                        }

                        int shardId = Integer.parseInt(parts[1]);
                        int replicaId = Integer.parseInt(parts[2]);

                        return setHealth(
                            shardId,
                            replicaId,
                            command.equals("RECOVER")
                        );

                    case "STATUS":
                        if (parts.length != 1) {
                            throw new IllegalArgumentException(
                                "Usage: STATUS"
                            );
                        }

                        return status();

                    case "EXIT":
                        return "EXIT";

                    default:
                        return "ERROR: Unknown command.";
                }
            } catch (IllegalArgumentException |
                     IllegalStateException exception) {
                return "ERROR: " + exception.getMessage();
            }
        }
    }

    public static void main(String[] args) {
        StatelessService service = new StatelessService();

        System.out.println("Distributed Key-Value Cluster");
        System.out.println(
            "Commands: PUT, GET, DELETE, FAIL, RECOVER, STATUS, EXIT"
        );

        try (BufferedReader reader = new BufferedReader(
            new InputStreamReader(System.in, StandardCharsets.UTF_8)
        )) {
            String line;

            while ((line = reader.readLine()) != null) {
                String result = service.execute(line);

                if ("EXIT".equals(result)) {
                    break;
                }

                if (!result.isEmpty()) {
                    System.out.println(result);
                }
            }
        } catch (IOException exception) {
            System.err.println(
                "Input error: " + exception.getMessage()
            );
            System.exit(1);
        }
    }
}
