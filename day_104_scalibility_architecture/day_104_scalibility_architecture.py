#!/usr/bin/env python3
"""
Database Scaling Simulator
Demonstrates:
1. Read replica routing with lag and health checks.
2. Time-based partitioning.
3. Consistent tenant-to-shard assignment using FNV-1a.
4. Primary fallback when no replica is eligible.
5. Input validation and operational statistics.

Compatible with Python 3.10+.
"""

from __future__ import annotations

import hashlib
import json
import logging
import re
from collections import defaultdict
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("database_scaling")


@dataclass
class Replica:
    replica_id: str
    shard_id: int
    healthy: bool = True
    lag_ms: int = 0
    max_allowed_lag_ms: int = 100
    reads_served: int = 0


@dataclass
class DatabaseRecord:
    record_id: str
    tenant_id: str
    event_time: datetime
    payload: dict
    shard_id: int
    partition_name: str


class DatabaseScalingSimulator:
    def __init__(self, shard_count: int = 4):
        if not isinstance(shard_count, int) or isinstance(shard_count, bool):
            raise TypeError("Shard count must be an integer.")

        if not 1 <= shard_count <= 1024:
            raise ValueError("Shard count must be between 1 and 1024.")

        self.shard_count = shard_count
        self.records: dict[str, DatabaseRecord] = {}
        self.partitions: dict[str, list[str]] = defaultdict(list)
        self.replicas: dict[int, list[Replica]] = defaultdict(list)
        self.replica_cursors: dict[int, int] = defaultdict(int)
        self.primary_reads = defaultdict(int)
        self.primary_writes = defaultdict(int)

    @staticmethod
    def _validate_identifier(value: str, field: str) -> str:
        if not isinstance(value, str):
            raise TypeError(f"{field} must be a string.")

        value = value.strip()

        if not value or len(value) > 128:
            raise ValueError(f"{field} must contain 1-128 characters.")

        if not re.fullmatch(r"[A-Za-z0-9_-]+", value):
            raise ValueError(f"{field} contains invalid characters.")

        return value

    @staticmethod
    def _stable_hash(value: str) -> int:
        """Calculate a deterministic 64-bit FNV-1a hash."""
        result = 14695981039346656037

        for byte in value.encode("utf-8"):
            result ^= byte
            result = (result * 1099511628211) & 0xFFFFFFFFFFFFFFFF

        return result

    def get_shard(self, tenant_id: str) -> int:
        tenant_id = self._validate_identifier(tenant_id, "Tenant ID")
        return self._stable_hash(tenant_id) % self.shard_count

    @staticmethod
    def get_partition(event_time: datetime) -> str:
        if not isinstance(event_time, datetime):
            raise TypeError("Event time must be a datetime object.")

        if event_time.tzinfo is None:
            raise ValueError("Event time must include a timezone.")

        return f"events_{event_time.year:04d}_{event_time.month:02d}"

    def add_replica(
        self,
        replica_id: str,
        shard_id: int,
        lag_ms: int = 0,
        healthy: bool = True,
        max_allowed_lag_ms: int = 100
    ) -> None:
        replica_id = self._validate_identifier(replica_id, "Replica ID")

        if not isinstance(shard_id, int) or isinstance(shard_id, bool):
            raise TypeError("Shard ID must be an integer.")

        if not 0 <= shard_id < self.shard_count:
            raise ValueError("Invalid shard ID.")

        if not isinstance(lag_ms, int) or isinstance(lag_ms, bool):
            raise TypeError("Replication lag must be an integer.")

        if not isinstance(max_allowed_lag_ms, int):
            raise TypeError("Maximum lag must be an integer.")

        if lag_ms < 0 or max_allowed_lag_ms < 0:
            raise ValueError("Replication lag cannot be negative.")

        if not isinstance(healthy, bool):
            raise TypeError("Health status must be boolean.")

        if any(
            r.replica_id == replica_id
            for replicas in self.replicas.values()
            for r in replicas
        ):
            raise ValueError("Replica ID already exists.")

        self.replicas[shard_id].append(
            Replica(
                replica_id=replica_id,
                shard_id=shard_id,
                healthy=healthy,
                lag_ms=lag_ms,
                max_allowed_lag_ms=max_allowed_lag_ms
            )
        )

    def update_replica(
        self,
        replica_id: str,
        healthy: Optional[bool] = None,
        lag_ms: Optional[int] = None
    ) -> None:
        replica_id = self._validate_identifier(replica_id, "Replica ID")

        for replicas in self.replicas.values():
            for replica in replicas:
                if replica.replica_id == replica_id:
                    if healthy is not None:
                        if not isinstance(healthy, bool):
                            raise TypeError("Health must be boolean.")
                        replica.healthy = healthy

                    if lag_ms is not None:
                        if not isinstance(lag_ms, int) or isinstance(lag_ms, bool):
                            raise TypeError("Lag must be an integer.")
                        if lag_ms < 0:
                            raise ValueError("Lag cannot be negative.")
                        replica.lag_ms = lag_ms

                    return

        raise KeyError(f"Replica not found: {replica_id}")

    def write(
        self,
        record_id: str,
        tenant_id: str,
        event_time: datetime,
        payload: dict
    ) -> DatabaseRecord:
        record_id = self._validate_identifier(record_id, "Record ID")
        tenant_id = self._validate_identifier(tenant_id, "Tenant ID")

        if record_id in self.records:
            raise ValueError("Duplicate record ID.")

        if not isinstance(payload, dict):
            raise TypeError("Payload must be a dictionary.")

        # Ensure the payload can be serialized safely.
        json.dumps(payload, allow_nan=False)

        shard_id = self.get_shard(tenant_id)
        partition = self.get_partition(event_time)

        record = DatabaseRecord(
            record_id=record_id,
            tenant_id=tenant_id,
            event_time=event_time,
            payload=payload.copy(),
            shard_id=shard_id,
            partition_name=partition
        )

        self.records[record_id] = record
        self.partitions[partition].append(record_id)
        self.primary_writes[shard_id] += 1

        return record

    def route_read(self, tenant_id: str) -> dict:
        shard_id = self.get_shard(tenant_id)
        replicas = self.replicas[shard_id]

        if replicas:
            start = self.replica_cursors[shard_id] % len(replicas)

            # Round-robin among healthy replicas within the lag threshold.
            for offset in range(len(replicas)):
                index = (start + offset) % len(replicas)
                replica = replicas[index]

                if (
                    replica.healthy
                    and replica.lag_ms <= replica.max_allowed_lag_ms
                ):
                    replica.reads_served += 1
                    self.replica_cursors[shard_id] = (index + 1) % len(replicas)

                    return {
                        "source": "replica",
                        "replica_id": replica.replica_id,
                        "shard_id": shard_id,
                        "replication_lag_ms": replica.lag_ms
                    }

        self.primary_reads[shard_id] += 1

        return {
            "source": "primary",
            "replica_id": None,
            "shard_id": shard_id,
            "reason": "No healthy replica within the allowed lag."
        }

    def get_record(self, record_id: str) -> Optional[DatabaseRecord]:
        record_id = self._validate_identifier(record_id, "Record ID")
        return self.records.get(record_id)

    def get_partition_records(self, partition_name: str) -> list[DatabaseRecord]:
        partition_name = self._validate_identifier(
            partition_name, "Partition name"
        )

        return [
            self.records[record_id]
            for record_id in self.partitions.get(partition_name, [])
        ]

    def statistics(self) -> dict:
        return {
            "total_records": len(self.records),
            "shard_count": self.shard_count,
            "partition_count": len(self.partitions),
            "partitions": {
                name: len(record_ids)
                for name, record_ids in sorted(self.partitions.items())
            },
            "primary_writes": dict(self.primary_writes),
            "primary_reads": dict(self.primary_reads),
            "replicas": {
                shard_id: [asdict(replica) for replica in replicas]
                for shard_id, replicas in sorted(self.replicas.items())
            }
        }


def main() -> None:
    simulator = DatabaseScalingSimulator(shard_count=4)

    simulator.add_replica("replica_0_a", 0, lag_ms=15)
    simulator.add_replica("replica_0_b", 0, lag_ms=35)
    simulator.add_replica("replica_1_a", 1, lag_ms=20)
    simulator.add_replica("replica_2_a", 2, lag_ms=250)
    simulator.add_replica("replica_3_a", 3, lag_ms=10)

    simulator.add_replica("replica_1_b", 1, lag_ms=500, healthy=False)

    now = datetime.now(timezone.utc)

    samples = [
        ("order_001", "tenant_001", {"amount": 1500}),
        ("order_002", "tenant_002", {"amount": 2500}),
        ("order_003", "tenant_003", {"amount": 3500}),
        ("order_004", "tenant_004", {"amount": 4500}),
        ("order_005", "tenant_001", {"amount": 1800})
    ]

    for record_id, tenant_id, payload in samples:
        record = simulator.write(record_id, tenant_id, now, payload)

        print(
            f"WRITE {record.record_id}: "
            f"shard={record.shard_id}, "
            f"partition={record.partition_name}"
        )

    print("\nREAD ROUTING")

    for tenant_id in ["tenant_001", "tenant_002", "tenant_003", "tenant_004"]:
        print(
            tenant_id,
            json.dumps(simulator.route_read(tenant_id))
        )

    print("\nPARTITION QUERY")

    partition_name = simulator.get_partition(now)
    for record in simulator.get_partition_records(partition_name):
        print(record.record_id, record.tenant_id, record.payload)

    print("\nSTATISTICS")
    print(json.dumps(simulator.statistics(), indent=2))

    print("\nSIMULATION COMPLETED")


if __name__ == "__main__":
    main()
