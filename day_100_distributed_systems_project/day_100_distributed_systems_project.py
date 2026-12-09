#!/usr/bin/env python3
"""
Distributed Systems Project
Multi-service application with:
- API gateway
- Order service
- Inventory service
- Payment service
- Event broker
- Transactional outbox and inbox
- Saga orchestration
- Idempotency
- Retry and dead-letter handling
- Service health monitoring
- Eventual consistency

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

from collections import defaultdict, deque
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any, Callable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
logger = logging.getLogger("distributed-system")


# ---------------------------------------------------------
# Domain types
# ---------------------------------------------------------

class OrderStatus(str, Enum):
    PENDING = "PENDING"
    CONFIRMED = "CONFIRMED"
    CANCELLED = "CANCELLED"


class PaymentStatus(str, Enum):
    PENDING = "PENDING"
    COMPLETED = "COMPLETED"
    REFUNDED = "REFUNDED"
    FAILED = "FAILED"


class EventStatus(str, Enum):
    PENDING = "PENDING"
    PUBLISHED = "PUBLISHED"
    FAILED = "FAILED"


@dataclass(frozen=True)
class Event:
    event_id: str
    event_type: str
    aggregate_id: str
    payload: dict[str, Any]
    created_at: str = field(
        default_factory=lambda: datetime.now(timezone.utc).isoformat()
    )


@dataclass
class Order:
    order_id: str
    customer_id: str
    product_id: str
    quantity: int
    amount: int
    status: OrderStatus = OrderStatus.PENDING
    created_at: str = field(
        default_factory=lambda: datetime.now(timezone.utc).isoformat()
    )


@dataclass
class Payment:
    payment_id: str
    order_id: str
    amount: int
    status: PaymentStatus


@dataclass
class OutboxRecord:
    event: Event
    status: EventStatus = EventStatus.PENDING
    attempts: int = 0


# ---------------------------------------------------------
# Exceptions
# ---------------------------------------------------------

class DistributedSystemError(Exception):
    pass


class ValidationError(DistributedSystemError):
    pass


class NotFoundError(DistributedSystemError):
    pass


class ConflictError(DistributedSystemError):
    pass


class ServiceUnavailable(DistributedSystemError):
    pass


# ---------------------------------------------------------
# Event broker
# ---------------------------------------------------------

class EventBroker:
    """
    In-memory event broker.

    A production implementation would use Kafka, RabbitMQ,
    NATS, or another durable message broker.
    """

    def __init__(self):
        self.subscribers: dict[str, list[Callable]] = defaultdict(list)
        self.messages: deque[Event] = deque()
        self.dead_letters: list[dict[str, Any]] = []
        self.processed: set[str] = set()
        self.lock = threading.RLock()

    def subscribe(self, event_type: str, handler: Callable):
        with self.lock:
            self.subscribers[event_type].append(handler)

    def publish(self, event: Event):
        with self.lock:
            self.messages.append(event)

    def consume(self, max_attempts: int = 3):
        """
        At-least-once delivery simulation.

        Consumers must be idempotent because a failed handler
        may receive the same event again.
        """

        processed_count = 0

        while True:
            with self.lock:
                if not self.messages:
                    break
                event = self.messages.popleft()

            if event.event_id in self.processed:
                continue

            handlers = self.subscribers.get(event.event_type, [])
            failed = False

            for handler in handlers:
                for attempt in range(1, max_attempts + 1):
                    try:
                        handler(event)
                        break
                    except Exception as exc:
                        logger.warning(
                            "Handler failure event=%s attempt=%s error=%s",
                            event.event_id,
                            attempt,
                            exc,
                        )

                        if attempt == max_attempts:
                            failed = True
                            self.dead_letters.append({
                                "event_id": event.event_id,
                                "event_type": event.event_type,
                                "error": str(exc),
                                "attempts": attempt,
                            })

            if not failed:
                with self.lock:
                    self.processed.add(event.event_id)
                processed_count += 1

        return processed_count


# ---------------------------------------------------------
# Base service
# ---------------------------------------------------------

class BaseService:

    def __init__(self, name: str, broker: EventBroker):
        self.name = name
        self.broker = broker
        self.available = True
        self.lock = threading.RLock()
        self.outbox: list[OutboxRecord] = []
        self.inbox: set[str] = set()

    def check_available(self):
        if not self.available:
            raise ServiceUnavailable(
                f"Service {self.name} is unavailable"
            )

    def create_event(
        self,
        event_type: str,
        aggregate_id: str,
        payload: dict[str, Any],
    ) -> Event:
        event = Event(
            event_id=str(uuid.uuid4()),
            event_type=event_type,
            aggregate_id=aggregate_id,
            payload=payload,
        )

        self.outbox.append(OutboxRecord(event))
        return event

    def publish_outbox(self):
        """
        Simulates the transactional outbox relay.

        The database transaction that creates the business
        record should also persist its outbox event.
        """

        self.check_available()

        for record in self.outbox:
            if record.status == EventStatus.PUBLISHED:
                continue

            record.attempts += 1

            try:
                self.broker.publish(record.event)
                record.status = EventStatus.PUBLISHED
            except Exception:
                record.status = EventStatus.FAILED
                logger.exception("Outbox publishing failed")


# ---------------------------------------------------------
# Inventory service
# ---------------------------------------------------------

class InventoryService(BaseService):

    def __init__(self, broker: EventBroker):
        super().__init__("inventory-service", broker)
        self.stock = {
            "LAPTOP": 10,
            "PHONE": 20,
            "TABLET": 15,
        }
        self.reservations: dict[str, dict] = {}

    def reserve(
        self,
        order_id: str,
        product_id: str,
        quantity: int,
    ):
        self.check_available()

        with self.lock:
            existing = self.reservations.get(order_id)

            if existing:
                return existing

            available = self.stock.get(product_id)

            if available is None:
                raise NotFoundError("Product does not exist")

            if quantity <= 0:
                raise ValidationError("Quantity must be positive")

            if available < quantity:
                raise ConflictError("Insufficient inventory")

            self.stock[product_id] -= quantity

            reservation = {
                "order_id": order_id,
                "product_id": product_id,
                "quantity": quantity,
                "status": "RESERVED",
            }

            self.reservations[order_id] = reservation

            self.create_event(
                "InventoryReserved",
                order_id,
                reservation.copy(),
            )

            return reservation

    def release(self, order_id: str):
        self.check_available()

        with self.lock:
            reservation = self.reservations.get(order_id)

            if not reservation:
                return False

            if reservation["status"] == "RELEASED":
                return False

            self.stock[reservation["product_id"]] += (
                reservation["quantity"]
            )

            reservation["status"] = "RELEASED"

            self.create_event(
                "InventoryReleased",
                order_id,
                reservation.copy(),
            )

            return True


# ---------------------------------------------------------
# Payment service
# ---------------------------------------------------------

class PaymentService(BaseService):

    def __init__(self, broker: EventBroker):
        super().__init__("payment-service", broker)
        self.payments: dict[str, Payment] = {}
        self.payment_by_order: dict[str, str] = {}
        self.refunds: set[str] = set()

    def charge(self, order_id: str, amount: int):
        self.check_available()

        if amount <= 0:
            raise ValidationError("Payment amount must be positive")

        with self.lock:
            existing_id = self.payment_by_order.get(order_id)

            if existing_id:
                existing = self.payments[existing_id]

                if existing.amount != amount:
                    raise ConflictError(
                        "Idempotency key reused with different amount"
                    )

                return existing

            # Simulated payment-provider failure.
            if random.random() < 0.0:
                raise ServiceUnavailable("Payment provider unavailable")

            payment = Payment(
                payment_id=str(uuid.uuid4()),
                order_id=order_id,
                amount=amount,
                status=PaymentStatus.COMPLETED,
            )

            self.payments[payment.payment_id] = payment
            self.payment_by_order[order_id] = payment.payment_id

            self.create_event(
                "PaymentCompleted",
                order_id,
                asdict(payment),
            )

            return payment

    def refund(self, order_id: str):
        self.check_available()

        with self.lock:
            payment_id = self.payment_by_order.get(order_id)

            if not payment_id:
                return False

            payment = self.payments[payment_id]

            if payment.status == PaymentStatus.REFUNDED:
                return False

            if payment.status != PaymentStatus.COMPLETED:
                raise ConflictError("Payment cannot be refunded")

            payment.status = PaymentStatus.REFUNDED
            self.refunds.add(order_id)

            self.create_event(
                "PaymentRefunded",
                order_id,
                asdict(payment),
            )

            return True


# ---------------------------------------------------------
# Order service
# ---------------------------------------------------------

class OrderService(BaseService):

    def __init__(
        self,
        broker: EventBroker,
        inventory: InventoryService,
        payment: PaymentService,
    ):
        super().__init__("order-service", broker)

        self.inventory = inventory
        self.payment = payment

        self.orders: dict[str, Order] = {}
        self.idempotency_keys: dict[str, str] = {}

        self.prices = {
            "LAPTOP": 75000,
            "PHONE": 25000,
            "TABLET": 35000,
        }

    def create_order(
        self,
        customer_id: str,
        product_id: str,
        quantity: int,
        idempotency_key: str,
    ):
        self.check_available()

        if not customer_id.strip():
            raise ValidationError("Customer ID is required")

        if not idempotency_key.strip():
            raise ValidationError("Idempotency key is required")

        if quantity <= 0 or quantity > 100:
            raise ValidationError("Quantity must be between 1 and 100")

        if product_id not in self.prices:
            raise NotFoundError("Unknown product")

        with self.lock:
            if idempotency_key in self.idempotency_keys:
                return self.orders[
                    self.idempotency_keys[idempotency_key]
                ]

            order_id = str(uuid.uuid4())

            order = Order(
                order_id=order_id,
                customer_id=customer_id,
                product_id=product_id,
                quantity=quantity,
                amount=self.prices[product_id] * quantity,
            )

            self.orders[order_id] = order
            self.idempotency_keys[idempotency_key] = order_id

            self.create_event(
                "OrderCreated",
                order_id,
                asdict(order),
            )

            return order

    def process_order(self, order_id: str):
        self.check_available()

        order = self.orders.get(order_id)

        if not order:
            raise NotFoundError("Order does not exist")

        if order.status != OrderStatus.PENDING:
            return order

        inventory_reserved = False

        try:
            self.inventory.reserve(
                order.order_id,
                order.product_id,
                order.quantity,
            )

            inventory_reserved = True

            self.payment.charge(
                order.order_id,
                order.amount,
            )

            order.status = OrderStatus.CONFIRMED

            self.create_event(
                "OrderConfirmed",
                order.order_id,
                asdict(order),
            )

        except Exception:
            logger.exception(
                "Order processing failed: %s",
                order.order_id,
            )

            # Saga compensation.
            try:
                self.payment.refund(order.order_id)
            except Exception:
                logger.exception("Payment compensation failed")

            if inventory_reserved:
                try:
                    self.inventory.release(order.order_id)
                except Exception:
                    logger.exception("Inventory compensation failed")

            order.status = OrderStatus.CANCELLED

            self.create_event(
                "OrderCancelled",
                order.order_id,
                asdict(order),
            )

        return order


# ---------------------------------------------------------
# API gateway
# ---------------------------------------------------------

class APIGateway:

    def __init__(self, order_service: OrderService):
        self.order_service = order_service
        self.rate_limits: dict[str, deque] = defaultdict(deque)
        self.lock = threading.Lock()

    def check_rate_limit(
        self,
        client_id: str,
        limit: int = 10,
        window_seconds: int = 60,
    ):
        now = time.monotonic()

        with self.lock:
            requests = self.rate_limits[client_id]

            while requests and now - requests[0] >= window_seconds:
                requests.popleft()

            if len(requests) >= limit:
                raise ConflictError("Rate limit exceeded")

            requests.append(now)

    def submit_order(self, request: dict[str, Any]):
        required = {
            "customer_id",
            "product_id",
            "quantity",
            "idempotency_key",
            "client_id",
        }

        if not isinstance(request, dict):
            raise ValidationError("Request must be an object")

        missing = required - request.keys()

        if missing:
            raise ValidationError(
                f"Missing fields: {sorted(missing)}"
            )

        self.check_rate_limit(request["client_id"])

        return self.order_service.create_order(
            customer_id=request["customer_id"],
            product_id=request["product_id"],
            quantity=request["quantity"],
            idempotency_key=request["idempotency_key"],
        )


# ---------------------------------------------------------
# Service registry and health monitoring
# ---------------------------------------------------------

class ServiceRegistry:

    def __init__(self):
        self.services: dict[str, BaseService] = {}

    def register(self, service: BaseService):
        if service.name in self.services:
            raise ConflictError("Duplicate service registration")

        self.services[service.name] = service

    def health(self):
        return {
            name: {
                "status": (
                    "UP" if service.available else "DOWN"
                ),
                "outbox_pending": sum(
                    record.status != EventStatus.PUBLISHED
                    for record in service.outbox
                ),
            }
            for name, service in self.services.items()
        }


# ---------------------------------------------------------
# Distributed application
# ---------------------------------------------------------

class DistributedApplication:

    def __init__(self):
        self.broker = EventBroker()

        self.inventory = InventoryService(self.broker)
        self.payment = PaymentService(self.broker)

        self.orders = OrderService(
            self.broker,
            self.inventory,
            self.payment,
        )

        self.gateway = APIGateway(self.orders)

        self.registry = ServiceRegistry()

        for service in (
            self.inventory,
            self.payment,
            self.orders,
        ):
            self.registry.register(service)

    def publish_all(self):
        for service in self.registry.services.values():
            service.publish_outbox()

    def process_events(self):
        self.publish_all()
        return self.broker.consume()

    def shutdown(self):
        for service in self.registry.services.values():
            service.available = False


# ---------------------------------------------------------
# Demonstration and assertions
# ---------------------------------------------------------

def main():
    app = DistributedApplication()

    logger.info("Starting distributed application")

    request = {
        "customer_id": "CUSTOMER-1001",
        "product_id": "LAPTOP",
        "quantity": 2,
        "idempotency_key": "ORDER-REQUEST-001",
        "client_id": "CLIENT-01",
    }

    order = app.gateway.submit_order(request)

    # Repeated request must not create another order.
    duplicate = app.gateway.submit_order(request)

    assert order.order_id == duplicate.order_id

    result = app.orders.process_order(order.order_id)

    assert result.status == OrderStatus.CONFIRMED

    app.process_events()

    # Display current system state.
    print("\nORDER")
    print(json.dumps(asdict(result), indent=2, default=str))

    print("\nINVENTORY")
    print(json.dumps(app.inventory.stock, indent=2))

    print("\nPAYMENTS")
    print(json.dumps(
        {
            key: asdict(value)
            for key, value in app.payment.payments.items()
        },
        indent=2,
        default=str,
    ))

    print("\nSERVICE HEALTH")
    print(json.dumps(app.registry.health(), indent=2))

    # Insufficient inventory must trigger compensation.
    failed_order = app.gateway.submit_order({
        "customer_id": "CUSTOMER-1002",
        "product_id": "LAPTOP",
        "quantity": 100,
        "idempotency_key": "ORDER-REQUEST-002",
        "client_id": "CLIENT-02",
    })

    failed_result = app.orders.process_order(
        failed_order.order_id
    )

    assert failed_result.status == OrderStatus.CANCELLED

    print("\nFAILED ORDER")
    print(failed_result.status.value)

    # Verify idempotent inventory release.
    assert app.inventory.release("UNKNOWN-ORDER") is False

    print("\nDEAD LETTER EVENTS")
    print(json.dumps(app.broker.dead_letters, indent=2))

    print("\nDISTRIBUTED SYSTEM EXECUTION COMPLETED")


if __name__ == "__main__":
    main()
