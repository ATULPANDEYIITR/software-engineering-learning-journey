#!/usr/bin/env python3
"""
Scalability Architecture Simulator
Features:
- Stateless request routing
- Deterministic hash-based sharding
- Three-way data replication
- Quorum-based reads and writes
- Replica failure and recovery
- Version-based conflict resolution

Python 3.9+
"""

from __future__ import annotations

import sys
from dataclasses import dataclass
from typing import Dict, Optional, Tuple

SHARD_COUNT = 4
REPLICATION_FACTOR = 3
QUORUM = REPLICATION_FACTOR // 2 + 1


def fnv1a_64(value: str) -> int:
    """Calculate deterministic FNV-1a 64-bit hash."""
    result = 14695981039346656037

    for byte in value.encode("utf-8"):
        result ^= byte
        result = (result * 1099511628211) & 0xFFFFFFFFFFFFFFFF

    return result


def route_shard(key: str) -> int:
    if not key:
        raise ValueError("Key cannot be empty.")
    return fnv1a_64(key) % SHARD_COUNT


@dataclass
class Record:
    value: Optional[str]
    version: int
    deleted: bool = False


class Replica:
    def __init__(self, shard_id: int, replica_id: int):
        self.shard_id = shard_id
        self.replica_id = replica_id
        self.node_id = f"shard-{shard_id}-replica-{replica_id}"
        self.healthy = True
        self.records: Dict[str, Record] = {}

    def get(self, key: str) -> Optional[Record]:
        return self.records.get(key)

    def put(self, key: str, record: Record) -> None:
        current = self.records.get(key)

        if current is None or record.version >= current.version:
            self.records[key] = record


class Shard:
    def __init__(self, shard_id: int):
        self.shard_id = shard_id
        self.replicas = [
            Replica(shard_id, replica_id)
            for replica_id in range(REPLICATION_FACTOR)
        ]

    def healthy_replicas(self):
        return [replica for replica in self.replicas if replica.healthy]

    def get_record(self, key: str) -> Optional[Record]:
        healthy = self.healthy_replicas()

        if len(healthy) < QUORUM:
            raise RuntimeError("Read quorum unavailable.")

        records = [
            replica.get(key)
            for replica in healthy
            if replica.get(key) is not None
        ]

        if not records:
            return None

        return max(records, key=lambda record: record.version)

    def write_record(self, key: str, value: Optional[str],
                     deleted: bool) -> int:
        healthy = self.healthy_replicas()

        if len(healthy) < QUORUM:
            raise RuntimeError("Write quorum unavailable.")

        current = self.get_record(key)
        next_version = current.version + 1 if current else 1

        record = Record(
            value=value,
            version=next_version,
            deleted=deleted
        )

        # Apply the same version to every currently healthy replica.
        for replica in healthy:
            replica.put(key, record)

        if len(healthy) < QUORUM:
            raise RuntimeError("Replication quorum failed.")

        return next_version

    def set_replica_health(self, replica_id: int, healthy: bool) -> None:
        if not 0 <= replica_id < REPLICATION_FACTOR:
            raise ValueError("Invalid replica ID.")

        self.replicas[replica_id].healthy = healthy


class StatelessService:
    """
    Stateless request handler.

    No client session or request-specific state is retained.
    Every request independently determines its destination shard.
    """

    def __init__(self):
        self.shards = [
            Shard(shard_id)
            for shard_id in range(SHARD_COUNT)
        ]

    def put(self, key: str, value: str) -> str:
        if not key or len(key) > 256:
            raise ValueError("Key must contain 1-256 characters.")

        if len(value) > 10000:
            raise ValueError("Value exceeds 10000 characters.")

        shard_id = route_shard(key)
        version = self.shards[shard_id].write_record(
            key, value, deleted=False
        )

        return (
            f"STORED shard={shard_id} "
            f"version={version}"
        )

    def get(self, key: str) -> str:
        if not key:
            raise ValueError("Key cannot be empty.")

        shard_id = route_shard(key)
        record = self.shards[shard_id].get_record(key)

        if record is None or record.deleted:
            return "NOT_FOUND"

        return (
            f"VALUE {record.value} "
            f"version={record.version} "
            f"shard={shard_id}"
        )

    def delete(self, key: str) -> str:
        if not key:
            raise ValueError("Key cannot be empty.")

        shard_id = route_shard(key)
        existing = self.shards[shard_id].get_record(key)

        if existing is None or existing.deleted:
            return "NOT_FOUND"

        version = self.shards[shard_id].write_record(
            key, None, deleted=True
        )

        return f"DELETED version={version} shard={shard_id}"

    def fail(self, shard_id: int, replica_id: int) -> str:
        self.shards[shard_id].set_replica_health(
            replica_id, False
        )
        return "REPLICA_OFFLINE"

    def recover(self, shard_id: int, replica_id: int) -> str:
        self.shards[shard_id].set_replica_health(
            replica_id, True
        )
        return "REPLICA_ONLINE"

    def status(self) -> str:
        lines = []

        for shard in self.shards:
            healthy = len(shard.healthy_replicas())

            lines.append(
                f"SHARD {shard.shard_id}: "
                f"{healthy}/{REPLICATION_FACTOR} replicas healthy"
            )

        return "\n".join(lines)

    def execute(self, line: str) -> str:
        parts = line.strip().split(maxsplit=2)

        if not parts:
            return ""

        command = parts[0].upper()

        try:
            if command == "PUT":
                if len(parts) != 3:
                    raise ValueError("Usage: PUT key value")
                return self.put(parts[1], parts[2])

            if command == "GET":
                if len(parts) != 2:
                    raise ValueError("Usage: GET key")
                return self.get(parts[1])

            if command == "DELETE":
                if len(parts) != 2:
                    raise ValueError("Usage: DELETE key")
                return self.delete(parts[1])

            if command in ("FAIL", "RECOVER"):
                if len(parts) != 3:
                    raise ValueError(
                        f"Usage: {command} shard_id replica_id"
                    )

                shard_id = int(parts[1])
                replica_id = int(parts[2])

                if not 0 <= shard_id < SHARD_COUNT:
                    raise ValueError("Invalid shard ID.")

                if not 0 <= replica_id < REPLICATION_FACTOR:
                    raise ValueError("Invalid replica ID.")

                if command == "FAIL":
                    return self.fail(shard_id, replica_id)

                return self.recover(shard_id, replica_id)

            if command == "STATUS":
                return self.status()

            if command == "EXIT":
                return "EXIT"

            return "ERROR: Unknown command."

        except (ValueError, RuntimeError) as error:
            return f"ERROR: {error}"


def main() -> None:
    service = StatelessService()

    print("Distributed Key-Value Cluster")
    print("Commands: PUT, GET, DELETE, FAIL, RECOVER, STATUS, EXIT")

    for line in sys.stdin:
        result = service.execute(line)

        if result == "EXIT":
            break

        if result:
            print(result)


if __name__ == "__main__":
    main()
