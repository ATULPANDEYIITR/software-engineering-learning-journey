#!/usr/bin/env python3
"""
Microservices Architecture: Decomposition and Ownership

Demonstrates:
- Domain-driven service decomposition
- Bounded contexts and business capabilities
- Database-per-service ownership
- API contracts and service dependencies
- Synchronous and asynchronous communication
- Event publishing and consumption
- Transactional outbox simulation
- Data ownership validation
- Dependency-cycle detection
- Service health and failure handling
- Architecture fitness checks

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import json
import logging
import re
import uuid

from collections import defaultdict, deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s | %(message)s"
)

logger = logging.getLogger("microservices")


# ============================================================
# 1. DOMAIN TYPES
# ============================================================

class ServiceStatus(Enum):
    ACTIVE = "active"
    DEGRADED = "degraded"
    FAILED = "failed"


class CommunicationType(Enum):
    SYNCHRONOUS = "synchronous"
    ASYNCHRONOUS = "asynchronous"


class EventStatus(Enum):
    PENDING = "pending"
    PUBLISHED = "published"
    FAILED = "failed"


@dataclass(frozen=True)
class BusinessCapability:
    name: str
    description: str


@dataclass
class Service:
    name: str
    bounded_context: str
    owner_team: str
    database: str
    capabilities: list[str]
    status: ServiceStatus = ServiceStatus.ACTIVE
    dependencies: set[str] = field(default_factory=set)
    api_version: str = "v1"

    def validate(self) -> None:
        if not re.fullmatch(r"[a-z][a-z0-9-]{1,49}", self.name):
            raise ValueError(f"Invalid service name: {self.name}")

        if not self.owner_team.strip():
            raise ValueError("Every service requires an owning team")

        if not self.database.strip():
            raise ValueError("Every service requires a database owner")

        if not self.bounded_context.strip():
            raise ValueError("Bounded context cannot be empty")

        if not self.capabilities:
            raise ValueError("Service must own at least one capability")


@dataclass
class Event:
    event_id: str
    event_type: str
    source_service: str
    payload: dict[str, Any]
    created_at: datetime
    status: EventStatus = EventStatus.PENDING
    attempts: int = 0


@dataclass
class ApiContract:
    provider: str
    consumer: str
    endpoint: str
    method: str
    version: str
    communication: CommunicationType


# ============================================================
# 2. SERVICE REGISTRY
# ============================================================

class ArchitectureError(Exception):
    pass


class ServiceRegistry:

    def __init__(self):
        self.services: dict[str, Service] = {}

    def register(self, service: Service) -> None:
        service.validate()

        if service.name in self.services:
            raise ArchitectureError(
                f"Service already registered: {service.name}"
            )

        self.services[service.name] = service
        logger.info("Registered service: %s", service.name)

    def get(self, name: str) -> Service:
        try:
            return self.services[name]
        except KeyError:
            raise ArchitectureError(
                f"Unknown service: {name}"
            ) from None

    def add_dependency(
        self,
        consumer: str,
        provider: str
    ) -> None:

        if consumer == provider:
            raise ArchitectureError(
                "A service cannot depend on itself"
            )

        self.get(consumer)
        self.get(provider)

        self.services[consumer].dependencies.add(provider)

        if self.has_dependency_cycle():
            self.services[consumer].dependencies.remove(provider)

            raise ArchitectureError(
                "Dependency would introduce a cycle"
            )

    def has_dependency_cycle(self) -> bool:
        visited = set()
        active = set()

        def visit(node: str) -> bool:
            if node in active:
                return True

            if node in visited:
                return False

            active.add(node)

            for dependency in self.services[node].dependencies:
                if visit(dependency):
                    return True

            active.remove(node)
            visited.add(node)

            return False

        return any(
            visit(name)
            for name in self.services
            if name not in visited
        )

    def dependency_order(self) -> list[str]:
        indegree = {
            name: 0 for name in self.services
        }

        dependents = defaultdict(list)

        for consumer, service in self.services.items():
            for provider in service.dependencies:
                indegree[consumer] += 1
                dependents[provider].append(consumer)

        queue = deque(
            name for name, degree in indegree.items()
            if degree == 0
        )

        result = []

        while queue:
            current = queue.popleft()
            result.append(current)

            for dependent in dependents[current]:
                indegree[dependent] -= 1

                if indegree[dependent] == 0:
                    queue.append(dependent)

        if len(result) != len(self.services):
            raise ArchitectureError(
                "Dependency graph contains a cycle"
            )

        return result

    def ownership_report(self) -> list[dict[str, Any]]:
        return [
            {
                "service": service.name,
                "bounded_context": service.bounded_context,
                "team": service.owner_team,
                "database": service.database,
                "capabilities": service.capabilities,
                "dependencies": sorted(service.dependencies),
                "status": service.status.value
            }
            for service in sorted(
                self.services.values(),
                key=lambda item: item.name
            )
        ]


# ============================================================
# 3. DATABASE OWNERSHIP
# ============================================================

class DataOwnershipRegistry:

    def __init__(self, registry: ServiceRegistry):
        self.registry = registry
        self.tables: dict[str, str] = {}

    def assign_table(
        self,
        table: str,
        owning_service: str
    ) -> None:

        self.registry.get(owning_service)

        if table in self.tables:
            raise ArchitectureError(
                f"Table already has an owner: {table}"
            )

        self.tables[table] = owning_service

    def validate_access(
        self,
        requesting_service: str,
        table: str,
        operation: str
    ) -> bool:

        if operation not in {"read", "write"}:
            raise ValueError("Unsupported database operation")

        self.registry.get(requesting_service)

        if table not in self.tables:
            raise ArchitectureError(
                f"Unknown table: {table}"
            )

        owner = self.tables[table]

        if requesting_service != owner:
            raise ArchitectureError(
                f"{requesting_service} cannot directly "
                f"{operation} {table}; owner is {owner}"
            )

        return True


# ============================================================
# 4. API CONTRACT MANAGEMENT
# ============================================================

class ContractRegistry:

    ALLOWED_METHODS = {
        "GET", "POST", "PUT", "PATCH", "DELETE"
    }

    def __init__(self, registry: ServiceRegistry):
        self.registry = registry
        self.contracts: list[ApiContract] = []

    def register(self, contract: ApiContract) -> None:

        self.registry.get(contract.provider)
        self.registry.get(contract.consumer)

        if contract.method not in self.ALLOWED_METHODS:
            raise ValueError("Invalid HTTP method")

        if not contract.endpoint.startswith("/"):
            raise ValueError("Endpoint must start with /")

        if not re.fullmatch(r"v[1-9][0-9]*", contract.version):
            raise ValueError("Invalid API version")

        if (
            contract.provider != contract.consumer
            and contract.provider
            not in self.registry.get(
                contract.consumer
            ).dependencies
        ):
            raise ArchitectureError(
                "Consumer must declare its provider dependency"
            )

        self.contracts.append(contract)


# ============================================================
# 5. EVENT-DRIVEN COMMUNICATION
# ============================================================

class EventBus:

    def __init__(self):
        self.subscribers: dict[
            str, list[tuple[str, Any]]
        ] = defaultdict(list)

        self.processed_events: set[
            tuple[str, str]
        ] = set()

    def subscribe(
        self,
        event_type: str,
        consumer: str,
        handler
    ) -> None:

        self.subscribers[event_type].append(
            (consumer, handler)
        )

    def publish(self, event: Event) -> None:

        if not event.event_id:
            raise ValueError("Event ID is required")

        event.status = EventStatus.PUBLISHED

        for consumer, handler in self.subscribers[
            event.event_type
        ]:

            deduplication_key = (
                consumer,
                event.event_id
            )

            if deduplication_key in self.processed_events:
                continue

            try:
                handler(event)
                self.processed_events.add(
                    deduplication_key
                )

            except Exception:
                logger.exception(
                    "Consumer %s failed for event %s",
                    consumer,
                    event.event_id
                )
                raise


class TransactionalOutbox:

    def __init__(self):
        self.events: list[Event] = []

    def record(
        self,
        event_type: str,
        source_service: str,
        payload: dict[str, Any]
    ) -> Event:

        event = Event(
            event_id=str(uuid.uuid4()),
            event_type=event_type,
            source_service=source_service,
            payload=payload,
            created_at=datetime.now(timezone.utc)
        )

        self.events.append(event)
        return event

    def dispatch(self, event_bus: EventBus) -> int:
        published = 0

        for event in self.events:
            if event.status == EventStatus.PUBLISHED:
                continue

            event.attempts += 1

            try:
                event_bus.publish(event)
                published += 1

            except Exception:
                event.status = EventStatus.FAILED

        return published


# ============================================================
# 6. HEALTH AND ARCHITECTURE VALIDATION
# ============================================================

class ArchitectureValidator:

    def __init__(self, registry: ServiceRegistry):
        self.registry = registry

    def validate(self) -> list[str]:

        issues = []

        for service in self.registry.services.values():

            if not service.owner_team:
                issues.append(
                    f"{service.name}: missing owner"
                )

            if not service.database:
                issues.append(
                    f"{service.name}: missing database"
                )

            if len(service.dependencies) > 4:
                issues.append(
                    f"{service.name}: excessive dependencies"
                )

            if service.status == ServiceStatus.FAILED:
                issues.append(
                    f"{service.name}: service is failed"
                )

        if self.registry.has_dependency_cycle():
            issues.append("Dependency cycle detected")

        return issues


# ============================================================
# 7. REALISTIC BUSINESS SCENARIO
# ============================================================

def build_architecture():

    registry = ServiceRegistry()

    services = [
        Service(
            name="customer-service",
            bounded_context="Customer Management",
            owner_team="Customer Platform",
            database="customer_db",
            capabilities=[
                "customer-registration",
                "customer-profile",
                "customer-identity"
            ]
        ),
        Service(
            name="order-service",
            bounded_context="Order Management",
            owner_team="Commerce Team",
            database="order_db",
            capabilities=[
                "order-creation",
                "order-lifecycle",
                "order-cancellation"
            ]
        ),
        Service(
            name="inventory-service",
            bounded_context="Inventory Management",
            owner_team="Supply Chain Team",
            database="inventory_db",
            capabilities=[
                "stock-reservation",
                "stock-adjustment"
            ]
        ),
        Service(
            name="payment-service",
            bounded_context="Payment Processing",
            owner_team="Financial Platform",
            database="payment_db",
            capabilities=[
                "payment-authorization",
                "refund-processing"
            ]
        ),
        Service(
            name="notification-service",
            bounded_context="Customer Communication",
            owner_team="Communication Team",
            database="notification_db",
            capabilities=[
                "email-notification",
                "order-notification"
            ]
        )
    ]

    for service in services:
        registry.register(service)

    dependencies = [
        ("order-service", "customer-service"),
        ("order-service", "inventory-service"),
        ("order-service", "payment-service"),
        ("notification-service", "order-service")
    ]

    for consumer, provider in dependencies:
        registry.add_dependency(consumer, provider)

    return registry


def demonstrate():

    registry = build_architecture()

    print("\nMICROSERVICE OWNERSHIP")
    print(json.dumps(
        registry.ownership_report(),
        indent=2
    ))

    print("\nDEPENDENCY ORDER")
    print(registry.dependency_order())

    # Each database table has exactly one owning service.
    ownership = DataOwnershipRegistry(registry)

    ownership.assign_table(
        "customers",
        "customer-service"
    )

    ownership.assign_table(
        "orders",
        "order-service"
    )

    ownership.assign_table(
        "inventory",
        "inventory-service"
    )

    ownership.assign_table(
        "payments",
        "payment-service"
    )

    ownership.assign_table(
        "notifications",
        "notification-service"
    )

    ownership.validate_access(
        "order-service",
        "orders",
        "write"
    )

    try:
        ownership.validate_access(
            "order-service",
            "customers",
            "write"
        )
    except ArchitectureError as error:
        print("\nOWNERSHIP VIOLATION:", error)

    # API contract.
    contracts = ContractRegistry(registry)

    contracts.register(
        ApiContract(
            provider="customer-service",
            consumer="order-service",
            endpoint="/api/v1/customers/{id}",
            method="GET",
            version="v1",
            communication=CommunicationType.SYNCHRONOUS
        )
    )

    # Event subscription.
    event_bus = EventBus()

    notifications = []

    def send_notification(event: Event):
        notifications.append({
            "event_id": event.event_id,
            "order_id": event.payload["order_id"],
            "message": "Order created successfully"
        })

    event_bus.subscribe(
        "OrderCreated",
        "notification-service",
        send_notification
    )

    # An order event is persisted before publication.
    outbox = TransactionalOutbox()

    outbox.record(
        event_type="OrderCreated",
        source_service="order-service",
        payload={
            "order_id": "ORD-1001",
            "customer_id": "CUS-101",
            "amount": 2500
        }
    )

    published = outbox.dispatch(event_bus)

    print("\nEVENTS PUBLISHED:", published)
    print("NOTIFICATIONS:", notifications)

    # Duplicate delivery is ignored by the consumer.
    event_bus.publish(outbox.events[0])

    print(
        "NOTIFICATIONS AFTER DUPLICATE:",
        len(notifications)
    )

    # Architecture fitness checks.
    validator = ArchitectureValidator(registry)

    print("\nARCHITECTURE VALIDATION")
    issues = validator.validate()

    if issues:
        for issue in issues:
            print("ISSUE:", issue)
    else:
        print("Architecture validation passed")

    # Demonstrate dependency-cycle protection.
    try:
        registry.add_dependency(
            "customer-service",
            "order-service"
        )
    except ArchitectureError as error:
        print("\nCYCLE PREVENTED:", error)


if __name__ == "__main__":
    demonstrate()
