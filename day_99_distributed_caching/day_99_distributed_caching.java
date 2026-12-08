
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

public class DistributedCacheEnterprise {

    enum ConsistencyMode {
        EVENTUAL,
        STRONG
    }

    enum NodeState {
        AVAILABLE,
        UNAVAILABLE
    }

    record CacheEntry(
        String value,
        long version,
        Instant expiresAt
    ) {
        CacheEntry {
            Objects.requireNonNull(value);
            Objects.requireNonNull(expiresAt);

            if (version < 1) {
                throw new IllegalArgumentException("Invalid version");
            }
        }

        boolean isExpired(Instant now) {
            return !expiresAt.isAfter(now);
        }
    }

    record InvalidationEvent(
        String key,
        long version,
        Instant timestamp,
        List<String> failedNodes
    ) {
        InvalidationEvent {
            failedNodes = List.copyOf(failedNodes);
        }
    }

    static class CacheException extends RuntimeException {
        CacheException(String message) {
            super(message);
        }
    }

    static class NodeUnavailableException extends CacheException {
        NodeUnavailableException(String message) {
            super(message);
        }
    }

    static class ConsistencyException extends CacheException {
        ConsistencyException(String message) {
            super(message);
        }
    }

    static final class CacheNode {
        private final String id;
        private final int capacity;

        private final Map<String, CacheEntry> entries =
            Collections.synchronizedMap(
                new java.util.LinkedHashMap<>(
                    16, 0.75f, true
                ) {
                    @Override
                    protected boolean removeEldestEntry(
                        Map.Entry<String, CacheEntry> eldest
                    ) {
                        return size() > CacheNode.this.capacity;
                    }
                }
            );

        private volatile NodeState state = NodeState.AVAILABLE;
        private final AtomicLong hits = new AtomicLong();
        private final AtomicLong misses = new AtomicLong();

        CacheNode(String id, int capacity) {
            if (id == null || id.isBlank() || capacity < 1) {
                throw new IllegalArgumentException(
                    "Invalid cache node configuration"
                );
            }

            this.id = id;
            this.capacity = capacity;
        }

        String id() {
            return id;
        }

        void setState(NodeState state) {
            this.state = Objects.requireNonNull(state);
        }

        NodeState state() {
            return state;
        }

        private void ensureAvailable() {
            if (state != NodeState.AVAILABLE) {
                throw new NodeUnavailableException(
                    id + " is unavailable"
                );
            }
        }

        Optional<CacheEntry> get(String key) {
            ensureAvailable();

            synchronized (entries) {
                CacheEntry entry = entries.get(key);

                if (entry == null ||
                    entry.isExpired(Instant.now())) {
                    entries.remove(key);
                    misses.incrementAndGet();
                    return Optional.empty();
                }

                hits.incrementAndGet();
                return Optional.of(entry);
            }
        }

        void put(String key, CacheEntry entry) {
            ensureAvailable();

            synchronized (entries) {
                CacheEntry existing = entries.get(key);

                if (existing != null &&
                    existing.version() > entry.version()) {
                    return;
                }

                entries.put(key, entry);
            }
        }

        void invalidate(String key, long version) {
            ensureAvailable();

            synchronized (entries) {
                CacheEntry existing = entries.get(key);

                if (existing != null &&
                    existing.version() <= version) {
                    entries.remove(key);
                }
            }
        }

        void clear() {
            synchronized (entries) {
                entries.clear();
            }
        }

        String statistics() {
            return id +
                " entries=" + entries.size() +
                " hits=" + hits.get() +
                " misses=" + misses.get() +
                " state=" + state;
        }
    }

    static final class ConsistentHashRing {
        private final TreeMap<Long, String> ring =
            new TreeMap<>();

        private final int replicas;

        ConsistentHashRing(int replicas) {
            if (replicas < 1) {
                throw new IllegalArgumentException(
                    "Invalid replica count"
                );
            }

            this.replicas = replicas;
        }

        private long hash(String input) {
            try {
                byte[] digest = MessageDigest
                    .getInstance("SHA-256")
                    .digest(input.getBytes(StandardCharsets.UTF_8));

                long result = 0;

                for (int i = 0; i < 8; i++) {
                    result = (result << 8) |
                        (digest[i] & 0xffL);
                }

                return result;
            } catch (NoSuchAlgorithmException error) {
                throw new IllegalStateException(error);
            }
        }

        void add(String id) {
            for (int i = 0; i < replicas; i++) {
                ring.put(hash(id + ":" + i), id);
            }
        }

        void remove(String id) {
            ring.entrySet().removeIf(
                entry -> entry.getValue().equals(id)
            );
        }

        String locate(String key) {
            if (ring.isEmpty()) {
                throw new CacheException("Empty cache cluster");
            }

            Map.Entry<Long, String> entry =
                ring.ceilingEntry(hash(key));

            return entry == null
                ? ring.firstEntry().getValue()
                : entry.getValue();
        }
    }

    static final class Repository {
        private final ConcurrentHashMap<String, String> records =
            new ConcurrentHashMap<>();

        private final ConcurrentHashMap<String, AtomicLong> versions =
            new ConcurrentHashMap<>();

        void seed(String key, String value) {
            validateKey(key);
            records.put(key, value);
            versions.putIfAbsent(key, new AtomicLong(1));
        }

        String find(String key) {
            String value = records.get(key);

            if (value == null) {
                throw new CacheException(
                    "Record does not exist: " + key
                );
            }

            return value;
        }

        long version(String key) {
            AtomicLong version = versions.get(key);

            return version == null ? 0 : version.get();
        }

        long update(String key, String value) {
            validateKey(key);

            records.put(key, value);

            return versions.computeIfAbsent(
                key, ignored -> new AtomicLong(0)
            ).incrementAndGet();
        }

        void delete(String key) {
            records.remove(key);

            versions.computeIfAbsent(
                key, ignored -> new AtomicLong(0)
            ).incrementAndGet();
        }

        boolean exists(String key) {
            return records.containsKey(key);
        }
    }

    static final class DistributedCacheService {
        private final Map<String, CacheNode> nodes =
            new ConcurrentHashMap<>();

        private final ConsistentHashRing ring =
            new ConsistentHashRing(64);

        private final Repository repository;
        private final Duration ttl;
        private final ConsistencyMode consistency;

        private final List<InvalidationEvent> eventLog =
            Collections.synchronizedList(new ArrayList<>());

        DistributedCacheService(
            Repository repository,
            Duration ttl,
            ConsistencyMode consistency
        ) {
            this.repository = Objects.requireNonNull(repository);
            this.ttl = Objects.requireNonNull(ttl);
            this.consistency = Objects.requireNonNull(consistency);

            if (ttl.isZero() || ttl.isNegative()) {
                throw new IllegalArgumentException("Invalid TTL");
            }

            addNode("cache-1", 1000);
            addNode("cache-2", 1000);
            addNode("cache-3", 1000);
        }

        synchronized void addNode(String id, int capacity) {
            if (nodes.containsKey(id)) {
                throw new CacheException("Duplicate node");
            }

            CacheNode node = new CacheNode(id, capacity);
            nodes.put(id, node);
            ring.add(id);
        }

        synchronized void removeNode(String id) {
            if (nodes.size() <= 1) {
                throw new CacheException(
                    "Cannot remove the final node"
                );
            }

            if (nodes.remove(id) == null) {
                throw new CacheException("Unknown node");
            }

            ring.remove(id);
        }

        String get(String key) {
            validateKey(key);

            CacheNode node = nodes.get(ring.locate(key));
            long currentVersion = repository.version(key);

            try {
                Optional<CacheEntry> entry = node.get(key);

                if (entry.isPresent() &&
                    entry.get().version() == currentVersion) {
                    return entry.get().value();
                }
            } catch (NodeUnavailableException error) {
                System.err.println(error.getMessage());
            }

            String value = repository.find(key);

            try {
                node.put(
                    key,
                    new CacheEntry(
                        value,
                        currentVersion,
                        Instant.now().plus(ttl)
                    )
                );
            } catch (NodeUnavailableException error) {
                System.err.println(
                    "Cache population skipped: " + error.getMessage()
                );
            }

            return value;
        }

        synchronized long update(String key, String value) {
            validateKey(key);
            Objects.requireNonNull(value);

            long version = repository.update(key, value);
            List<String> failures = new ArrayList<>();

            for (CacheNode node : nodes.values()) {
                try {
                    node.invalidate(key, version);
                } catch (NodeUnavailableException error) {
                    failures.add(node.id());
                }
            }

            eventLog.add(
                new InvalidationEvent(
                    key,
                    version,
                    Instant.now(),
                    failures
                )
            );

            if (!failures.isEmpty() &&
                consistency == ConsistencyMode.STRONG) {
                throw new ConsistencyException(
                    "Invalidation incomplete: " + failures
                );
            }

            return version;
        }

        synchronized void delete(String key) {
            validateKey(key);

            repository.delete(key);
            long version = repository.version(key);
            List<String> failures = new ArrayList<>();

            for (CacheNode node : nodes.values()) {
                try {
                    node.invalidate(key, version);
                } catch (NodeUnavailableException error) {
                    failures.add(node.id());
                }
            }

            eventLog.add(
                new InvalidationEvent(
                    key,
                    version,
                    Instant.now(),
                    failures
                )
            );

            if (!failures.isEmpty() &&
                consistency == ConsistencyMode.STRONG) {
                throw new ConsistencyException(
                    "Delete invalidation incomplete"
                );
            }
        }

        synchronized void recover(String id) {
            CacheNode node = nodes.get(id);

            if (node == null) {
                throw new CacheException("Unknown node");
            }

            node.clear();
            node.setState(NodeState.AVAILABLE);
        }

        void setNodeState(String id, NodeState state) {
            CacheNode node = nodes.get(id);

            if (node == null) {
                throw new CacheException("Unknown node");
            }

            node.setState(state);
        }

        void report() {
            System.out.println("\nCache cluster report");

            nodes.values().forEach(
                node -> System.out.println(node.statistics())
            );

            System.out.println(
                "Invalidation events: " + eventLog.size()
            );
        }
    }

    private static void validateKey(String key) {
        if (key == null || key.isBlank() || key.length() > 250) {
            throw new IllegalArgumentException("Invalid cache key");
        }
    }

    public static void main(String[] args) {
        Repository repository = new Repository();

        repository.seed("account:1001", "balance=5000");
        repository.seed("account:1002", "balance=9000");

        DistributedCacheService cache =
            new DistributedCacheService(
                repository,
                Duration.ofSeconds(30),
                ConsistencyMode.EVENTUAL
            );

        System.out.println(cache.get("account:1001"));

        cache.update("account:1001", "balance=7500");

        System.out.println(cache.get("account:1001"));

        String owner = cache.ring.locate("account:1002");

        cache.setNodeState(owner, NodeState.UNAVAILABLE);

        System.out.println(cache.get("account:1002"));

        cache.recover(owner);

        cache.delete("account:1002");

        try {
            cache.get("account:1002");
        } catch (CacheException error) {
            System.out.println("Expected failure: " + error.getMessage());
        }

        cache.report();

        System.out.println(
            "Enterprise distributed cache demonstration completed."
        );
    }
}
