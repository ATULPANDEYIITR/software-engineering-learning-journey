from __future__ import annotations

import random
import time
import unittest
from collections import deque
from dataclasses import dataclass, field
from enum import Enum
from typing import Callable


class ComponentState(Enum):
    HEALTHY = "healthy"
    DEGRADED = "degraded"
    FAILED = "failed"
    RECOVERING = "recovering"


class CircuitState(Enum):
    CLOSED = "closed"
    OPEN = "open"
    HALF_OPEN = "half_open"


class FailureType(Enum):
    NONE = "none"
    TIMEOUT = "timeout"
    NETWORK = "network"
    OVERLOAD = "overload"
    INTERNAL = "internal"


class ServiceUnavailable(Exception):
    pass


class CircuitOpen(Exception):
    pass


@dataclass
class Component:
    name: str
    capacity: int
    latency_ms: float
    state: ComponentState = ComponentState.HEALTHY
    failure_type: FailureType = FailureType.NONE
    active_requests: int = 0
    successful_requests: int = 0
    failed_requests: int = 0

    def __post_init__(self):
        if not self.name or self.capacity <= 0 or self.latency_ms < 0:
            raise ValueError("Invalid component configuration")

    @property
    def available(self) -> bool:
        return self.state in {
            ComponentState.HEALTHY,
            ComponentState.DEGRADED,
        }

    def handle(self, request_id: str) -> dict:
        if not self.available:
            self.failed_requests += 1
            raise ServiceUnavailable(f"{self.name} is unavailable")

        if self.active_requests >= self.capacity:
            self.failed_requests += 1
            raise ServiceUnavailable(f"{self.name} capacity exceeded")

        self.active_requests += 1
        try:
            if self.failure_type != FailureType.NONE:
                self.failed_requests += 1
                raise ServiceUnavailable(
                    f"{self.name}: {self.failure_type.value}"
                )

            self.successful_requests += 1
            return {
                "request_id": request_id,
                "component": self.name,
                "latency_ms": self.latency_ms,
                "state": self.state.value,
            }
        finally:
            self.active_requests -= 1

    def simulate_failure(self, failure: FailureType):
        self.failure_type = failure
        self.state = (
            ComponentState.FAILED
            if failure != FailureType.NONE
            else ComponentState.HEALTHY
        )

    def recover(self):
        self.state = ComponentState.RECOVERING
        self.failure_type = FailureType.NONE
        self.state = ComponentState.HEALTHY


@dataclass
class CircuitBreaker:
    failure_threshold: int = 3
    recovery_timeout: float = 5.0
    state: CircuitState = CircuitState.CLOSED
    failures: int = 0
    opened_at: float | None = None

    def __post_init__(self):
        if self.failure_threshold <= 0 or self.recovery_timeout < 0:
            raise ValueError("Invalid circuit breaker configuration")

    def allow_request(self, now: float) -> bool:
        if self.state == CircuitState.CLOSED:
            return True

        if self.state == CircuitState.OPEN:
            if (
                self.opened_at is not None
                and now - self.opened_at >= self.recovery_timeout
            ):
                self.state = CircuitState.HALF_OPEN
                return True
            return False

        return True

    def record_success(self):
        self.failures = 0
        self.state = CircuitState.CLOSED
        self.opened_at = None

    def record_failure(self, now: float):
        self.failures += 1

        if self.state == CircuitState.HALF_OPEN or (
            self.failures >= self.failure_threshold
        ):
            self.state = CircuitState.OPEN
            self.opened_at = now


@dataclass
class RetryPolicy:
    max_attempts: int = 3
    base_delay: float = 0.1
    max_delay: float = 2.0
    jitter: bool = True

    def __post_init__(self):
        if self.max_attempts < 1:
            raise ValueError("At least one attempt is required")
        if self.base_delay < 0 or self.max_delay < self.base_delay:
            raise ValueError("Invalid retry delay configuration")

    def delay(self, attempt: int) -> float:
        value = min(
            self.max_delay,
            self.base_delay * (2 ** attempt),
        )
        return random.uniform(0, value) if self.jitter else value


@dataclass
class ServiceResponse:
    request_id: str
    success: bool
    mode: str
    component: str | None
    attempts: int
    message: str


class FaultTolerantService:
    def __init__(
        self,
        components: list[Component],
        retry_policy: RetryPolicy,
        breaker: CircuitBreaker,
    ):
        if not components:
            raise ValueError("At least one component is required")

        names = [component.name for component in components]
        if len(names) != len(set(names)):
            raise ValueError("Component names must be unique")

        self.components = components
        self.retry_policy = retry_policy
        self.breaker = breaker
        self.primary_index = 0
        self.request_count = 0
        self.failover_count = 0
        self.degraded_count = 0

    def _select_component(self) -> Component | None:
        count = len(self.components)

        for offset in range(count):
            index = (self.primary_index + offset) % count
            component = self.components[index]

            if component.available:
                if index != self.primary_index:
                    self.failover_count += 1
                    self.primary_index = index
                return component

        return None

    def process(
        self,
        request_id: str,
        now: float | None = None,
    ) -> ServiceResponse:
        if not request_id or not request_id.strip():
            raise ValueError("Request ID cannot be empty")

        now = time.monotonic() if now is None else now
        self.request_count += 1

        if not self.breaker.allow_request(now):
            return self._degrade(
                request_id,
                0,
                "Circuit breaker is open",
            )

        attempts = 0

        for attempt in range(self.retry_policy.max_attempts):
            component = self._select_component()

            if component is None:
                break

            attempts += 1

            try:
                result = component.handle(request_id)
                self.breaker.record_success()

                return ServiceResponse(
                    request_id=request_id,
                    success=True,
                    mode=(
                        "normal"
                        if component.state == ComponentState.HEALTHY
                        else "degraded"
                    ),
                    component=result["component"],
                    attempts=attempts,
                    message="Request processed successfully",
                )

            except ServiceUnavailable:
                self.breaker.record_failure(now)

                if attempt + 1 < self.retry_policy.max_attempts:
                    self.retry_policy.delay(attempt)

                if self.breaker.state == CircuitState.OPEN:
                    break

        return self._degrade(
            request_id,
            attempts,
            "Primary and available replicas could not process request",
        )

    def _degrade(
        self,
        request_id: str,
        attempts: int,
        message: str,
    ) -> ServiceResponse:
        self.degraded_count += 1

        # Graceful degradation preserves essential functionality.
        return ServiceResponse(
            request_id=request_id,
            success=True,
            mode="fallback",
            component=None,
            attempts=attempts,
            message=f"{message}; cached response or reduced functionality used",
        )

    def recover_all(self):
        for component in self.components:
            component.recover()

        self.breaker.record_success()
        self.primary_index = 0

    def report(self) -> dict:
        return {
            "total_requests": self.request_count,
            "failovers": self.failover_count,
            "degraded_responses": self.degraded_count,
            "circuit_state": self.breaker.state.value,
            "components": [
                {
                    "name": c.name,
                    "state": c.state.value,
                    "successes": c.successful_requests,
                    "failures": c.failed_requests,
                }
                for c in self.components
            ],
        }


class FaultToleranceTests(unittest.TestCase):
    def setUp(self):
        self.primary = Component("primary", 100, 20)
        self.replica = Component("replica", 100, 30)
        self.service = FaultTolerantService(
            [self.primary, self.replica],
            RetryPolicy(max_attempts=2, jitter=False),
            CircuitBreaker(failure_threshold=3, recovery_timeout=5),
        )

    def test_normal_processing(self):
        response = self.service.process("REQ-001", now=10)
        self.assertTrue(response.success)
        self.assertEqual(response.mode, "normal")

    def test_replica_failover(self):
        self.primary.simulate_failure(FailureType.NETWORK)
        response = self.service.process("REQ-002", now=10)
        self.assertTrue(response.success)
        self.assertEqual(response.component, "replica")
        self.assertGreaterEqual(self.service.failover_count, 1)

    def test_degraded_operation(self):
        self.primary.simulate_failure(FailureType.NETWORK)
        self.replica.simulate_failure(FailureType.NETWORK)
        response = self.service.process("REQ-003", now=10)
        self.assertEqual(response.mode, "fallback")

    def test_recovery(self):
        self.primary.simulate_failure(FailureType.INTERNAL)
        self.service.recover_all()
        response = self.service.process("REQ-004", now=20)
        self.assertEqual(response.mode, "normal")

    def test_invalid_request(self):
        with self.assertRaises(ValueError):
            self.service.process("")

    def test_capacity_limit(self):
        component = Component("limited", 1, 10)
        component.active_requests = 1
        with self.assertRaises(ServiceUnavailable):
            component.handle("REQ-005")
        component.active_requests = 0


def demonstration():
    print("FAULT TOLERANCE AND REDUNDANCY SIMULATION")
    print("=" * 55)

    primary = Component("primary-api", 100, 25)
    replica_one = Component("replica-east", 100, 30)
    replica_two = Component("replica-west", 100, 35)

    service = FaultTolerantService(
        [primary, replica_one, replica_two],
        RetryPolicy(max_attempts=2, base_delay=0.1),
        CircuitBreaker(failure_threshold=3, recovery_timeout=5),
    )

    scenarios = [
        ("REQ-100", "Normal operation"),
        ("REQ-101", "Primary failure"),
        ("REQ-102", "Multiple failures"),
        ("REQ-103", "Recovery"),
    ]

    for request_id, description in scenarios:
        print(f"\nScenario: {description}")

        if request_id == "REQ-101":
            primary.simulate_failure(FailureType.NETWORK)

        elif request_id == "REQ-102":
            replica_one.simulate_failure(FailureType.TIMEOUT)
            replica_two.simulate_failure(FailureType.OVERLOAD)

        elif request_id == "REQ-103":
            service.recover_all()

        response = service.process(request_id)

        print(f"Request: {response.request_id}")
        print(f"Successful: {response.success}")
        print(f"Mode: {response.mode}")
        print(f"Component: {response.component}")
        print(f"Attempts: {response.attempts}")
        print(f"Result: {response.message}")

    print("\nOPERATIONAL REPORT")
    for key, value in service.report().items():
        print(f"{key}: {value}")


if __name__ == "__main__":
    random.seed(42)
    demonstration()
    print("\nRUNNING VALIDATION TESTS")
    unittest.main(argv=["fault_tolerance.py"], exit=False)
