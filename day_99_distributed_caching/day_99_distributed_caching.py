
import hashlib
import json
import logging
import threading
import time
import uuid
from collections import OrderedDict
from dataclasses import dataclass
from enum import Enum
from typing import Any, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("distributed-cache")


class CacheError(Exception):
    pass


class CacheUnavailable(CacheError):
    pass


class ConsistencyMode(Enum):
    EVENTUAL = "eventual"
    STRONG = "strong"


@dataclass
class CacheEntry:
    value: Any
    version: int
    expires_at: float
    created_at: float


class CacheNode:
    def __init__(self, node_id: str, max_entries: int = 1000):
        if not node_id or max_entries <= 0:
            raise ValueError("Invalid node configuration")

        self.node_id = node_id
        self.max_entries = max_entries
        self.entries: OrderedDict[str, CacheEntry] = OrderedDict()
        self.available = True
        self.lock = threading.RLock()
        self.hits = 0
        self.misses = 0
        self.evictions = 0

    def get(self, key: str) -> Optional[CacheEntry]:
        with self.lock:
            self._check_available()
            entry = self.entries.get(key)

            if entry is None:
                self.misses += 1
                return None

            if entry.expires_at <= time.monotonic():
                del self.entries[key]
                self.misses += 1
                return None

            self.entries.move_to_end(key)
            self.hits += 1
            return entry

    def set(self, key: str, entry: CacheEntry):
        with self.lock:
            self._check_available()

            existing = self.entries.get(key)

            if existing and existing.version > entry.version:
                return

            self.entries[key] = entry
            self.entries.move_to_end(key)

            while len(self.entries) > self.max_entries:
                self.entries.popitem(last=False)
                self.evictions += 1

    def invalidate(self, key: str, version: Optional[int] = None):
        with self.lock:
            self._check_available()
            existing = self.entries.get(key)

            if existing is None:
                return

            if version is None or existing.version <= version:
                del self.entries[key]

    def _check_available(self):
        if not self.available:
            raise CacheUnavailable(
                f"Cache node {self.node_id} is unavailable"
            )

    def statistics(self):
        with self.lock:
            return {
                "node": self.node_id,
                "entries": len(self.entries),
                "hits": self.hits,
                "misses": self.misses,
                "evictions": self.evictions,
                "available": self.available
            }


class ConsistentHashRing:
    def __init__(self, replicas: int = 64):
        if replicas <= 0:
            raise ValueError("Replicas must be positive")

        self.replicas = replicas
        self.ring = {}
        self.sorted_positions = []

    @staticmethod
    def hash_value(value: str) -> int:
        digest = hashlib.sha256(value.encode()).digest()
        return int.from_bytes(digest[:8], "big")

    def add_node(self, node_id: str):
        for replica in range(self.replicas):
            position = self.hash_value(f"{node_id}:{replica}")
            self.ring[position] = node_id

        self.sorted_positions = sorted(self.ring)

    def remove_node(self, node_id: str):
        self.ring = {
            position: owner
            for position, owner in self.ring.items()
            if owner != node_id
        }
        self.sorted_positions = sorted(self.ring)

    def locate(self, key: str) -> str:
        if not self.sorted_positions:
            raise CacheUnavailable("No cache nodes registered")

        position = self.hash_value(key)
        low, high = 0, len(self.sorted_positions)

        while low < high:
            middle = (low + high) // 2

            if self.sorted_positions[middle] < position:
                low = middle + 1
            else:
                high = middle

        index = low % len(self.sorted_positions)
        return self.ring[self.sorted_positions[index]]


class DistributedCache:
    def __init__(
        self,
        node_count: int = 3,
        ttl_seconds: int = 30,
        max_entries: int = 1000,
        consistency: ConsistencyMode = ConsistencyMode.EVENTUAL
    ):
        if node_count < 1 or ttl_seconds <= 0:
            raise ValueError("Invalid cache configuration")

        self.nodes = {}
        self.ring = ConsistentHashRing()
        self.ttl_seconds = ttl_seconds
        self.consistency = consistency
        self.versions = {}
        self.database = {}
        self.lock = threading.RLock()
        self.invalidation_log = []

        for index in range(node_count):
            node_id = f"node-{index + 1}"
            node = CacheNode(node_id, max_entries)
            self.nodes[node_id] = node
            self.ring.add_node(node_id)

    def register_database_record(self, key: str, value: Any):
        with self.lock:
            self.database[key] = value
            self.versions.setdefault(key, 1)

    def get(self, key: str) -> Any:
        if not isinstance(key, str) or not key:
            raise ValueError("Cache key must be a nonempty string")

        with self.lock:
            owner = self.ring.locate(key)
            node = self.nodes[owner]

            try:
                entry = node.get(key)

                if entry is not None:
                    if entry.version == self.versions.get(key, 0):
                        return entry.value

                    node.invalidate(key)

            except CacheUnavailable:
                logger.warning("Cache read failed for %s", key)

            if key not in self.database:
                raise KeyError(f"Record not found: {key}")

            value = self.database[key]
            version = self.versions[key]

            new_entry = CacheEntry(
                value=value,
                version=version,
                expires_at=time.monotonic() + self.ttl_seconds,
                created_at=time.time()
            )

            try:
                node.set(key, new_entry)
            except CacheUnavailable:
                logger.warning("Unable to populate cache for %s", key)

            return value

    def put(self, key: str, value: Any):
        if not isinstance(key, str) or not key:
            raise ValueError("Invalid cache key")

        with self.lock:
            version = self.versions.get(key, 0) + 1

            # Database write occurs before cache invalidation.
            self.database[key] = value
            self.versions[key] = version

            self._invalidate_replicas(key, version)

            if self.consistency == ConsistencyMode.STRONG:
                for node in self.nodes.values():
                    if not node.available:
                        raise CacheUnavailable(
                            "Strong invalidation could not reach every node"
                        )

            return version

    def _invalidate_replicas(self, key: str, version: int):
        failures = []

        for node in self.nodes.values():
            try:
                node.invalidate(key, version)
            except CacheUnavailable:
                failures.append(node.node_id)

        event = {
            "event_id": str(uuid.uuid4()),
            "key": key,
            "version": version,
            "failed_nodes": failures,
            "timestamp": time.time()
        }

        self.invalidation_log.append(event)

        if failures:
            logger.warning("Invalidation failures: %s", failures)

    def delete(self, key: str):
        with self.lock:
            if key not in self.database:
                return False

            del self.database[key]
            version = self.versions.get(key, 0) + 1
            self.versions[key] = version
            self._invalidate_replicas(key, version)
            return True

    def add_node(self, node_id: str):
        with self.lock:
            if node_id in self.nodes:
                raise ValueError("Node already exists")

            node = CacheNode(node_id)
            self.nodes[node_id] = node
            self.ring.add_node(node_id)

    def remove_node(self, node_id: str):
        with self.lock:
            if node_id not in self.nodes:
                raise KeyError(node_id)

            if len(self.nodes) == 1:
                raise ValueError("Cannot remove the last node")

            del self.nodes[node_id]
            self.ring.remove_node(node_id)

    def statistics(self):
        return {
            node_id: node.statistics()
            for node_id, node in self.nodes.items()
        }

    def health(self):
        return {
            "cluster_size": len(self.nodes),
            "healthy_nodes": sum(
                node.available for node in self.nodes.values()
            ),
            "consistency": self.consistency.value,
            "invalidation_events": len(self.invalidation_log)
        }


def run_tests():
    cache = DistributedCache(
        node_count=3,
        ttl_seconds=10,
        consistency=ConsistencyMode.EVENTUAL
    )

    cache.register_database_record(
        "product:101",
        {"name": "Laptop", "price": 75000}
    )

    assert cache.get("product:101")["price"] == 75000

    version = cache.put(
        "product:101",
        {"name": "Laptop", "price": 70000}
    )

    assert version == 2
    assert cache.get("product:101")["price"] == 70000

    assert cache.delete("product:101")
    try:
        cache.get("product:101")
        raise AssertionError("Deleted record should not exist")
    except KeyError:
        pass

    cache.register_database_record("product:102", {"price": 1000})
    node_id = cache.ring.locate("product:102")
    cache.nodes[node_id].available = False

    assert cache.get("product:102")["price"] == 1000

    cache.nodes[node_id].available = True

    cache.add_node("node-4")
    assert len(cache.nodes) == 4

    cache.remove_node("node-4")
    assert len(cache.nodes) == 3

    print("All distributed cache tests passed.")
    print(json.dumps(cache.health(), indent=2))
    print(json.dumps(cache.statistics(), indent=2))


if __name__ == "__main__":
    run_tests()
