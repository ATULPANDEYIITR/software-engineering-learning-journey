#!/usr/bin/env python3
"""
Resilience Engineering: Timeouts, Retries, and Circuit Breakers.

A self-contained simulation of fault-tolerant service communication.
Python 3.10+; standard library only.
"""

from __future__ import annotations

import random
import threading
import time
import unittest
from dataclasses import dataclass, field
from enum import Enum
from typing import Callable, Optional, TypeVar


T = TypeVar("T")


class ServiceError(Exception):
    """Base exception for service communication failures."""


class TransientError(ServiceError):
    """A failure that may succeed when retried."""


class PermanentError(ServiceError):
    """A failure that should not be retried."""


class RequestTimeout(TransientError):
    """The remote operation exceeded its time limit."""


class CircuitOpenError(ServiceError):
    """The circuit breaker is preventing a request."""


class CircuitState(Enum):
    CLOSED = "CLOSED"
    OPEN = "OPEN"
    HALF_OPEN = "HALF_OPEN"


@dataclass(frozen=True)
class RetryPolicy:
    max_attempts: int = 3
    initial_delay: float = 0.05
    max_delay: float = 1.0
    multiplier: float = 2.0
    jitter: float = 0.1
    timeout: float = 1.0

    def __post_init__(self):
        if self.max_attempts < 1:
            raise ValueError("max_attempts must be at least 1")
        if self.initial_delay < 0 or self.max_delay < 0:
            raise ValueError("Retry delays cannot be negative")
        if self.multiplier < 1:
            raise ValueError("multiplier must be at least 1")
        if not 0 <= self.jitter <= 1:
            raise ValueError("jitter must be between 0 and 1")
        if self.timeout <= 0:
            raise ValueError("timeout must be positive")


@dataclass
class CircuitBreaker:
    failure_threshold: int = 3
    recovery_timeout: float = 5.0
    half_open_max_calls: int = 1

    state: CircuitState = field(default=CircuitState.CLOSED, init=False)
    failures: int = field(default=0, init=False)
    opened_at: Optional[float] = field(default=None, init=False)
    half_open_calls: int = field(default=0, init=False)
    lock: threading.Lock = field(default_factory=threading.Lock, init=False)

    def __post_init__(self):
        if self.failure_threshold < 1:
            raise ValueError("failure_threshold must be positive")
        if self.recovery_timeout < 0:
            raise ValueError("recovery_timeout cannot be negative")
        if self.half_open_max_calls < 1:
            raise ValueError("half_open_max_calls must be positive")

    def allow_request(self, now: Optional[float] = None) -> bool:
        current = time.monotonic() if now is None else now

        with self.lock:
            if self.state == CircuitState.CLOSED:
                return True

            if self.state == CircuitState.OPEN:
                if current - self.opened_at < self.recovery_timeout:
                    return False

                self.state = CircuitState.HALF_OPEN
                self.half_open_calls = 0

            if self.state == CircuitState.HALF_OPEN:
                if self.half_open_calls >= self.half_open_max_calls:
                    return False

                self.half_open_calls += 1
                return True

            return False

    def record_success(self):
        with self.lock:
            self.failures = 0
            self.half_open_calls = 0
            self.opened_at = None
            self.state = CircuitState.CLOSED

    def record_failure(self, now: Optional[float] = None):
        current = time.monotonic() if now is None else now

        with self.lock:
            if self.state == CircuitState.HALF_OPEN:
                self.state = CircuitState.OPEN
                self.opened_at = current
                self.half_open_calls = 0
                return

            self.failures += 1

            if self.failures >= self.failure_threshold:
                self.state = CircuitState.OPEN
                self.opened_at = current

    def snapshot(self) -> dict:
        with self.lock:
            return {
                "state": self.state.value,
                "failures": self.failures,
                "opened_at": self.opened_at,
                "half_open_calls": self.half_open_calls,
            }


@dataclass
class ExecutionResult:
    success: bool
    attempts: int
    value: Optional[object] = None
    error: Optional[str] = None
    elapsed: float = 0.0


class ResilientClient:
    def __init__(
        self,
        retry_policy: RetryPolicy,
        circuit_breaker: CircuitBreaker,
        sleep: Callable[[float], None] = time.sleep,
        clock: Callable[[], float] = time.monotonic,
        random_source: Callable[[], float] = random.random,
    ):
        self.retry_policy = retry_policy
        self.breaker = circuit_breaker
        self.sleep = sleep
        self.clock = clock
        self.random_source = random_source

    def _delay(self, attempt: int) -> float:
        base = min(
            self.retry_policy.initial_delay
            * self.retry_policy.multiplier ** (attempt - 1),
            self.retry_policy.max_delay,
        )
        variation = (
            base * self.retry_policy.jitter
            * (2 * self.random_source() - 1)
        )
        return max(0.0, base + variation)

    def execute(
        self,
        operation: Callable[[], T],
        timeout: Optional[float] = None,
    ) -> ExecutionResult:
        started = self.clock()
        limit = self.retry_policy.timeout if timeout is None else timeout

        if limit <= 0:
            raise ValueError("Request timeout must be positive")

        if not self.breaker.allow_request():
            return ExecutionResult(
                success=False,
                attempts=0,
                error="Circuit is OPEN or has no available probe capacity",
                elapsed=self.clock() - started,
            )

        attempts = 0

        while attempts < self.retry_policy.max_attempts:
            attempts += 1

            try:
                # A synchronous operation is measured after completion.
                # For enforceable timeouts, use a cancellable asynchronous
                # transport such as asyncio or an HTTP client's timeout.
                attempt_started = self.clock()
                value = operation()
                elapsed_attempt = self.clock() - attempt_started

                if elapsed_attempt > limit:
                    raise RequestTimeout(
                        f"Operation exceeded {limit:.3f} seconds"
                    )

                self.breaker.record_success()

                return ExecutionResult(
                    success=True,
                    attempts=attempts,
                    value=value,
                    elapsed=self.clock() - started,
                )

            except TransientError as exc:
                self.breaker.record_failure()

                if attempts >= self.retry_policy.max_attempts:
                    return ExecutionResult(
                        success=False,
                        attempts=attempts,
                        error=str(exc),
                        elapsed=self.clock() - started,
                    )

                if self.breaker.state == CircuitState.OPEN:
                    return ExecutionResult(
                        success=False,
                        attempts=attempts,
                        error="Circuit opened during retry sequence",
                        elapsed=self.clock() - started,
                    )

                self.sleep(self._delay(attempts))

            except PermanentError as exc:
                return ExecutionResult(
                    success=False,
                    attempts=attempts,
                    error=str(exc),
                    elapsed=self.clock() - started,
                )

            except Exception as exc:
                # Unknown errors are not automatically classified as
                # transient. Fail safely without an uncontrolled retry.
                return ExecutionResult(
                    success=False,
                    attempts=attempts,
                    error=f"Unexpected error: {type(exc).__name__}: {exc}",
                    elapsed=self.clock() - started,
                )

        return ExecutionResult(
            success=False,
            attempts=attempts,
            error="Retry limit exhausted",
            elapsed=self.clock() - started,
        )


class PaymentService:
    """Demonstrates transient and permanent payment-service failures."""

    def __init__(self):
        self.remaining_failures = 2
        self.processed_keys: set[str] = set()

    def charge(self, idempotency_key: str, amount: float) -> dict:
        if not idempotency_key:
            raise PermanentError("Idempotency key is required")

        if amount <= 0:
            raise PermanentError("Payment amount must be positive")

        # The key prevents duplicate effects if the transport is retried.
        if idempotency_key in self.processed_keys:
            return {"status": "already_processed", "amount": amount}

        if self.remaining_failures > 0:
            self.remaining_failures -= 1
            raise TransientError("Payment service temporarily unavailable")

        self.processed_keys.add(idempotency_key)

        return {
            "status": "processed",
            "amount": amount,
            "transaction_key": idempotency_key,
        }


class ResilienceTests(unittest.TestCase):
    def test_retry_success(self):
        breaker = CircuitBreaker(failure_threshold=5)
        policy = RetryPolicy(
            max_attempts=3,
            initial_delay=0,
            jitter=0,
        )
        client = ResilientClient(policy, breaker, sleep=lambda _: None)

        calls = {"count": 0}

        def operation():
            calls["count"] += 1
            if calls["count"] < 3:
                raise TransientError("Temporary failure")
            return "OK"

        result = client.execute(operation)

        self.assertTrue(result.success)
        self.assertEqual(result.attempts, 3)
        self.assertEqual(result.value, "OK")

    def test_permanent_failure_not_retried(self):
        client = ResilientClient(
            RetryPolicy(max_attempts=3),
            CircuitBreaker(),
            sleep=lambda _: None,
        )

        result = client.execute(
            lambda: (_ for _ in ()).throw(
                PermanentError("Invalid request")
            )
        )

        self.assertFalse(result.success)
        self.assertEqual(result.attempts, 1)

    def test_circuit_opens(self):
        breaker = CircuitBreaker(failure_threshold=2)

        breaker.record_failure(now=10)
        breaker.record_failure(now=10)

        self.assertEqual(breaker.state, CircuitState.OPEN)
        self.assertFalse(breaker.allow_request(now=11))

    def test_half_open_recovery(self):
        breaker = CircuitBreaker(
            failure_threshold=1,
            recovery_timeout=5,
        )

        breaker.record_failure(now=10)

        self.assertTrue(breaker.allow_request(now=15))
        self.assertEqual(breaker.state, CircuitState.HALF_OPEN)

        breaker.record_success()

        self.assertEqual(breaker.state, CircuitState.CLOSED)

    def test_retry_policy_validation(self):
        with self.assertRaises(ValueError):
            RetryPolicy(max_attempts=0)


def main():
    print("=" * 65)
    print("RESILIENCE ENGINEERING SIMULATION")
    print("=" * 65)

    payment_service = PaymentService()

    policy = RetryPolicy(
        max_attempts=4,
        initial_delay=0.05,
        max_delay=0.5,
        multiplier=2,
        jitter=0.1,
        timeout=2,
    )

    breaker = CircuitBreaker(
        failure_threshold=5,
        recovery_timeout=3,
        half_open_max_calls=1,
    )

    client = ResilientClient(policy, breaker)

    result = client.execute(
        lambda: payment_service.charge(
            "PAYMENT-2026-001",
            1500.00,
        )
    )

    print("\nPayment execution:")
    print(f"Success: {result.success}")
    print(f"Attempts: {result.attempts}")
    print(f"Result: {result.value}")
    print(f"Error: {result.error}")
    print(f"Circuit: {breaker.snapshot()}")

    # Permanent failures should not be retried.
    invalid = client.execute(
        lambda: payment_service.charge("", -100)
    )
    print("\nInvalid payment:")
    print(invalid)

    # Demonstrate circuit opening and recovery.
    test_breaker = CircuitBreaker(
        failure_threshold=2,
        recovery_timeout=1,
    )

    test_breaker.record_failure()
    test_breaker.record_failure()

    print("\nCircuit after repeated failures:")
    print(test_breaker.snapshot())

    # A test-only clock value demonstrates recovery without waiting.
    print(
        "Recovery probe allowed:",
        test_breaker.allow_request(
            now=test_breaker.opened_at + 1
        ),
    )

    test_breaker.record_success()
    print("Circuit after successful probe:", test_breaker.snapshot())

    print("\nRunning automated tests:")
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(
        ResilienceTests
    )
    result_tests = unittest.TextTestRunner(verbosity=2).run(suite)

    if not result_tests.wasSuccessful():
        raise SystemExit(1)


if __name__ == "__main__":
    main()
