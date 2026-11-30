#!/usr/bin/env python3
"""
Event-Driven Architecture: Events, Producers, and Consumers

A self-contained event-processing system demonstrating:
- Event producers and immutable event envelopes
- Event broker and topic-based routing
- Multiple asynchronous consumers
- Publish-subscribe messaging
- Event validation and serialization
- Idempotent processing and duplicate detection
- Retry policies and dead-letter queues
- Consumer groups and event filtering
- Event ordering and correlation identifiers
- Observability and operational metrics

Requires Python 3.10+.
Uses only the Python standard library.
"""

from __future__ import annotations

import asyncio
import json
import logging
import time
import uuid

from collections import defaultdict, deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any, Callable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(message)s",
)
logger = logging.getLogger("event_architecture")


# ============================================================
# 1. DOMAIN TYPES
# ============================================================

class EventType(str, Enum):
    ORDER_CREATED = "order.created"
    PAYMENT_COMPLETED = "payment.completed"
    INVENTORY_RESERVED = "inventory.reserved"
    ORDER_CANCELLED = "order.cancelled"


class EventStatus(str, Enum):
    PUBLISHED = "published"
    PROCESSING = "processing"
    PROCESSED = "processed"
    FAILED = "failed"
    DEAD_LETTERED = "dead_lettered"


class EventValidationError(ValueError):
    pass


class EventProcessingError(RuntimeError):
    pass


@dataclass(frozen=True, slots=True)
class Event:
    event_id: str
    event_type: EventType
    producer: str
    aggregate_id: str
    payload: dict[str, Any]
    occurred_at: str
    correlation_id: str
    version: int = 1

    @classmethod
    def create(
        cls,
        event_type: EventType,
        producer: str,
        aggregate_id: str,
        payload: dict[str, Any],
        correlation_id: str | None = None,
    ) -> Event:

        if not producer.strip():
            raise EventValidationError("Producer cannot be empty")

        if not aggregate_id.strip():
            raise EventValidationError("Aggregate ID cannot be empty")

        if not isinstance(payload, dict):
            raise EventValidationError("Payload must be a dictionary")

        # JSON round-trip prevents non-serializable event payloads.
        try:
            safe_payload = json.loads(
                json.dumps(payload, allow_nan=False)
            )
        except (TypeError, ValueError) as exc:
            raise EventValidationError(
                f"Invalid event payload: {exc}"
            ) from exc

        return cls(
            event_id=str(uuid.uuid4()),
            event_type=event_type,
            producer=producer,
            aggregate_id=aggregate_id,
            payload=safe_payload,
            occurred_at=datetime.now(timezone.utc).isoformat(),
            correlation_id=correlation_id or str(uuid.uuid4()),
        )

    def serialize(self) -> str:
        return json.dumps({
            "event_id": self.event_id,
            "event_type": self.event_type.value,
            "producer": self.producer,
            "aggregate_id": self.aggregate_id,
            "payload": self.payload,
            "occurred_at": self.occurred_at,
            "correlation_id": self.correlation_id,
            "version": self.version,
        })

    @classmethod
    def deserialize(cls, raw: str) -> Event:
        try:
            data = json.loads(raw)

            return cls(
                event_id=data["event_id"],
                event_type=EventType(data["event_type"]),
                producer=data["producer"],
                aggregate_id=data["aggregate_id"],
                payload=data["payload"],
                occurred_at=data["occurred_at"],
                correlation_id=data["correlation_id"],
                version=data["version"],
            )
        except (ValueError, KeyError, TypeError) as exc:
            raise EventValidationError(
                f"Cannot deserialize event: {exc}"
            ) from exc


# ============================================================
# 2. EVENT PROCESSING CONTEXT
# ============================================================

@dataclass
class ProcessingResult:
    consumer: str
    event_id: str
    status: EventStatus
    attempts: int
    message: str


@dataclass
class BrokerMetrics:
    published: int = 0
    processed: int = 0
    failed: int = 0
    duplicates: int = 0
    retries: int = 0
    dead_lettered: int = 0


@dataclass
class DeadLetter:
    event: Event
    consumer: str
    attempts: int
    reason: str
    failed_at: float = field(default_factory=time.time)


# ============================================================
# 3. CONSUMER IMPLEMENTATION
# ============================================================

class Consumer:
    def __init__(
        self,
        name: str,
        subscribed_events: set[EventType],
        handler: Callable[[Event], Any],
        max_retries: int = 3,
    ):
        if not name.strip():
            raise ValueError("Consumer name cannot be empty")

        if max_retries < 0:
            raise ValueError("Retry count cannot be negative")

        self.name = name
        self.subscribed_events = subscribed_events
        self.handler = handler
        self.max_retries = max_retries

        self.processed_ids: set[str] = set()
        self.results: list[ProcessingResult] = []

    async def process(
        self,
        event: Event,
        metrics: BrokerMetrics,
    ) -> ProcessingResult:

        # Idempotency prevents duplicate business operations.
        if event.event_id in self.processed_ids:
            metrics.duplicates += 1

            return ProcessingResult(
                self.name,
                event.event_id,
                EventStatus.PROCESSED,
                0,
                "Duplicate ignored",
            )

        attempts = 0

        while attempts <= self.max_retries:
            attempts += 1

            try:
                result = self.handler(event)

                if asyncio.iscoroutine(result):
                    await result

                self.processed_ids.add(event.event_id)
                metrics.processed += 1

                processing_result = ProcessingResult(
                    self.name,
                    event.event_id,
                    EventStatus.PROCESSED,
                    attempts,
                    "Successfully processed",
                )

                self.results.append(processing_result)
                return processing_result

            except Exception as exc:
                logger.warning(
                    "%s failed event %s, attempt %s: %s",
                    self.name,
                    event.event_id,
                    attempts,
                    exc,
                )

                if attempts <= self.max_retries:
                    metrics.retries += 1

                    # Exponential backoff with a bounded delay.
                    await asyncio.sleep(
                        min(0.1 * (2 ** (attempts - 1)), 2.0)
                    )

        metrics.failed += 1

        processing_result = ProcessingResult(
            self.name,
            event.event_id,
            EventStatus.FAILED,
            attempts,
            "Maximum retries exceeded",
        )

        self.results.append(processing_result)
        return processing_result


# ============================================================
# 4. EVENT BROKER
# ============================================================

class EventBroker:
    def __init__(self):
        self.subscriptions: dict[
            EventType, list[Consumer]
        ] = defaultdict(list)

        self.event_log: list[Event] = []
        self.dead_letter_queue: deque[DeadLetter] = deque()

        self.metrics = BrokerMetrics()
        self._published_ids: set[str] = set()

        self._lock = asyncio.Lock()

    def subscribe(self, consumer: Consumer) -> None:
        for event_type in consumer.subscribed_events:
            existing = self.subscriptions[event_type]

            if any(item.name == consumer.name for item in existing):
                raise ValueError(
                    f"Duplicate subscription: {consumer.name}"
                )

            existing.append(consumer)

        logger.info("Registered consumer: %s", consumer.name)

    async def publish(self, event: Event) -> list[ProcessingResult]:

        async with self._lock:
            if event.event_id in self._published_ids:
                self.metrics.duplicates += 1
                logger.warning(
                    "Duplicate publication rejected: %s",
                    event.event_id,
                )
                return []

            self._published_ids.add(event.event_id)
            self.event_log.append(event)
            self.metrics.published += 1

        logger.info(
            "Published %s from %s",
            event.event_type.value,
            event.producer,
        )

        consumers = self.subscriptions.get(
            event.event_type, []
        )

        if not consumers:
            logger.warning(
                "No consumers subscribed to %s",
                event.event_type.value,
            )

        # Independent subscribers receive the same event.
        tasks = [
            consumer.process(event, self.metrics)
            for consumer in consumers
        ]

        results = await asyncio.gather(*tasks)

        for consumer, result in zip(consumers, results):
            if result.status == EventStatus.FAILED:
                self.dead_letter_queue.append(
                    DeadLetter(
                        event=event,
                        consumer=consumer.name,
                        attempts=result.attempts,
                        reason=result.message,
                    )
                )

                self.metrics.dead_lettered += 1

        return results

    def get_events(
        self,
        event_type: EventType | None = None,
    ) -> list[Event]:

        if event_type is None:
            return list(self.event_log)

        return [
            event for event in self.event_log
            if event.event_type == event_type
        ]

    def report(self) -> dict[str, Any]:
        return {
            "published": self.metrics.published,
            "processed": self.metrics.processed,
            "failed": self.metrics.failed,
            "duplicates": self.metrics.duplicates,
            "retries": self.metrics.retries,
            "dead_lettered": self.metrics.dead_lettered,
            "event_log_size": len(self.event_log),
            "dead_letter_queue_size": len(
                self.dead_letter_queue
            ),
        }


# ============================================================
# 5. EVENT PRODUCERS
# ============================================================

class OrderProducer:
    def __init__(self, broker: EventBroker):
        self.broker = broker
        self.name = "order-service"

    async def create_order(
        self,
        order_id: str,
        customer_id: str,
        amount: float,
    ) -> Event:

        if amount <= 0:
            raise ValueError("Order amount must be positive")

        if not customer_id.strip():
            raise ValueError("Customer ID is required")

        event = Event.create(
            event_type=EventType.ORDER_CREATED,
            producer=self.name,
            aggregate_id=order_id,
            payload={
                "order_id": order_id,
                "customer_id": customer_id,
                "amount": amount,
                "currency": "INR",
            },
        )

        await self.broker.publish(event)
        return event


# ============================================================
# 6. BUSINESS CONSUMERS
# ============================================================

class InventoryService:
    def __init__(self):
        self.reserved_orders: set[str] = set()

    async def handle_order(self, event: Event) -> None:

        order_id = event.aggregate_id

        if order_id in self.reserved_orders:
            return

        amount = event.payload["amount"]

        if amount > 100000:
            raise EventProcessingError(
                "Order exceeds inventory reservation limit"
            )

        self.reserved_orders.add(order_id)

        logger.info(
            "Inventory reserved for order %s",
            order_id,
        )


class NotificationService:
    def __init__(self):
        self.notifications: list[str] = []

    async def handle_order(self, event: Event) -> None:

        message = (
            f"Order {event.aggregate_id} created "
            f"for customer "
            f"{event.payload['customer_id']}"
        )

        self.notifications.append(message)
        logger.info("Notification: %s", message)


class AnalyticsService:
    def __init__(self):
        self.total_order_value = 0.0
        self.order_count = 0

    async def handle_order(self, event: Event) -> None:

        self.total_order_value += event.payload["amount"]
        self.order_count += 1

    def average_order_value(self) -> float:
        if self.order_count == 0:
            return 0.0

        return self.total_order_value / self.order_count


# ============================================================
# 7. EVENT-DRIVEN APPLICATION
# ============================================================

async def main() -> None:

    broker = EventBroker()

    inventory = InventoryService()
    notifications = NotificationService()
    analytics = AnalyticsService()

    # Three independent subscribers process the same event.
    broker.subscribe(
        Consumer(
            name="inventory-consumer",
            subscribed_events={EventType.ORDER_CREATED},
            handler=inventory.handle_order,
            max_retries=2,
        )
    )

    broker.subscribe(
        Consumer(
            name="notification-consumer",
            subscribed_events={EventType.ORDER_CREATED},
            handler=notifications.handle_order,
        )
    )

    broker.subscribe(
        Consumer(
            name="analytics-consumer",
            subscribed_events={EventType.ORDER_CREATED},
            handler=analytics.handle_order,
        )
    )

    producer = OrderProducer(broker)

    print("\nEVENT-DRIVEN ORDER PROCESSING")
    print("=" * 55)

    # Fundamental producer-consumer workflow.
    await producer.create_order(
        "ORD-1001",
        "CUST-101",
        15000.00,
    )

    await producer.create_order(
        "ORD-1002",
        "CUST-102",
        25000.00,
    )

    await producer.create_order(
        "ORD-1003",
        "CUST-103",
        35000.00,
    )

    print("\nANALYTICS")
    print("Orders processed:", analytics.order_count)
    print(
        "Total order value:",
        analytics.total_order_value,
    )
    print(
        "Average order value:",
        analytics.average_order_value(),
    )

    print("\nINVENTORY")
    print("Reserved orders:", sorted(inventory.reserved_orders))

    print("\nNOTIFICATIONS")
    for message in notifications.notifications:
        print("-", message)

    print("\nBROKER METRICS")
    print(json.dumps(broker.report(), indent=4))

    print("\nEVENT LOG")
    for event in broker.get_events():
        print(
            event.event_type.value,
            event.aggregate_id,
            event.event_id,
        )

    # Serialization round-trip.
    sample = broker.event_log[0]
    restored = Event.deserialize(sample.serialize())

    assert restored.event_id == sample.event_id
    assert restored.payload == sample.payload

    print("\nSerialization validation: PASSED")

    # Invalid event validation.
    try:
        Event.create(
            EventType.ORDER_CREATED,
            "",
            "ORD-INVALID",
            {},
        )
    except EventValidationError as exc:
        print("Expected validation failure:", exc)

    # Demonstrate dead-letter handling with a separate event.
    failing_event = Event.create(
        EventType.ORDER_CREATED,
        "order-service",
        "ORD-FAILED",
        {
            "order_id": "ORD-FAILED",
            "customer_id": "CUST-999",
            "amount": 150000.00,
            "currency": "INR",
        },
    )

    await broker.publish(failing_event)

    print("\nDEAD LETTER QUEUE")
    for item in broker.dead_letter_queue:
        print(
            item.consumer,
            item.event.aggregate_id,
            item.reason,
        )

    print("\nFINAL METRICS")
    print(json.dumps(broker.report(), indent=4))


if __name__ == "__main__":
    asyncio.run(main())
