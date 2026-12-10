#!/usr/bin/env python3
"""System Design Fundamentals: requirements, constraints, estimation, and feasibility."""

from __future__ import annotations

import json
import logging
import math
import sys
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Iterable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
logger = logging.getLogger("system_design")


class RequirementType(str, Enum):
    FUNCTIONAL = "functional"
    NON_FUNCTIONAL = "non_functional"
    CONSTRAINT = "constraint"


class Priority(str, Enum):
    MUST = "must"
    SHOULD = "should"
    COULD = "could"


class RiskLevel(str, Enum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


@dataclass(frozen=True)
class Requirement:
    requirement_id: str
    description: str
    category: RequirementType
    priority: Priority
    measurable_target: str
    acceptance_criteria: str

    def __post_init__(self) -> None:
        if not self.requirement_id.strip():
            raise ValueError("Requirement ID cannot be empty")
        if not self.description.strip():
            raise ValueError("Requirement description cannot be empty")
        if not self.measurable_target.strip():
            raise ValueError("A measurable target is required")
        if not self.acceptance_criteria.strip():
            raise ValueError("Acceptance criteria are required")


@dataclass(frozen=True)
class Workload:
    daily_active_users: int
    requests_per_user_per_day: int
    peak_multiplier: float
    average_request_bytes: int
    average_response_bytes: int
    storage_bytes_per_user: int
    replication_factor: int
    annual_growth_rate: float
    availability_target: float

    def validate(self) -> None:
        integer_fields = {
            "daily_active_users": self.daily_active_users,
            "requests_per_user_per_day": self.requests_per_user_per_day,
            "average_request_bytes": self.average_request_bytes,
            "average_response_bytes": self.average_response_bytes,
            "storage_bytes_per_user": self.storage_bytes_per_user,
            "replication_factor": self.replication_factor,
        }
        for name, value in integer_fields.items():
            if isinstance(value, bool) or value <= 0:
                raise ValueError(f"{name} must be a positive integer")

        if self.replication_factor < 1:
            raise ValueError("Replication factor must be at least one")
        if not math.isfinite(self.peak_multiplier) or self.peak_multiplier < 1:
            raise ValueError("Peak multiplier must be finite and >= 1")
        if not 0 <= self.annual_growth_rate <= 5:
            raise ValueError("Annual growth rate must be between 0 and 5")
        if not 0 < self.availability_target < 1:
            raise ValueError("Availability target must be between 0 and 1")


@dataclass(frozen=True)
class CapacityEstimate:
    daily_requests: int
    average_rps: float
    peak_rps: float
    inbound_bytes_per_second: float
    outbound_bytes_per_second: float
    annual_storage_bytes: int
    three_year_storage_bytes: int
    monthly_downtime_minutes: float


@dataclass(frozen=True)
class Constraint:
    name: str
    description: str
    mandatory: bool
    risk: RiskLevel


@dataclass
class DesignAssessment:
    system_name: str
    requirements: list[Requirement] = field(default_factory=list)
    constraints: list[Constraint] = field(default_factory=list)

    def add_requirement(self, requirement: Requirement) -> None:
        if any(
            item.requirement_id == requirement.requirement_id
            for item in self.requirements
        ):
            raise ValueError(
                f"Duplicate requirement: {requirement.requirement_id}"
            )
        self.requirements.append(requirement)

    def add_constraint(self, constraint: Constraint) -> None:
        if any(item.name == constraint.name for item in self.constraints):
            raise ValueError(f"Duplicate constraint: {constraint.name}")
        self.constraints.append(constraint)

    def coverage(self) -> dict[str, int]:
        return {
            category.value: sum(
                item.category == category for item in self.requirements
            )
            for category in RequirementType
        }

    def validate_coverage(self) -> None:
        categories = {item.category for item in self.requirements}
        missing = set(RequirementType) - categories
        if missing:
            raise ValueError(
                "Missing requirement categories: "
                + ", ".join(item.value for item in missing)
            )

    def traceability_matrix(self) -> list[dict[str, str]]:
        return [
            {
                "id": requirement.requirement_id,
                "type": requirement.category.value,
                "priority": requirement.priority.value,
                "description": requirement.description,
                "target": requirement.measurable_target,
                "acceptance": requirement.acceptance_criteria,
            }
            for requirement in self.requirements
        ]


def estimate_capacity(workload: Workload) -> CapacityEstimate:
    """Estimate traffic and storage using explicit workload assumptions."""
    workload.validate()

    daily_requests = (
        workload.daily_active_users
        * workload.requests_per_user_per_day
    )
    average_rps = daily_requests / 86_400
    peak_rps = average_rps * workload.peak_multiplier

    inbound = (
        peak_rps * workload.average_request_bytes
    )
    outbound = (
        peak_rps * workload.average_response_bytes
    )

    annual_storage = (
        workload.daily_active_users
        * workload.storage_bytes_per_user
        * 365
    )

    three_year_storage = annual_storage * sum(
        (1 + workload.annual_growth_rate) ** year
        for year in range(3)
    )

    monthly_downtime = (
        30 * 24 * 60 * (1 - workload.availability_target)
    )

    return CapacityEstimate(
        daily_requests=daily_requests,
        average_rps=average_rps,
        peak_rps=peak_rps,
        inbound_bytes_per_second=inbound,
        outbound_bytes_per_second=outbound,
        annual_storage_bytes=annual_storage,
        three_year_storage_bytes=math.ceil(three_year_storage),
        monthly_downtime_minutes=monthly_downtime,
    )


def format_bytes(value: float) -> str:
    if value < 0:
        raise ValueError("Byte count cannot be negative")

    units = ("B", "KB", "MB", "GB", "TB", "PB")
    amount = float(value)
    for unit in units:
        if amount < 1024 or unit == units[-1]:
            return f"{amount:.2f} {unit}"
        amount /= 1024
    raise AssertionError("Unreachable")


def estimate_cost(
    monthly_compute_hours: float,
    hourly_compute_rate: float,
    monthly_storage_gb: float,
    storage_rate_per_gb: float,
    monthly_network_gb: float,
    network_rate_per_gb: float,
) -> float:
    values = (
        monthly_compute_hours,
        hourly_compute_rate,
        monthly_storage_gb,
        storage_rate_per_gb,
        monthly_network_gb,
        network_rate_per_gb,
    )
    if any(not math.isfinite(value) or value < 0 for value in values):
        raise ValueError("Cost inputs must be finite and non-negative")

    return (
        monthly_compute_hours * hourly_compute_rate
        + monthly_storage_gb * storage_rate_per_gb
        + monthly_network_gb * network_rate_per_gb
    )


def estimate_project_effort(
    tasks: dict[str, float],
    contingency_rate: float = 0.20,
) -> dict[str, float]:
    if not tasks:
        raise ValueError("At least one task is required")
    if not 0 <= contingency_rate <= 1:
        raise ValueError("Contingency must be between 0 and 1")

    for task, hours in tasks.items():
        if not task.strip() or not math.isfinite(hours) or hours < 0:
            raise ValueError(f"Invalid task estimate: {task}")

    base_hours = sum(tasks.values())
    return {
        "base_hours": base_hours,
        "contingency_hours": base_hours * contingency_rate,
        "total_hours": base_hours * (1 + contingency_rate),
    }


def percentile(sorted_values: list[float], percentile_value: float) -> float:
    """Nearest-rank percentile for a nonempty sorted sequence."""
    if not sorted_values:
        raise ValueError("Cannot calculate percentile of empty data")
    if not 0 <= percentile_value <= 100:
        raise ValueError("Percentile must be between 0 and 100")
    if any(
        not math.isfinite(value) for value in sorted_values
    ):
        raise ValueError("Values must be finite")
    values = sorted(sorted_values)
    index = max(
        0,
        math.ceil(percentile_value / 100 * len(values)) - 1,
    )
    return values[index]


def evaluate_sla(
    availability: float,
    target: float,
    latency_p95_ms: float,
    latency_limit_ms: float,
) -> dict[str, bool]:
    if not 0 <= availability <= 1:
        raise ValueError("Availability must be between 0 and 1")
    if not 0 < target < 1:
        raise ValueError("Target must be between 0 and 1")
    if latency_p95_ms < 0 or latency_limit_ms <= 0:
        raise ValueError("Invalid latency measurements")

    return {
        "availability_met": availability >= target,
        "latency_met": latency_p95_ms <= latency_limit_ms,
    }


def build_example() -> tuple[DesignAssessment, Workload]:
    assessment = DesignAssessment(
        system_name="Enterprise Order Management Platform"
    )

    requirements = [
        Requirement(
            "FR-001",
            "Users can submit orders.",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            "10,000 orders per day",
            "Valid orders receive unique identifiers.",
        ),
        Requirement(
            "FR-002",
            "Users can retrieve order status.",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            "Read API supports 5,000 requests per second",
            "Authorized users can retrieve their orders.",
        ),
        Requirement(
            "NFR-001",
            "Order retrieval latency.",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            "P95 <= 200 ms",
            "P95 remains below 200 ms under expected peak load.",
        ),
        Requirement(
            "NFR-002",
            "Platform availability.",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            "99.95% monthly availability",
            "Monthly service availability is at least 99.95%.",
        ),
        Requirement(
            "CON-001",
            "Deployment must use approved infrastructure.",
            RequirementType.CONSTRAINT,
            Priority.MUST,
            "Approved regional infrastructure",
            "Production deployment passes infrastructure review.",
        ),
        Requirement(
            "CON-002",
            "Customer information must be encrypted.",
            RequirementType.CONSTRAINT,
            Priority.MUST,
            "Encryption in transit and at rest",
            "Security validation confirms encryption controls.",
        ),
    ]

    for requirement in requirements:
        assessment.add_requirement(requirement)

    assessment.add_constraint(
        Constraint(
            "REGIONAL_DEPLOYMENT",
            "Production data remains in approved regions.",
            True,
            RiskLevel.HIGH,
        )
    )
    assessment.add_constraint(
        Constraint(
            "BUDGET",
            "Monthly infrastructure expenditure is controlled.",
            True,
            RiskLevel.MEDIUM,
        )
    )

    workload = Workload(
        daily_active_users=100_000,
        requests_per_user_per_day=20,
        peak_multiplier=4.0,
        average_request_bytes=2_000,
        average_response_bytes=8_000,
        storage_bytes_per_user=50_000,
        replication_factor=3,
        annual_growth_rate=0.25,
        availability_target=0.9995,
    )

    return assessment, workload


def generate_report(
    assessment: DesignAssessment,
    workload: Workload,
    output_path: Path,
) -> dict:
    assessment.validate_coverage()
    capacity = estimate_capacity(workload)

    project_effort = estimate_project_effort(
        {
            "requirements_analysis": 80,
            "architecture_design": 120,
            "implementation": 400,
            "testing": 140,
            "deployment": 60,
        }
    )

    monthly_cost = estimate_cost(
        monthly_compute_hours=2_000,
        hourly_compute_rate=0.12,
        monthly_storage_gb=2_000,
        storage_rate_per_gb=0.02,
        monthly_network_gb=5_000,
        network_rate_per_gb=0.05,
    )

    report = {
        "system": assessment.system_name,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "requirements": assessment.traceability_matrix(),
        "requirement_coverage": assessment.coverage(),
        "constraints": [
            {
                "name": item.name,
                "description": item.description,
                "mandatory": item.mandatory,
                "risk": item.risk.value,
            }
            for item in assessment.constraints
        ],
        "workload_assumptions": asdict(workload),
        "capacity": asdict(capacity),
        "capacity_formatted": {
            "inbound": format_bytes(
                capacity.inbound_bytes_per_second
            ) + "/second",
            "outbound": format_bytes(
                capacity.outbound_bytes_per_second
            ) + "/second",
            "annual_storage": format_bytes(
                capacity.annual_storage_bytes
            ),
            "three_year_storage": format_bytes(
                capacity.three_year_storage_bytes
            ),
        },
        "project_effort": project_effort,
        "estimated_monthly_cost": monthly_cost,
        "sla_example": evaluate_sla(
            availability=0.9996,
            target=workload.availability_target,
            latency_p95_ms=180,
            latency_limit_ms=200,
        ),
        "interpretation": {
            "peak_rps_is_estimated": True,
            "storage_excludes_index_and_backup_overhead": True,
            "cost_is_illustrative_not_a_provider_quote": True,
        },
    }

    # Atomic replacement avoids leaving a partially written report.
    output_path.parent.mkdir(parents=True, exist_ok=True)
    temporary_path = output_path.with_suffix(
        output_path.suffix + ".tmp"
    )
    try:
        temporary_path.write_text(
            json.dumps(report, indent=2),
            encoding="utf-8",
        )
        temporary_path.replace(output_path)
    except OSError:
        temporary_path.unlink(missing_ok=True)
        raise

    return report


def run_tests() -> None:
    workload = Workload(
        100_000, 20, 4.0, 2_000, 8_000,
        50_000, 3, 0.25, 0.9995,
    )
    capacity = estimate_capacity(workload)

    assert capacity.daily_requests == 2_000_000
    assert abs(capacity.average_rps - 2_000_000 / 86_400) < 1e-9
    assert capacity.peak_rps > capacity.average_rps
    assert capacity.three_year_storage_bytes > capacity.annual_storage_bytes
    assert abs(capacity.monthly_downtime_minutes - 21.6) < 1e-8

    assert percentile([10, 20, 30, 40], 95) == 40
    assert estimate_project_effort({"design": 100})["total_hours"] == 120

    assert evaluate_sla(0.9999, 0.9995, 100, 200) == {
        "availability_met": True,
        "latency_met": True,
    }

    try:
        estimate_capacity(
            Workload(0, 20, 4, 2000, 8000, 50000, 3, 0.2, 0.999)
        )
    except ValueError:
        pass
    else:
        raise AssertionError("Invalid workload was accepted")

    try:
        percentile([], 95)
    except ValueError:
        pass
    else:
        raise AssertionError("Empty percentile input was accepted")

    logger.info("All tests passed")


def main() -> int:
    try:
        run_tests()
        assessment, workload = build_example()
        output = Path("system_design_assessment.json")
        report = generate_report(assessment, workload, output)

        capacity = report["capacity"]
        print(f"System: {report['system']}")
        print(f"Daily requests: {capacity['daily_requests']:,}")
        print(f"Average RPS: {capacity['average_rps']:.2f}")
        print(f"Peak RPS: {capacity['peak_rps']:.2f}")
        print(
            "Annual storage: "
            + report["capacity_formatted"]["annual_storage"]
        )
        print(
            "Three-year storage: "
            + report["capacity_formatted"]["three_year_storage"]
        )
        print(
            "Monthly downtime budget: "
            f"{capacity['monthly_downtime_minutes']:.2f} minutes"
        )
        print(
            f"Estimated project effort: "
            f"{report['project_effort']['total_hours']:.1f} hours"
        )
        print(
            f"Illustrative monthly cost: "
            f"${report['estimated_monthly_cost']:.2f}"
        )
        print(f"Report written to: {output.resolve()}")
        return 0

    except (ValueError, OSError, OverflowError) as exc:
        logger.error("Assessment failed: %s", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
