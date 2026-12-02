#!/usr/bin/env python3
"""
Service Discovery: Dynamic Service Registration and Registry Management

Features:
- Service and instance registration
- Dynamic service discovery
- Heartbeats and TTL-based expiration
- Health status management
- Metadata and version filtering
- Weighted endpoint selection
- Round-robin load distribution
- Deregistration and stale-instance cleanup
- Thread-safe registry operations
- Event logging and automated tests

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import json
import logging
import random
import threading
import time
import uuid

from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Optional


# ---------------------------------------------------------
# Logging
# ---------------------------------------------------------

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("service-discovery")


# ---------------------------------------------------------
# Domain types
# ---------------------------------------------------------

class ServiceStatus(Enum):
    STARTING = "starting"
    HEALTHY = "healthy"
    UNHEALTHY = "unhealthy"
    DRAINING = "draining"
    EXPIRED = "expired"


class DiscoveryError(Exception):
    """Base exception for service discovery."""


class ValidationError(DiscoveryError):
    pass


class ServiceNotFoundError(DiscoveryError):
    pass


class NoHealthyInstanceError(DiscoveryError):
    pass


@dataclass
class ServiceInstance:
    service_name: str
    host: str
    port: int
    version: str
    ttl: float = 30.0
    weight: int = 1
    metadata: dict[str, str] = field(default_factory=dict)

    instance_id: str = field(
        default_factory=lambda: str(uuid.uuid4())
    )

    status: ServiceStatus = ServiceStatus.STARTING
    registered_at: float = field(default_factory=time.monotonic)
    last_heartbeat: float = field(default_factory=time.monotonic)

    def validate(self) -> None:
        if not self.service_name.strip():
            raise ValidationError("Service name cannot be empty")

        if not self.host.strip():
            raise ValidationError("Host cannot be empty")

        if not 1 <= self.port <= 65535:
            raise ValidationError("Port must be between 1 and 65535")

        if self.ttl <= 0:
            raise ValidationError("TTL must be positive")

        if self.weight < 1:
            raise ValidationError("Weight must be positive")

        if not self.version.strip():
            raise ValidationError("Version cannot be empty")

        if len(self.metadata) > 50:
            raise ValidationError("Too many metadata fields")

        for key, value in self.metadata.items():
            if not key.strip() or len(key) > 100 or len(value) > 500:
                raise ValidationError("Invalid metadata")


# ---------------------------------------------------------
# Service registry
# ---------------------------------------------------------

class ServiceRegistry:

    def __init__(self):
        self._instances: dict[
            str, dict[str, ServiceInstance]
        ] = defaultdict(dict)

        self._lock = threading.RLock()
        self._round_robin: dict[str, int] = defaultdict(int)

        self._events: list[dict[str, Any]] = []

    def _record_event(self, event: str, instance: ServiceInstance):
        self._events.append({
            "event": event,
            "service": instance.service_name,
            "instance_id": instance.instance_id,
            "timestamp": time.time()
        })

        # Bound memory consumption.
        if len(self._events) > 1000:
            del self._events[:500]

    def register(self, instance: ServiceInstance) -> str:
        instance.validate()

        with self._lock:
            service_instances = self._instances[
                instance.service_name
            ]

            if instance.instance_id in service_instances:
                raise ValidationError("Duplicate instance ID")

            instance.status = ServiceStatus.HEALTHY
            instance.last_heartbeat = time.monotonic()

            service_instances[instance.instance_id] = instance

            self._record_event("REGISTERED", instance)

            logger.info(
                "Registered %s at %s:%s",
                instance.service_name,
                instance.host,
                instance.port
            )

            return instance.instance_id

    def heartbeat(self, service_name: str, instance_id: str) -> None:
        with self._lock:
            instance = self._get_instance(
                service_name, instance_id
            )

            if instance.status in (
                ServiceStatus.DRAINING,
                ServiceStatus.EXPIRED
            ):
                raise ValidationError(
                    "Instance cannot receive heartbeats in its current state"
                )

            instance.last_heartbeat = time.monotonic()
            instance.status = ServiceStatus.HEALTHY

            self._record_event("HEARTBEAT", instance)

    def update_health(
        self,
        service_name: str,
        instance_id: str,
        healthy: bool
    ) -> None:
        with self._lock:
            instance = self._get_instance(
                service_name, instance_id
            )

            if instance.status in (
                ServiceStatus.DRAINING,
                ServiceStatus.EXPIRED
            ):
                raise ValidationError("Instance is not active")

            instance.status = (
                ServiceStatus.HEALTHY
                if healthy
                else ServiceStatus.UNHEALTHY
            )

            self._record_event(
                "HEALTH_UPDATED", instance
            )

    def deregister(
        self,
        service_name: str,
        instance_id: str
    ) -> bool:
        with self._lock:
            instances = self._instances.get(service_name)

            if not instances or instance_id not in instances:
                return False

            instance = instances.pop(instance_id)

            self._record_event("DEREGISTERED", instance)

            if not instances:
                self._instances.pop(service_name, None)

            return True

    def drain(
        self,
        service_name: str,
        instance_id: str
    ) -> None:
        with self._lock:
            instance = self._get_instance(
                service_name, instance_id
            )

            instance.status = ServiceStatus.DRAINING

            self._record_event("DRAINING", instance)

    def _get_instance(
        self,
        service_name: str,
        instance_id: str
    ) -> ServiceInstance:

        instance = self._instances.get(
            service_name, {}
        ).get(instance_id)

        if instance is None:
            raise ServiceNotFoundError(
                f"Instance not found: {service_name}/{instance_id}"
            )

        return instance

    # -----------------------------------------------------
    # Lease expiration
    # -----------------------------------------------------

    def expire_stale_instances(self) -> int:
        now = time.monotonic()
        expired = []

        with self._lock:
            for service_name, instances in list(
                self._instances.items()
            ):
                for instance_id, instance in list(
                    instances.items()
                ):
                    if (
                        now - instance.last_heartbeat
                        > instance.ttl
                    ):
                        instance.status = ServiceStatus.EXPIRED

                        expired.append(
                            (service_name, instance_id)
                        )

            for service_name, instance_id in expired:
                self.deregister(service_name, instance_id)

        logger.info("Expired %d instances", len(expired))

        return len(expired)

    # -----------------------------------------------------
    # Discovery
    # -----------------------------------------------------

    def discover(
        self,
        service_name: str,
        version: Optional[str] = None,
        metadata: Optional[dict[str, str]] = None
    ) -> list[ServiceInstance]:

        with self._lock:
            instances = list(
                self._instances.get(service_name, {}).values()
            )

            results = [
                instance
                for instance in instances
                if instance.status == ServiceStatus.HEALTHY
                and (
                    version is None
                    or instance.version == version
                )
                and (
                    metadata is None
                    or all(
                        instance.metadata.get(key) == value
                        for key, value in metadata.items()
                    )
                )
            ]

            return list(results)

    # -----------------------------------------------------
    # Load balancing
    # -----------------------------------------------------

    def select_round_robin(
        self,
        service_name: str,
        version: Optional[str] = None
    ) -> ServiceInstance:

        with self._lock:
            candidates = self.discover(
                service_name, version
            )

            if not candidates:
                raise NoHealthyInstanceError(
                    f"No healthy instances for {service_name}"
                )

            index = self._round_robin[service_name]
            selected = candidates[index % len(candidates)]

            self._round_robin[service_name] = index + 1

            return selected

    def select_weighted(
        self,
        service_name: str
    ) -> ServiceInstance:

        candidates = self.discover(service_name)

        if not candidates:
            raise NoHealthyInstanceError(service_name)

        # Weighted random selection favors instances with
        # greater configured capacity.
        return random.choices(
            candidates,
            weights=[item.weight for item in candidates],
            k=1
        )[0]

    # -----------------------------------------------------
    # Monitoring
    # -----------------------------------------------------

    def inventory(self) -> dict[str, dict[str, int]]:
        with self._lock:
            report = {}

            for service_name, instances in self._instances.items():
                counts = defaultdict(int)

                for instance in instances.values():
                    counts[instance.status.value] += 1

                report[service_name] = dict(counts)

            return report

    def events(self) -> list[dict[str, Any]]:
        with self._lock:
            return [dict(event) for event in self._events]

    def export_json(self) -> str:
        with self._lock:
            data = []

            for instances in self._instances.values():
                for instance in instances.values():
                    data.append({
                        "instance_id": instance.instance_id,
                        "service": instance.service_name,
                        "host": instance.host,
                        "port": instance.port,
                        "version": instance.version,
                        "status": instance.status.value,
                        "ttl": instance.ttl,
                        "weight": instance.weight,
                        "metadata": instance.metadata
                    })

            return json.dumps(data, indent=2)


# ---------------------------------------------------------
# Service registration and discovery client
# ---------------------------------------------------------

class DiscoveryClient:

    def __init__(self, registry: ServiceRegistry):
        self.registry = registry

    def resolve(
        self,
        service_name: str,
        version: Optional[str] = None
    ) -> str:

        instance = self.registry.select_round_robin(
            service_name, version
        )

        return f"http://{instance.host}:{instance.port}"


# ---------------------------------------------------------
# Demonstration
# ---------------------------------------------------------

def demonstration():

    registry = ServiceRegistry()

    print("\nSERVICE REGISTRATION")

    payment_1 = ServiceInstance(
        service_name="payment-service",
        host="10.0.1.10",
        port=8001,
        version="v1",
        ttl=60,
        weight=3,
        metadata={
            "region": "ap-south-1",
            "environment": "production"
        }
    )

    payment_2 = ServiceInstance(
        service_name="payment-service",
        host="10.0.1.11",
        port=8002,
        version="v1",
        ttl=60,
        weight=1,
        metadata={
            "region": "ap-south-1",
            "environment": "production"
        }
    )

    analytics = ServiceInstance(
        service_name="analytics-service",
        host="10.0.2.10",
        port=9000,
        version="v2",
        ttl=60,
        metadata={
            "region": "eu-west-1",
            "environment": "staging"
        }
    )

    id1 = registry.register(payment_1)
    id2 = registry.register(payment_2)
    registry.register(analytics)

    print("Registered payment instances:", id1, id2)

    print("\nSERVICE DISCOVERY")

    discovered = registry.discover(
        "payment-service",
        version="v1",
        metadata={"environment": "production"}
    )

    for instance in discovered:
        print(
            f"{instance.host}:{instance.port} "
            f"weight={instance.weight}"
        )

    print("\nROUND-ROBIN SELECTION")

    client = DiscoveryClient(registry)

    for _ in range(4):
        print(client.resolve("payment-service"))

    print("\nWEIGHTED SELECTION")

    for _ in range(5):
        instance = registry.select_weighted(
            "payment-service"
        )
        print(f"{instance.host}:{instance.port}")

    print("\nHEALTH MANAGEMENT")

    registry.update_health(
        "payment-service",
        id2,
        False
    )

    print(
        "Healthy payment instances:",
        len(registry.discover("payment-service"))
    )

    registry.update_health(
        "payment-service",
        id2,
        True
    )

    print("\nINSTANCE DRAINING")

    registry.drain("payment-service", id2)

    print(
        "Available instances:",
        len(registry.discover("payment-service"))
    )

    print("\nDEREGISTRATION")

    registry.deregister("payment-service", id2)

    print("\nREGISTRY INVENTORY")

    print(json.dumps(registry.inventory(), indent=2))

    print("\nREGISTRY EXPORT")

    print(registry.export_json())

    print("\nEVENT COUNT:", len(registry.events()))


# ---------------------------------------------------------
# Automated tests
# ---------------------------------------------------------

def run_tests():

    registry = ServiceRegistry()

    instance = ServiceInstance(
        service_name="test-service",
        host="127.0.0.1",
        port=8080,
        version="1.0",
        ttl=10
    )

    instance_id = registry.register(instance)

    assert len(registry.discover("test-service")) == 1

    registry.update_health(
        "test-service", instance_id, False
    )

    assert len(registry.discover("test-service")) == 0

    registry.update_health(
        "test-service", instance_id, True
    )

    assert len(registry.discover("test-service")) == 1

    registry.drain("test-service", instance_id)

    assert len(registry.discover("test-service")) == 0

    assert registry.deregister(
        "test-service", instance_id
    )

    assert not registry.deregister(
        "test-service", instance_id
    )

    try:
        registry.select_round_robin("test-service")
        raise AssertionError("Expected discovery failure")
    except NoHealthyInstanceError:
        pass

    try:
        ServiceInstance(
            "invalid", "localhost", 70000, "1.0"
        ).validate()
        raise AssertionError("Expected validation failure")
    except ValidationError:
        pass

    print("All automated tests passed.")


if __name__ == "__main__":
    run_tests()
    demonstration()
