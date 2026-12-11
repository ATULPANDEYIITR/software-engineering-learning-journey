#!/usr/bin/env python3
"""
SYSTEM DESIGN PROCESS: FUNCTIONAL AND NON-FUNCTIONAL REQUIREMENTS

A self-contained requirements engineering and system design simulator.

Features:
- Functional and non-functional requirement management
- Requirement validation and classification
- MoSCoW prioritization
- Requirement traceability
- Stakeholder and dependency management
- Quality attribute evaluation
- Capacity and availability calculations
- Risk identification
- Architecture decision records
- Design readiness assessment
- JSON persistence
- Unit-style assertions

Runtime: Python 3.10+
Dependencies: Python standard library only
"""

from __future__ import annotations

import json
import logging
import math
import statistics
import sys

from dataclasses import dataclass, field, asdict
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s | %(message)s"
)

LOGGER = logging.getLogger("system_design")


# ============================================================
# DOMAIN ENUMERATIONS
# ============================================================

class RequirementType(str, Enum):
    FUNCTIONAL = "functional"
    NON_FUNCTIONAL = "non_functional"


class Priority(str, Enum):
    MUST = "must"
    SHOULD = "should"
    COULD = "could"
    WONT = "wont"


class RequirementStatus(str, Enum):
    PROPOSED = "proposed"
    APPROVED = "approved"
    IMPLEMENTED = "implemented"
    VERIFIED = "verified"
    REJECTED = "rejected"


class QualityAttribute(str, Enum):
    PERFORMANCE = "performance"
    AVAILABILITY = "availability"
    SCALABILITY = "scalability"
    SECURITY = "security"
    RELIABILITY = "reliability"
    MAINTAINABILITY = "maintainability"
    USABILITY = "usability"
    OBSERVABILITY = "observability"
    PORTABILITY = "portability"


class RiskLevel(str, Enum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"
    CRITICAL = "critical"


# ============================================================
# EXCEPTIONS
# ============================================================

class DesignError(Exception):
    """Base exception for system design operations."""


class ValidationError(DesignError):
    """Raised when a requirement or design input is invalid."""


class DuplicateRequirementError(DesignError):
    """Raised when a requirement identifier already exists."""


class DependencyError(DesignError):
    """Raised when requirement dependencies are invalid."""


# ============================================================
# REQUIREMENT DOMAIN MODEL
# ============================================================

@dataclass
class Requirement:
    requirement_id: str
    title: str
    description: str
    requirement_type: RequirementType
    priority: Priority
    status: RequirementStatus = RequirementStatus.PROPOSED
    quality_attribute: Optional[QualityAttribute] = None
    measurable_target: Optional[str] = None
    acceptance_criteria: list[str] = field(default_factory=list)
    stakeholder: str = "Product Owner"
    dependencies: set[str] = field(default_factory=set)
    risk_level: RiskLevel = RiskLevel.LOW
    estimated_effort: float = 1.0
    created_at: str = field(
        default_factory=lambda: datetime.now(timezone.utc).isoformat()
    )

    def validate(self) -> None:
        if not self.requirement_id.strip():
            raise ValidationError("Requirement ID cannot be empty.")

        if not self.title.strip():
            raise ValidationError("Requirement title cannot be empty.")

        if len(self.description.strip()) < 10:
            raise ValidationError(
                f"{self.requirement_id}: description must contain at least 10 characters."
            )

        if self.estimated_effort <= 0:
            raise ValidationError("Estimated effort must be positive.")

        if not self.acceptance_criteria:
            raise ValidationError(
                f"{self.requirement_id}: acceptance criteria are required."
            )

        if self.requirement_type == RequirementType.NON_FUNCTIONAL:
            if self.quality_attribute is None:
                raise ValidationError(
                    "Non-functional requirements must identify a quality attribute."
                )

            if not self.measurable_target:
                raise ValidationError(
                    "Non-functional requirements need a measurable target."
                )

        elif self.quality_attribute is not None:
            raise ValidationError(
                "Functional requirements cannot use a quality attribute classification."
            )

    def transition(self, new_status: RequirementStatus) -> None:
        allowed = {
            RequirementStatus.PROPOSED: {
                RequirementStatus.APPROVED,
                RequirementStatus.REJECTED,
            },
            RequirementStatus.APPROVED: {
                RequirementStatus.IMPLEMENTED,
                RequirementStatus.REJECTED,
            },
            RequirementStatus.IMPLEMENTED: {
                RequirementStatus.VERIFIED,
                RequirementStatus.APPROVED,
            },
            RequirementStatus.VERIFIED: set(),
            RequirementStatus.REJECTED: {
                RequirementStatus.PROPOSED,
            },
        }

        if new_status not in allowed[self.status]:
            raise DesignError(
                f"Invalid transition: {self.status.value} -> {new_status.value}"
            )

        self.status = new_status


# ============================================================
# STAKEHOLDER MODEL
# ============================================================

@dataclass(frozen=True)
class Stakeholder:
    stakeholder_id: str
    name: str
    role: str
    influence: int
    interest: int

    def __post_init__(self):
        if not self.stakeholder_id.strip():
            raise ValidationError("Stakeholder ID is required.")

        if not 1 <= self.influence <= 5:
            raise ValidationError("Influence must be between 1 and 5.")

        if not 1 <= self.interest <= 5:
            raise ValidationError("Interest must be between 1 and 5.")


# ============================================================
# ARCHITECTURE DECISION RECORD
# ============================================================

@dataclass
class ArchitectureDecision:
    decision_id: str
    title: str
    context: str
    decision: str
    consequences: list[str]
    alternatives: list[str]
    related_requirements: set[str] = field(default_factory=set)

    def validate(self):
        if not all([
            self.decision_id,
            self.title,
            self.context,
            self.decision
        ]):
            raise ValidationError("Architecture decision fields are incomplete.")

        if not self.consequences:
            raise ValidationError(
                "Architecture decisions must document consequences."
            )


# ============================================================
# REQUIREMENT MANAGEMENT
# ============================================================

class RequirementManager:

    def __init__(self):
        self.requirements: dict[str, Requirement] = {}

    def add(self, requirement: Requirement) -> None:
        requirement.validate()

        if requirement.requirement_id in self.requirements:
            raise DuplicateRequirementError(
                requirement.requirement_id
            )

        self.requirements[requirement.requirement_id] = requirement

    def get(self, requirement_id: str) -> Requirement:
        try:
            return self.requirements[requirement_id]
        except KeyError as exc:
            raise ValidationError(
                f"Unknown requirement: {requirement_id}"
            ) from exc

    def update_status(
        self,
        requirement_id: str,
        status: RequirementStatus
    ) -> None:
        self.get(requirement_id).transition(status)

    def validate_dependencies(self) -> None:
        for requirement in self.requirements.values():
            missing = requirement.dependencies - self.requirements.keys()

            if missing:
                raise DependencyError(
                    f"{requirement.requirement_id} references missing dependencies: "
                    f"{sorted(missing)}"
                )

        graph = {
            key: set(value.dependencies)
            for key, value in self.requirements.items()
        }

        visited = set()
        active = set()

        def visit(node: str):
            if node in active:
                raise DependencyError(
                    f"Circular dependency detected at {node}"
                )

            if node in visited:
                return

            active.add(node)

            for dependency in graph[node]:
                visit(dependency)

            active.remove(node)
            visited.add(node)

        for requirement_id in graph:
            visit(requirement_id)

    def by_type(
        self,
        requirement_type: RequirementType
    ) -> list[Requirement]:
        return [
            requirement
            for requirement in self.requirements.values()
            if requirement.requirement_type == requirement_type
        ]

    def by_priority(self, priority: Priority) -> list[Requirement]:
        return [
            requirement
            for requirement in self.requirements.values()
            if requirement.priority == priority
        ]

    def traceability_matrix(self) -> dict:
        return {
            requirement.requirement_id: {
                "title": requirement.title,
                "type": requirement.requirement_type.value,
                "priority": requirement.priority.value,
                "status": requirement.status.value,
                "dependencies": sorted(requirement.dependencies),
                "acceptance_criteria": requirement.acceptance_criteria,
            }
            for requirement in self.requirements.values()
        }


# ============================================================
# NON-FUNCTIONAL REQUIREMENT EVALUATION
# ============================================================

@dataclass
class QualityMeasurement:
    attribute: QualityAttribute
    target: float
    actual: float
    unit: str
    higher_is_better: bool = True

    def evaluate(self) -> bool:
        if not math.isfinite(self.target) or not math.isfinite(self.actual):
            raise ValidationError("Quality measurements must be finite.")

        if self.target < 0 or self.actual < 0:
            raise ValidationError("Quality measurements cannot be negative.")

        if self.higher_is_better:
            return self.actual >= self.target

        return self.actual <= self.target


class QualityEvaluator:

    def evaluate(
        self,
        measurements: list[QualityMeasurement]
    ) -> dict:
        results = {}

        for measurement in measurements:
            results[measurement.attribute.value] = {
                "target": measurement.target,
                "actual": measurement.actual,
                "unit": measurement.unit,
                "passed": measurement.evaluate(),
            }

        return {
            "results": results,
            "passed": sum(
                result["passed"] for result in results.values()
            ),
            "failed": sum(
                not result["passed"] for result in results.values()
            ),
        }


# ============================================================
# CAPACITY PLANNING
# ============================================================

@dataclass
class CapacityModel:
    daily_active_users: int
    requests_per_user: int
    peak_multiplier: float
    average_response_time_ms: float
    target_utilization: float = 0.70

    def validate(self):
        if self.daily_active_users <= 0:
            raise ValidationError("Active users must be positive.")

        if self.requests_per_user <= 0:
            raise ValidationError("Requests per user must be positive.")

        if self.peak_multiplier < 1:
            raise ValidationError("Peak multiplier must be at least 1.")

        if self.average_response_time_ms <= 0:
            raise ValidationError("Response time must be positive.")

        if not 0 < self.target_utilization <= 1:
            raise ValidationError("Utilization must be in (0, 1].")

    def calculate(self) -> dict:
        self.validate()

        daily_requests = (
            self.daily_active_users * self.requests_per_user
        )

        average_rps = daily_requests / 86400

        peak_rps = average_rps * self.peak_multiplier

        concurrency = (
            peak_rps * self.average_response_time_ms / 1000
        )

        recommended_concurrency = math.ceil(
            concurrency / self.target_utilization
        )

        return {
            "daily_requests": daily_requests,
            "average_rps": round(average_rps, 2),
            "peak_rps": round(peak_rps, 2),
            "estimated_peak_concurrency": math.ceil(concurrency),
            "recommended_concurrency": recommended_concurrency,
        }


# ============================================================
# AVAILABILITY CALCULATOR
# ============================================================

class AvailabilityCalculator:

    @staticmethod
    def downtime_budget(
        availability_percentage: float,
        period_days: int = 30
    ) -> float:
        if not 0 <= availability_percentage <= 100:
            raise ValidationError("Availability must be between 0 and 100.")

        if period_days <= 0:
            raise ValidationError("Period must be positive.")

        total_minutes = period_days * 24 * 60

        return total_minutes * (
            1 - availability_percentage / 100
        )

    @staticmethod
    def availability(
        total_minutes: float,
        downtime_minutes: float
    ) -> float:
        if total_minutes <= 0:
            raise ValidationError("Total time must be positive.")

        if not 0 <= downtime_minutes <= total_minutes:
            raise ValidationError("Invalid downtime.")

        return (
            1 - downtime_minutes / total_minutes
        ) * 100


# ============================================================
# RISK MANAGEMENT
# ============================================================

@dataclass
class Risk:
    risk_id: str
    description: str
    probability: int
    impact: int
    mitigation: str

    def score(self) -> int:
        if not 1 <= self.probability <= 5:
            raise ValidationError("Probability must be 1-5.")

        if not 1 <= self.impact <= 5:
            raise ValidationError("Impact must be 1-5.")

        return self.probability * self.impact

    def level(self) -> RiskLevel:
        score = self.score()

        if score >= 20:
            return RiskLevel.CRITICAL
        if score >= 15:
            return RiskLevel.HIGH
        if score >= 8:
            return RiskLevel.MEDIUM

        return RiskLevel.LOW


# ============================================================
# DESIGN READINESS ASSESSMENT
# ============================================================

class DesignReadiness:

    def assess(
        self,
        manager: RequirementManager,
        quality_results: dict,
        decisions: list[ArchitectureDecision],
    ) -> dict:
        requirements = list(manager.requirements.values())

        total = len(requirements)

        if total == 0:
            raise ValidationError("Cannot assess an empty design.")

        approved = sum(
            item.status in {
                RequirementStatus.APPROVED,
                RequirementStatus.IMPLEMENTED,
                RequirementStatus.VERIFIED,
            }
            for item in requirements
        )

        criteria_complete = sum(
            bool(item.acceptance_criteria)
            for item in requirements
        )

        decisions_valid = True

        for decision in decisions:
            decision.validate()

            unknown = (
                decision.related_requirements
                - manager.requirements.keys()
            )

            if unknown:
                raise ValidationError(
                    f"{decision.decision_id} references unknown requirements."
                )

        quality_passed = quality_results["failed"] == 0

        return {
            "total_requirements": total,
            "approved_requirements": approved,
            "approval_coverage": round(approved / total * 100, 2),
            "acceptance_criteria_coverage": round(
                criteria_complete / total * 100, 2
            ),
            "quality_gates_passed": quality_passed,
            "architecture_decisions_valid": decisions_valid,
            "design_ready": (
                approved == total
                and criteria_complete == total
                and quality_passed
                and decisions_valid
            ),
        }


# ============================================================
# PERSISTENCE
# ============================================================

class DesignRepository:

    @staticmethod
    def save(
        manager: RequirementManager,
        destination: Path
    ) -> None:
        destination = destination.resolve()

        data = manager.traceability_matrix()

        destination.parent.mkdir(
            parents=True,
            exist_ok=True
        )

        temporary = destination.with_suffix(
            destination.suffix + ".tmp"
        )

        try:
            with temporary.open("w", encoding="utf-8") as file:
                json.dump(data, file, indent=2)

            temporary.replace(destination)

        except OSError:
            temporary.unlink(missing_ok=True)
            raise

    @staticmethod
    def load(path: Path) -> dict:
        try:
            with path.open("r", encoding="utf-8") as file:
                data = json.load(file)

            if not isinstance(data, dict):
                raise ValidationError("Invalid design document.")

            return data

        except (OSError, json.JSONDecodeError) as exc:
            raise DesignError(
                f"Unable to load design document: {exc}"
            ) from exc


# ============================================================
# REALISTIC SYSTEM DESIGN SCENARIO
# ============================================================

def build_example() -> tuple:
    manager = RequirementManager()

    requirements = [
        Requirement(
            "FR-001",
            "User authentication",
            "Users must authenticate before accessing protected resources.",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            acceptance_criteria=[
                "Valid credentials create an authenticated session.",
                "Invalid credentials are rejected.",
                "Authentication failures are recorded."
            ],
            stakeholder="Security Team",
            estimated_effort=8,
        ),

        Requirement(
            "FR-002",
            "Transaction processing",
            "Authenticated users must be able to submit financial transactions.",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            acceptance_criteria=[
                "Valid transactions are persisted.",
                "Invalid transactions are rejected.",
                "Duplicate requests do not create duplicate transactions."
            ],
            stakeholder="Business Team",
            dependencies={"FR-001"},
            estimated_effort=13,
        ),

        Requirement(
            "FR-003",
            "Transaction history",
            "Users must be able to retrieve their own transaction history.",
            RequirementType.FUNCTIONAL,
            Priority.SHOULD,
            acceptance_criteria=[
                "Results are paginated.",
                "Users cannot retrieve another user's transactions."
            ],
            stakeholder="Product Team",
            dependencies={"FR-001", "FR-002"},
            estimated_effort=5,
        ),

        Requirement(
            "NFR-001",
            "API response time",
            "The transaction API must maintain low response latency.",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            quality_attribute=QualityAttribute.PERFORMANCE,
            measurable_target="p95 latency <= 200 ms at 1000 requests/second",
            acceptance_criteria=[
                "p95 latency does not exceed 200 ms under the defined test load.",
                "Performance testing includes peak traffic."
            ],
            stakeholder="Engineering Team",
            estimated_effort=8,
        ),

        Requirement(
            "NFR-002",
            "Service availability",
            "The production transaction service must remain highly available.",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            quality_attribute=QualityAttribute.AVAILABILITY,
            measurable_target="Monthly availability >= 99.95%",
            acceptance_criteria=[
                "Availability is measured monthly.",
                "Downtime is monitored.",
                "Recovery procedures are tested."
            ],
            stakeholder="Operations Team",
            estimated_effort=13,
        ),

        Requirement(
            "NFR-003",
            "Data protection",
            "Sensitive transaction information must be protected against unauthorized access.",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            quality_attribute=QualityAttribute.SECURITY,
            measurable_target="TLS 1.2 or higher and encryption at rest",
            acceptance_criteria=[
                "Network communication is encrypted.",
                "Sensitive database fields are protected.",
                "Access permissions are enforced."
            ],
            stakeholder="Security Team",
            estimated_effort=8,
        ),

        Requirement(
            "NFR-004",
            "Horizontal scalability",
            "The application must support increasing transaction workloads.",
            RequirementType.NON_FUNCTIONAL,
            Priority.SHOULD,
            quality_attribute=QualityAttribute.SCALABILITY,
            measurable_target="Support 3x baseline traffic through horizontal scaling",
            acceptance_criteria=[
                "Additional application instances can be deployed.",
                "Shared state does not prevent scaling."
            ],
            stakeholder="Architecture Team",
            estimated_effort=13,
        ),
    ]

    for requirement in requirements:
        manager.add(requirement)

    manager.validate_dependencies()

    for requirement in requirements:
        manager.update_status(
            requirement.requirement_id,
            RequirementStatus.APPROVED
        )

    decisions = [
        ArchitectureDecision(
            "ADR-001",
            "Stateless application architecture",
            "The system must scale horizontally without relying on local session state.",
            "Use stateless application instances with centralized session management.",
            [
                "Application instances can scale independently.",
                "Centralized session infrastructure requires availability monitoring."
            ],
            [
                "Local in-memory sessions",
                "Single application instance"
            ],
            {"FR-001", "NFR-004"}
        ),

        ArchitectureDecision(
            "ADR-002",
            "Relational transaction storage",
            "Financial transactions require durable and consistent persistence.",
            "Use PostgreSQL with transactional writes and appropriate constraints.",
            [
                "ACID transactions protect transaction integrity.",
                "Database capacity must be monitored."
            ],
            [
                "Document database",
                "In-memory persistence"
            ],
            {"FR-002", "FR-003", "NFR-002"}
        ),
    ]

    return manager, decisions


# ============================================================
# TESTING
# ============================================================

def run_tests():
    calculator = AvailabilityCalculator()

    assert round(
        calculator.downtime_budget(99.9, 30), 2
    ) == 43.2

    assert calculator.availability(100, 1) == 99

    capacity = CapacityModel(
        daily_active_users=100000,
        requests_per_user=20,
        peak_multiplier=5,
        average_response_time_ms=200,
    )

    result = capacity.calculate()

    assert result["daily_requests"] == 2_000_000
    assert result["peak_rps"] > result["average_rps"]

    manager = RequirementManager()

    requirement = Requirement(
        "TEST-001",
        "Test requirement",
        "This requirement verifies the dependency validation mechanism.",
        RequirementType.FUNCTIONAL,
        Priority.MUST,
        acceptance_criteria=["The operation succeeds."]
    )

    manager.add(requirement)

    try:
        manager.add(requirement)
        raise AssertionError("Duplicate requirement was accepted.")
    except DuplicateRequirementError:
        pass

    try:
        manager.validate_dependencies()
        assert True
    except DependencyError:
        raise AssertionError("Valid dependencies were rejected.")

    print("All tests passed.")


# ============================================================
# EXECUTION
# ============================================================

def main():
    print("=" * 65)
    print("SYSTEM DESIGN PROCESS")
    print("Functional and Non-Functional Requirements")
    print("=" * 65)

    run_tests()

    manager, decisions = build_example()

    functional = manager.by_type(RequirementType.FUNCTIONAL)
    non_functional = manager.by_type(
        RequirementType.NON_FUNCTIONAL
    )

    print(f"\nFunctional requirements: {len(functional)}")
    print(f"Non-functional requirements: {len(non_functional)}")

    print("\nRequirement register:")

    for requirement in manager.requirements.values():
        print(
            f"{requirement.requirement_id} | "
            f"{requirement.requirement_type.value} | "
            f"{requirement.priority.value} | "
            f"{requirement.status.value}"
        )

    evaluator = QualityEvaluator()

    quality_results = evaluator.evaluate([
        QualityMeasurement(
            QualityAttribute.PERFORMANCE,
            200,
            185,
            "ms",
            higher_is_better=False
        ),
        QualityMeasurement(
            QualityAttribute.AVAILABILITY,
            99.95,
            99.97,
            "%",
        ),
        QualityMeasurement(
            QualityAttribute.SCALABILITY,
            3,
            3.5,
            "x",
        ),
    ])

    print("\nQuality evaluation:")
    print(json.dumps(quality_results, indent=2))

    capacity = CapacityModel(
        daily_active_users=100000,
        requests_per_user=20,
        peak_multiplier=5,
        average_response_time_ms=200,
    )

    print("\nCapacity planning:")
    print(json.dumps(capacity.calculate(), indent=2))

    downtime = AvailabilityCalculator.downtime_budget(
        99.95,
        30
    )

    print(
        f"\nMonthly downtime budget at 99.95%: "
        f"{downtime:.2f} minutes"
    )

    risks = [
        Risk(
            "R-001",
            "Database overload during traffic spikes",
            4,
            5,
            "Load testing, connection pooling and read replicas."
        ),
        Risk(
            "R-002",
            "Unauthorized transaction access",
            3,
            5,
            "Authorization checks, encryption and audit logging."
        ),
    ]

    print("\nRisk register:")

    for risk in sorted(
        risks,
        key=lambda item: item.score(),
        reverse=True
    ):
        print(
            f"{risk.risk_id} | "
            f"Score={risk.score()} | "
            f"Level={risk.level().value}"
        )

    readiness = DesignReadiness().assess(
        manager,
        quality_results,
        decisions
    )

    print("\nDesign readiness:")
    print(json.dumps(readiness, indent=2))

    output_path = Path("system_design_requirements.json")

    DesignRepository.save(manager, output_path)

    print(f"\nTraceability document saved: {output_path.resolve()}")

    print("\nArchitecture decisions:")

    for decision in decisions:
        print(
            f"{decision.decision_id}: "
            f"{decision.title} -> {decision.decision}"
        )

    print("\nSystem design assessment completed.")


if __name__ == "__main__":
    try:
        main()
    except (DesignError, OSError, ValueError) as error:
        LOGGER.error("Execution failed: %s", error)
        sys.exit(1)
