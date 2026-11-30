#!/usr/bin/env python3
"""
Microservices: Service Boundaries and Communication

A self-contained microservices architecture simulator demonstrating:
- Service boundaries and bounded contexts
- API contracts and service ownership
- Synchronous HTTP-style communication
- Asynchronous event-driven communication
- Service discovery
- Timeouts, retries, circuit breakers and bulkheads
- Eventual consistency and the Saga pattern
- Idempotency and duplicate-event handling
- Distributed tracing and observability
- Failure isolation and health monitoring

Requires Python 3.10 or later.
Uses only the Python standard library.
"""

from __future__ import annotations

import json
import logging
import random
import time
import uuid

from collections import defaultdict, deque
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
logger = logging.getLogger("microservices")


# ============================================================
# 1. DOMAIN MODEL
# ============================================================

class ServiceStatus(Enum):
    HEALTHY = "healthy"
    DEGRADED = "degraded"
    UNAVAILABLE = "unavailable"


class CircuitState(Enum):
    CLOSED = "closed"
    OPEN = "open"
    HALF_OPEN = "half_open"


class OrderStatus(Enum):
    PENDING = "pending"
    PAYMENT_AUTHORIZED = "payment_authorized"
    INVENTORY_RESERVED = "inventory_reserved"
    COMPLETED = "completed"
    FAILED = "failed"


class EventType(Enum):
    ORDER_CREATED = "order.created"
    PAYMENT_AUTHORIZED = "payment.authorized"
    PAYMENT_FAILED = "payment.failed"
    INVENTORY_RESERVED = "inventory.reserved"
    INVENTORY_FAILED = "inventory.failed"
    ORDER_COMPLETED = "order.completed"
    ORDER_CANCELLED = "order.cancelled"


@dataclass(frozen=True)
class ServiceContract:
    name: str
    version: str
    endpoint: str
    owner: str
    timeout_seconds: float = 2.0

    def validate(self) -> None:
        if not self.name.strip():
            raise ValueError("Service name cannot be empty")
        if not self.version.startswith("v"):
            raise ValueError("Version must start with v")
        if not self.endpoint.startswith("/"):
            raise ValueError("Endpoint must start with /")
        if self.timeout_seconds <= 0:
            raise ValueError("Timeout must be positive")


@dataclass
class ServiceMetrics:
    requests: int = 0
    successes: int = 0
    failures: int = 0
    rejected: int = 0
    total_latency_ms: float = 0.0

    @property
    def success_rate(self) -> float:
        if self.requests == 0:
            return 0.0
        return self.successes / self.requests * 100

    @property
    def average_latency_ms(self) -> float:
        if self.successes == 0:
            return 0.0
        return self.total_latency_ms / self.successes


@dataclass
class ServiceInstance:
    contract: ServiceContract
    handler: Callable[[dict[str, Any]], dict[str, Any]]
    status: ServiceStatus = ServiceStatus.HEALTHY
    failure_probability: float = 0.0
    metrics: ServiceMetrics = field(default_factory=ServiceMetrics)

    def process(self, request: dict[str, Any]) -> dict[str, Any]:
        if self.status == ServiceStatus.UNAVAILABLE:
            raise ConnectionError(
                f"{self.contract.name} is unavailable"
            )

        if not 0 <= self.failure_probability <= 1:
            raise ValueError("Invalid failure probability")

        self.metrics.requests += 1
        start = time.perf_counter()

        if random.random() < self.failure_probability:
            self.metrics.failures += 1
            raise TimeoutError(
                f"{self.contract.name} simulated failure"
            )

        response = self.handler(request)

        latency = (time.perf_counter() - start) * 1000
        self.metrics.successes += 1
        self.metrics.total_latency_ms += latency

        return response


# ============================================================
# 2. SERVICE REGISTRY
# ============================================================

class ServiceRegistry:

    def __init__(self):
        self._services: dict[str, ServiceInstance] = {}

    def register(self, instance: ServiceInstance) -> None:
        instance.contract.validate()

        name = instance.contract.name

        if name in self._services:
            raise ValueError(f"Service already registered: {name}")

        self._services[name] = instance
        logger.info("Registered service: %s", name)

    def discover(self, name: str) -> ServiceInstance:
        service = self._services.get(name)

        if service is None:
            raise LookupError(f"Service not found: {name}")

        return service

    def unregister(self, name: str) -> None:
        if name not in self._services:
            raise LookupError(name)

        del self._services[name]

    def health_report(self) -> dict[str, str]:
        return {
            name: instance.status.value
            for name, instance in self._services.items()
        }


# ============================================================
# 3. CIRCUIT BREAKER
# ============================================================

class CircuitBreaker:

    def __init__(
        self,
        failure_threshold: int = 3,
        recovery_timeout: float = 5.0,
    ):
        if failure_threshold < 1:
            raise ValueError("Failure threshold must be positive")

        if recovery_timeout <= 0:
            raise ValueError("Recovery timeout must be positive")

        self.failure_threshold = failure_threshold
        self.recovery_timeout = recovery_timeout

        self.state = CircuitState.CLOSED
        self.failure_count = 0
        self.opened_at: float | None = None

    def allow_request(self) -> bool:

        if self.state == CircuitState.CLOSED:
            return True

        if self.state == CircuitState.OPEN:
            if (
                self.opened_at is not None
                and time.monotonic() - self.opened_at
                >= self.recovery_timeout
            ):
                self.state = CircuitState.HALF_OPEN
                logger.info("Circuit moved to HALF_OPEN")
                return True

            return False

        return True

    def record_success(self) -> None:
        self.failure_count = 0
        self.state = CircuitState.CLOSED
        self.opened_at = None

    def record_failure(self) -> None:
        self.failure_count += 1

        if self.failure_count >= self.failure_threshold:
            self.state = CircuitState.OPEN
            self.opened_at = time.monotonic()
            logger.warning("Circuit opened")


# ============================================================
# 4. SYNCHRONOUS COMMUNICATION
# ============================================================

class ServiceClient:

    def __init__(
        self,
        registry: ServiceRegistry,
        max_retries: int = 2,
        base_delay: float = 0.05,
    ):
        if max_retries < 0:
            raise ValueError("Retries cannot be negative")

        self.registry = registry
        self.max_retries = max_retries
        self.base_delay = base_delay
        self.breakers: dict[str, CircuitBreaker] = {}

    def call(
        self,
        service_name: str,
        request: dict[str, Any],
    ) -> dict[str, Any]:

        service = self.registry.discover(service_name)

        breaker = self.breakers.setdefault(
            service_name,
            CircuitBreaker(),
        )

        if not breaker.allow_request():
            service.metrics.rejected += 1
            raise ConnectionError(
                f"Circuit open for {service_name}"
            )

        last_error: Exception | None = None

        for attempt in range(self.max_retries + 1):
            try:
                response = service.process(request)
                breaker.record_success()

                return {
                    "status": "success",
                    "service": service_name,
                    "response": response,
                }

            except (TimeoutError, ConnectionError) as exc:
                last_error = exc
                breaker.record_failure()

                if breaker.state == CircuitState.OPEN:
                    break

                if attempt < self.max_retries:
                    delay = self.base_delay * (2 ** attempt)
                    time.sleep(delay)

        raise ConnectionError(
            f"Communication failed with {service_name}"
        ) from last_error


# ============================================================
# 5. ASYNCHRONOUS EVENT COMMUNICATION
# ============================================================

@dataclass(frozen=True)
class DomainEvent:
    event_id: str
    event_type: EventType
    aggregate_id: str
    payload: dict[str, Any]
    correlation_id: str
    occurred_at: float


class EventBus:

    def __init__(self):
        self.subscribers: dict[
            EventType,
            list[Callable[[DomainEvent], None]]
        ] = defaultdict(list)

        self.queue: deque[DomainEvent] = deque()
        self.processed_events: set[str] = set()

        self.dead_letter_queue: list[
            tuple[DomainEvent, str]
        ] = []

    def subscribe(
        self,
        event_type: EventType,
        handler: Callable[[DomainEvent], None],
    ) -> None:
        self.subscribers[event_type].append(handler)

    def publish(self, event: DomainEvent) -> None:
        self.queue.append(event)

    def process(self, max_events: int = 100) -> int:
        processed = 0

        while self.queue and processed < max_events:
            event = self.queue.popleft()

            if event.event_id in self.processed_events:
                logger.info("Duplicate event ignored")
                continue

            handlers = self.subscribers[event.event_type]
            failed = False

            for handler in handlers:
                try:
                    handler(event)
                except Exception as exc:
                    self.dead_letter_queue.append(
                        (event, str(exc))
                    )
                    failed = True
                    logger.exception(
                        "Event processing failed: %s",
                        event.event_id,
                    )
                    break

            if not failed:
                self.processed_events.add(event.event_id)

            processed += 1

        return processed


# ============================================================
# 6. INVENTORY SERVICE
# ============================================================

class InventoryService:

    def __init__(self):
        self.stock = {
            "LAPTOP": 10,
            "PHONE": 20,
            "TABLET": 5,
        }

        self.reservations: dict[str, tuple[str, int]] = {}

    def reserve(self, request: dict[str, Any]) -> dict[str, Any]:

        order_id = request["order_id"]
        product = request["product"]
        quantity = request["quantity"]

        if order_id in self.reservations:
            return {
                "reserved": True,
                "duplicate": True,
            }

        if product not in self.stock:
            raise ValueError("Unknown product")

        if quantity <= 0:
            raise ValueError("Quantity must be positive")

        if self.stock[product] < quantity:
            raise ValueError("Insufficient inventory")

        self.stock[product] -= quantity
        self.reservations[order_id] = (
            product,
            quantity,
        )

        return {
            "reserved": True,
            "order_id": order_id,
            "remaining_stock": self.stock[product],
        }

    def release(self, order_id: str) -> bool:

        reservation = self.reservations.pop(order_id, None)

        if reservation is None:
            return False

        product, quantity = reservation
        self.stock[product] += quantity

        return True


# ============================================================
# 7. PAYMENT SERVICE
# ============================================================

class PaymentService:

    def __init__(self):
        self.transactions: dict[str, dict[str, Any]] = {}

    def authorize(self, request: dict[str, Any]) -> dict[str, Any]:

        order_id = request["order_id"]

        if order_id in self.transactions:
            return self.transactions[order_id]

        amount = request["amount"]

        if amount <= 0:
            raise ValueError("Payment amount must be positive")

        if amount > 100000:
            raise ValueError("Transaction limit exceeded")

        result = {
            "authorized": True,
            "transaction_id": str(uuid.uuid4()),
            "order_id": order_id,
            "amount": amount,
        }

        self.transactions[order_id] = result

        return result

    def refund(self, order_id: str) -> bool:
        return self.transactions.pop(order_id, None) is not None


# ============================================================
# 8. ORDER SERVICE AND SAGA WORKFLOW
# ============================================================

@dataclass
class Order:
    order_id: str
    product: str
    quantity: int
    amount: float
    status: OrderStatus = OrderStatus.PENDING
    correlation_id: str = field(
        default_factory=lambda: str(uuid.uuid4())
    )


class OrderService:

    def __init__(
        self,
        client: ServiceClient,
        event_bus: EventBus,
        inventory: InventoryService,
        payment: PaymentService,
    ):
        self.client = client
        self.event_bus = event_bus
        self.inventory = inventory
        self.payment = payment

        self.orders: dict[str, Order] = {}

    def create_order(
        self,
        product: str,
        quantity: int,
        amount: float,
    ) -> Order:

        if quantity <= 0:
            raise ValueError("Quantity must be positive")

        if amount <= 0:
            raise ValueError("Amount must be positive")

        order = Order(
            order_id=str(uuid.uuid4()),
            product=product,
            quantity=quantity,
            amount=amount,
        )

        self.orders[order.order_id] = order

        self.event_bus.publish(
            DomainEvent(
                event_id=str(uuid.uuid4()),
                event_type=EventType.ORDER_CREATED,
                aggregate_id=order.order_id,
                payload={
                    "order_id": order.order_id,
                    "product": product,
                    "quantity": quantity,
                    "amount": amount,
                },
                correlation_id=order.correlation_id,
                occurred_at=time.time(),
            )
        )

        return order

    def process_order(self, order: Order) -> Order:

        payment_authorized = False
        inventory_reserved = False

        try:
            payment_result = self.client.call(
                "payment",
                {
                    "order_id": order.order_id,
                    "amount": order.amount,
                },
            )

            if not payment_result["response"]["authorized"]:
                raise RuntimeError("Payment declined")

            payment_authorized = True
            order.status = OrderStatus.PAYMENT_AUTHORIZED

            inventory_result = self.client.call(
                "inventory",
                {
                    "order_id": order.order_id,
                    "product": order.product,
                    "quantity": order.quantity,
                },
            )

            if not inventory_result["response"]["reserved"]:
                raise RuntimeError("Inventory reservation failed")

            inventory_reserved = True
            order.status = OrderStatus.INVENTORY_RESERVED

            order.status = OrderStatus.COMPLETED

            self.event_bus.publish(
                DomainEvent(
                    event_id=str(uuid.uuid4()),
                    event_type=EventType.ORDER_COMPLETED,
                    aggregate_id=order.order_id,
                    payload={"order_id": order.order_id},
                    correlation_id=order.correlation_id,
                    occurred_at=time.time(),
                )
            )

        except Exception:
            logger.exception(
                "Order workflow failed: %s",
                order.order_id,
            )

            # Compensating actions execute in reverse order.
            if inventory_reserved:
                self.inventory.release(order.order_id)

            if payment_authorized:
                self.payment.refund(order.order_id)

            order.status = OrderStatus.FAILED

        return order


# ============================================================
# 9. DISTRIBUTED TRACING
# ============================================================

@dataclass
class TraceSpan:
    trace_id: str
    span_id: str
    parent_span_id: str | None
    service: str
    operation: str
    started_at: float
    ended_at: float | None = None
    error: str | None = None


class Tracer:

    def __init__(self):
        self.spans: list[TraceSpan] = []

    def start_span(
        self,
        trace_id: str,
        service: str,
        operation: str,
        parent_span_id: str | None = None,
    ) -> TraceSpan:

        span = TraceSpan(
            trace_id=trace_id,
            span_id=str(uuid.uuid4()),
            parent_span_id=parent_span_id,
            service=service,
            operation=operation,
            started_at=time.perf_counter(),
        )

        self.spans.append(span)
        return span

    def finish(
        self,
        span: TraceSpan,
        error: str | None = None,
    ) -> None:
        span.ended_at = time.perf_counter()
        span.error = error

    def report(self) -> list[dict[str, Any]]:
        return [
            {
                "trace_id": span.trace_id,
                "span_id": span.span_id,
                "parent_span_id": span.parent_span_id,
                "service": span.service,
                "operation": span.operation,
                "duration_ms": (
                    (span.ended_at - span.started_at) * 1000
                    if span.ended_at is not None
                    else None
                ),
                "error": span.error,
            }
            for span in self.spans
        ]


# ============================================================
# 10. APPLICATION COMPOSITION
# ============================================================

def build_application():

    registry = ServiceRegistry()

    inventory = InventoryService()
    payment = PaymentService()

    registry.register(
        ServiceInstance(
            contract=ServiceContract(
                name="inventory",
                version="v1",
                endpoint="/api/v1/reservations",
                owner="Inventory Team",
            ),
            handler=inventory.reserve,
        )
    )

    registry.register(
        ServiceInstance(
            contract=ServiceContract(
                name="payment",
                version="v1",
                endpoint="/api/v1/payments",
                owner="Payments Team",
            ),
            handler=payment.authorize,
        )
    )

    client = ServiceClient(registry)
    event_bus = EventBus()

    order_service = OrderService(
        client,
        event_bus,
        inventory,
        payment,
    )

    return (
        registry,
        inventory,
        payment,
        order_service,
        event_bus,
    )


# ============================================================
# 11. EXECUTABLE DEMONSTRATION AND TESTS
# ============================================================

def main():

    (
        registry,
        inventory,
        payment,
        order_service,
        event_bus,
    ) = build_application()

    print("\nMICROSERVICES ARCHITECTURE SIMULATOR")
    print("=" * 55)

    print("\n1. Service discovery")

    print(json.dumps(
        registry.health_report(),
        indent=2,
    ))

    print("\n2. Successful order workflow")

    order = order_service.create_order(
        product="LAPTOP",
        quantity=2,
        amount=75000,
    )

    order_service.process_order(order)

    print("Order:", order.order_id)
    print("Status:", order.status.value)
    print("Inventory:", inventory.stock)

    assert order.status == OrderStatus.COMPLETED

    print("\n3. Failed order and compensation")

    failed_order = order_service.create_order(
        product="UNKNOWN_PRODUCT",
        quantity=1,
        amount=1000,
    )

    order_service.process_order(failed_order)

    print("Status:", failed_order.status.value)
    print("Payment exists:", failed_order.order_id in payment.transactions)

    assert failed_order.status == OrderStatus.FAILED
    assert failed_order.order_id not in payment.transactions

    print("\n4. Event-driven communication")

    received_events = []

    event_bus.subscribe(
        EventType.ORDER_COMPLETED,
        lambda event: received_events.append(
            event.aggregate_id
        ),
    )

    event_bus.process()

    print("Received completed orders:", received_events)

    print("\n5. Idempotent event processing")

    duplicate = DomainEvent(
        event_id="event-fixed-001",
        event_type=EventType.ORDER_CREATED,
        aggregate_id="order-fixed-001",
        payload={"order_id": "order-fixed-001"},
        correlation_id="trace-fixed-001",
        occurred_at=time.time(),
    )

    event_bus.publish(duplicate)
    event_bus.publish(duplicate)

    event_bus.subscribe(
        EventType.ORDER_CREATED,
        lambda event: print(
            "Handled:", event.event_id
        ),
    )

    event_bus.process()

    assert "event-fixed-001" in event_bus.processed_events

    print("\n6. Service failure and circuit breaker")

    payment_instance = registry.discover("payment")
    payment_instance.failure_probability = 1.0

    breaker = CircuitBreaker(failure_threshold=2)

    for _ in range(2):
        try:
            if breaker.allow_request():
                payment_instance.process({
                    "order_id": str(uuid.uuid4()),
                    "amount": 100,
                })
        except Exception:
            breaker.record_failure()

    print("Circuit state:", breaker.state.value)
    assert breaker.state == CircuitState.OPEN

    print("\n7. Distributed tracing")

    tracer = Tracer()
    trace_id = str(uuid.uuid4())

    parent = tracer.start_span(
        trace_id,
        "order",
        "create_order",
    )

    child = tracer.start_span(
        trace_id,
        "payment",
        "authorize_payment",
        parent.span_id,
    )

    tracer.finish(child)
    tracer.finish(parent)

    print(json.dumps(
        tracer.report(),
        indent=2,
    ))

    print("\n8. Service performance metrics")

    for name, instance in [
        ("inventory", registry.discover("inventory")),
        ("payment", payment_instance),
    ]:
        print(
            name,
            {
                "requests": instance.metrics.requests,
                "successes": instance.metrics.successes,
                "failures": instance.metrics.failures,
                "success_rate": round(
                    instance.metrics.success_rate,
                    2,
                ),
            },
        )

    print("\nAll demonstration assertions passed.")


if __name__ == "__main__":
    main()
