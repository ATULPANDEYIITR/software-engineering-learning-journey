#!/usr/bin/env python3
"""
Scalability Engineering: Vertical and Horizontal Scaling

Models:
- Vertical scaling (scale-up and scale-down)
- Horizontal scaling (scale-out and scale-in)
- CPU, memory, throughput and latency monitoring
- Capacity estimation and load distribution
- Autoscaling policies and cooldown periods
- Cost estimation and scaling limits
- Failure handling and workload simulation

Run: python scalability.py
"""

from __future__ import annotations

import json
import logging
import math
import statistics
from dataclasses import asdict, dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("scalability")


class ScalingType(Enum):
    VERTICAL = "vertical"
    HORIZONTAL = "horizontal"


class ScalingAction(Enum):
    SCALE_UP = "scale_up"
    SCALE_DOWN = "scale_down"
    SCALE_OUT = "scale_out"
    SCALE_IN = "scale_in"
    NO_CHANGE = "no_change"


@dataclass
class Machine:
    machine_id: str
    cpu_cores: int
    memory_gb: float
    monthly_cost: float
    active: bool = True
    requests_per_second: float = 0.0

    def __post_init__(self) -> None:
        if not self.machine_id.strip():
            raise ValueError("Machine ID cannot be empty")
        if self.cpu_cores < 1:
            raise ValueError("CPU cores must be positive")
        if self.memory_gb <= 0 or self.monthly_cost < 0:
            raise ValueError("Invalid memory or cost")

    @property
    def capacity(self) -> float:
        return self.cpu_cores * 100.0

    def utilization(self) -> float:
        return min(100.0, self.requests_per_second /
                   self.capacity * 100.0)


@dataclass
class Metrics:
    incoming_rps: float
    cpu_percent: float
    memory_percent: float
    latency_ms: float
    error_rate: float

    def validate(self) -> None:
        if self.incoming_rps < 0:
            raise ValueError("Incoming traffic cannot be negative")
        for value in (
            self.cpu_percent,
            self.memory_percent,
            self.error_rate
        ):
            if not 0 <= value <= 100:
                raise ValueError("Percentage must be between 0 and 100")
        if self.latency_ms < 0:
            raise ValueError("Latency cannot be negative")


@dataclass
class ScalingPolicy:
    cpu_upper: float = 75.0
    cpu_lower: float = 30.0
    memory_upper: float = 80.0
    latency_upper_ms: float = 250.0
    target_utilization: float = 60.0
    min_instances: int = 2
    max_instances: int = 10
    cooldown_seconds: int = 60
    max_vertical_cores: int = 32
    max_vertical_memory_gb: float = 128.0

    def validate(self) -> None:
        if not 0 < self.cpu_lower < self.cpu_upper <= 100:
            raise ValueError("Invalid CPU thresholds")
        if not 0 < self.target_utilization <= 100:
            raise ValueError("Invalid target utilization")
        if self.min_instances < 1:
            raise ValueError("Minimum instances must be positive")
        if self.max_instances < self.min_instances:
            raise ValueError("Maximum instances below minimum")
        if self.cooldown_seconds < 0:
            raise ValueError("Invalid cooldown")


@dataclass
class ScalingEvent:
    action: str
    reason: str
    previous_instances: int
    current_instances: int
    total_cpu_cores: int
    total_memory_gb: float
    estimated_monthly_cost: float


@dataclass
class Cluster:
    machines: list[Machine] = field(default_factory=list)
    events: list[ScalingEvent] = field(default_factory=list)
    last_scaling_time: int = -10**9
    next_machine_number: int = 1

    @property
    def active_machines(self) -> list[Machine]:
        return [m for m in self.machines if m.active]

    @property
    def total_capacity(self) -> float:
        return sum(m.capacity for m in self.active_machines)

    @property
    def total_cores(self) -> int:
        return sum(m.cpu_cores for m in self.active_machines)

    @property
    def total_memory(self) -> float:
        return sum(m.memory_gb for m in self.active_machines)

    @property
    def monthly_cost(self) -> float:
        return sum(m.monthly_cost for m in self.active_machines)

    def add_machine(
        self,
        cpu_cores: int = 4,
        memory_gb: float = 16,
        monthly_cost: float = 200
    ) -> Machine:
        machine = Machine(
            machine_id=f"node-{self.next_machine_number}",
            cpu_cores=cpu_cores,
            memory_gb=memory_gb,
            monthly_cost=monthly_cost
        )
        self.next_machine_number += 1
        self.machines.append(machine)
        return machine

    def remove_machine(self) -> Machine:
        candidates = sorted(
            self.active_machines,
            key=lambda m: (m.requests_per_second, m.machine_id)
        )
        if not candidates:
            raise RuntimeError("No active machine available")
        machine = candidates[0]
        machine.active = False
        machine.requests_per_second = 0
        return machine

    def distribute_load(self, incoming_rps: float) -> None:
        active = self.active_machines
        if not active:
            raise RuntimeError("Cluster has no active machines")

        # Weighted distribution according to available capacity.
        total = sum(m.capacity for m in active)
        for machine in active:
            machine.requests_per_second = (
                incoming_rps * machine.capacity / total
            )

    def record(self, action: ScalingAction, reason: str) -> None:
        self.events.append(ScalingEvent(
            action=action.value,
            reason=reason,
            previous_instances=0,
            current_instances=len(self.active_machines),
            total_cpu_cores=self.total_cores,
            total_memory_gb=round(self.total_memory, 2),
            estimated_monthly_cost=round(self.monthly_cost, 2)
        ))


class CapacityPlanner:
    """Estimates the number of machines required for a workload."""

    @staticmethod
    def required_instances(
        incoming_rps: float,
        instance_capacity: float,
        target_utilization: float
    ) -> int:
        if incoming_rps < 0 or instance_capacity <= 0:
            raise ValueError("Invalid capacity inputs")
        if not 0 < target_utilization <= 100:
            raise ValueError("Invalid utilization target")

        effective_capacity = (
            instance_capacity * target_utilization / 100
        )
        return max(
            1,
            math.ceil(incoming_rps / effective_capacity)
        )

    @staticmethod
    def estimate_latency(
        incoming_rps: float,
        capacity: float,
        baseline_ms: float = 40
    ) -> float:
        if capacity <= 0:
            raise ValueError("Capacity must be positive")
        utilization = incoming_rps / capacity
        if utilization >= 1:
            return float("inf")
        return baseline_ms / (1 - utilization)


class AutoScaler:
    def __init__(
        self,
        cluster: Cluster,
        policy: ScalingPolicy
    ) -> None:
        policy.validate()
        self.cluster = cluster
        self.policy = policy

    def evaluate(
        self,
        metrics: Metrics,
        timestamp: int,
        scaling_type: ScalingType
    ) -> ScalingAction:
        metrics.validate()
        cluster = self.cluster
        active_count = len(cluster.active_machines)

        if active_count == 0:
            raise RuntimeError("Cannot scale an empty cluster")

        if timestamp < cluster.last_scaling_time:
            raise ValueError("Timestamps must be chronological")

        if (
            timestamp - cluster.last_scaling_time
            < self.policy.cooldown_seconds
        ):
            return ScalingAction.NO_CHANGE

        overloaded = (
            metrics.cpu_percent >= self.policy.cpu_upper
            or metrics.memory_percent >= self.policy.memory_upper
            or metrics.latency_ms >= self.policy.latency_upper_ms
        )

        underutilized = (
            metrics.cpu_percent <= self.policy.cpu_lower
            and metrics.memory_percent < 50
            and metrics.latency_ms < self.policy.latency_upper_ms / 2
        )

        if scaling_type == ScalingType.HORIZONTAL:
            if overloaded and active_count < self.policy.max_instances:
                cluster.add_machine()
                action = ScalingAction.SCALE_OUT
                reason = "Resource threshold exceeded"

            elif (
                underutilized
                and active_count > self.policy.min_instances
            ):
                cluster.remove_machine()
                action = ScalingAction.SCALE_IN
                reason = "Sustained low resource utilization"

            else:
                return ScalingAction.NO_CHANGE

        else:
            machine = max(
                cluster.active_machines,
                key=lambda m: m.cpu_cores
            )

            if overloaded:
                if machine.cpu_cores < self.policy.max_vertical_cores:
                    machine.cpu_cores = min(
                        machine.cpu_cores * 2,
                        self.policy.max_vertical_cores
                    )
                    machine.memory_gb = min(
                        machine.memory_gb * 2,
                        self.policy.max_vertical_memory_gb
                    )
                    machine.monthly_cost *= 2
                    action = ScalingAction.SCALE_UP
                    reason = "Vertical capacity increased"
                else:
                    return ScalingAction.NO_CHANGE

            elif (
                underutilized
                and machine.cpu_cores > 2
                and machine.memory_gb > 4
            ):
                machine.cpu_cores = max(2, machine.cpu_cores // 2)
                machine.memory_gb = max(4, machine.memory_gb / 2)
                machine.monthly_cost /= 2
                action = ScalingAction.SCALE_DOWN
                reason = "Vertical capacity reduced"

            else:
                return ScalingAction.NO_CHANGE

        cluster.last_scaling_time = timestamp
        cluster.record(action, reason)
        return action


class WorkloadSimulator:
    def __init__(self, cluster: Cluster) -> None:
        self.cluster = cluster

    def run(self, workloads: list[Metrics]) -> list[dict[str, Any]]:
        results = []

        for index, metrics in enumerate(workloads):
            metrics.validate()
            self.cluster.distribute_load(metrics.incoming_rps)

            results.append({
                "period": index + 1,
                "incoming_rps": metrics.incoming_rps,
                "cpu_percent": metrics.cpu_percent,
                "memory_percent": metrics.memory_percent,
                "latency_ms": metrics.latency_ms,
                "instances": len(self.cluster.active_machines),
                "capacity_rps": round(
                    self.cluster.total_capacity, 2
                ),
                "monthly_cost": round(
                    self.cluster.monthly_cost, 2
                )
            })

        return results


def demonstrate() -> None:
    policy = ScalingPolicy(
        min_instances=2,
        max_instances=8,
        cooldown_seconds=30
    )

    cluster = Cluster()
    cluster.add_machine()
    cluster.add_machine()

    print("\nINITIAL CLUSTER")
    print(f"Instances: {len(cluster.active_machines)}")
    print(f"Capacity: {cluster.total_capacity:.0f} RPS")
    print(f"Monthly cost: ${cluster.monthly_cost:.2f}")

    horizontal_scaler = AutoScaler(cluster, policy)

    print("\nHORIZONTAL SCALING")
    samples = [
        Metrics(500, 45, 50, 90, 0.5),
        Metrics(900, 90, 85, 400, 4),
        Metrics(1100, 95, 90, 500, 6),
        Metrics(250, 20, 25, 60, 0.1)
    ]

    for timestamp, metrics in enumerate(samples):
        action = horizontal_scaler.evaluate(
            metrics,
            timestamp * 60,
            ScalingType.HORIZONTAL
        )
        cluster.distribute_load(metrics.incoming_rps)
        print(
            f"Time={timestamp * 60}s | "
            f"Action={action.value} | "
            f"Instances={len(cluster.active_machines)}"
        )

    print("\nVERTICAL SCALING")
    vertical_cluster = Cluster()
    vertical_cluster.add_machine(cpu_cores=2, memory_gb=4,
                                 monthly_cost=100)

    vertical_scaler = AutoScaler(vertical_cluster, policy)

    for timestamp, metrics in enumerate([
        Metrics(150, 90, 85, 350, 3),
        Metrics(80, 15, 20, 40, 0.1)
    ]):
        action = vertical_scaler.evaluate(
            metrics,
            timestamp * 60,
            ScalingType.VERTICAL
        )
        machine = vertical_cluster.active_machines[0]
        print(
            f"Action={action.value}, "
            f"CPU={machine.cpu_cores}, "
            f"Memory={machine.memory_gb} GB"
        )

    print("\nCAPACITY PLANNING")
    required = CapacityPlanner.required_instances(
        incoming_rps=3000,
        instance_capacity=400,
        target_utilization=60
    )
    print(f"Required instances: {required}")

    print("\nLATENCY ESTIMATION")
    latency = CapacityPlanner.estimate_latency(300, 400)
    print(f"Estimated latency: {latency:.2f} ms")

    print("\nSCALING EVENT HISTORY")
    for event in cluster.events:
        print(asdict(event))

    report = {
        "active_instances": len(cluster.active_machines),
        "total_cpu_cores": cluster.total_cores,
        "total_memory_gb": cluster.total_memory,
        "monthly_cost": cluster.monthly_cost,
        "events": [asdict(event) for event in cluster.events]
    }

    output = Path("scalability_report.json")
    output.write_text(
        json.dumps(report, indent=2),
        encoding="utf-8"
    )
    print(f"\nReport saved to {output.resolve()}")


def run_tests() -> None:
    assert CapacityPlanner.required_instances(
        1000, 400, 50
    ) == 5

    assert CapacityPlanner.required_instances(
        0, 400, 50
    ) == 1

    assert math.isinf(
        CapacityPlanner.estimate_latency(400, 400)
    )

    cluster = Cluster()
    cluster.add_machine()
    cluster.add_machine()

    scaler = AutoScaler(
        cluster,
        ScalingPolicy(
            min_instances=2,
            max_instances=4,
            cooldown_seconds=10
        )
    )

    action = scaler.evaluate(
        Metrics(1000, 90, 85, 400, 3),
        100,
        ScalingType.HORIZONTAL
    )
    assert action == ScalingAction.SCALE_OUT
    assert len(cluster.active_machines) == 3

    action = scaler.evaluate(
        Metrics(1000, 90, 85, 400, 3),
        105,
        ScalingType.HORIZONTAL
    )
    assert action == ScalingAction.NO_CHANGE

    try:
        Metrics(-1, 50, 50, 100, 0).validate()
        raise AssertionError("Negative traffic was accepted")
    except ValueError:
        pass

    print("All tests passed.")


if __name__ == "__main__":
    run_tests()
    demonstrate()
