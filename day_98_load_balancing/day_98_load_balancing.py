#!/usr/bin/env python3
"""
Load Balancing: Algorithms, Health Checks, and Failover

Self-contained simulation of a production-oriented load balancer.
Supports:
- Round Robin
- Weighted Round Robin
- Least Connections
- Consistent Hashing
- Active and passive health checks
- Failure detection and recovery
- Automatic failover
- Safe-method retry restrictions
- Request metrics and availability reporting
"""

from __future__ import annotations

import hashlib
import json
import logging
import math
import time
from dataclasses import asdict, dataclass, field
from enum import Enum
from pathlib import Path
from typing import Callable, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
logger = logging.getLogger("load-balancer")


class HealthStatus(str, Enum):
    HEALTHY = "healthy"
    UNHEALTHY = "unhealthy"
    RECOVERING = "recovering"
    DISABLED = "disabled"


class Algorithm(str, Enum):
    ROUND_ROBIN = "round_robin"
    WEIGHTED_ROUND_ROBIN = "weighted_round_robin"
    LEAST_CONNECTIONS = "least_connections"
    CONSISTENT_HASH = "consistent_hash"


class LoadBalancerError(Exception):
    """Base exception for load-balancing failures."""


class NoHealthyServersError(LoadBalancerError):
    pass


class RequestFailedError(LoadBalancerError):
    pass


@dataclass
class Server:
    server_id: str
    host: str
    port: int
    weight: int = 1
    max_connections: int = 100
    status: HealthStatus = HealthStatus.HEALTHY
    active_connections: int = 0
    consecutive_failures: int = 0
    consecutive_successes: int = 0
    total_requests: int = 0
    total_failures: int = 0
    response_times: list[float] = field(default_factory=list)
    simulated_available: bool = True

    def __post_init__(self):
        if not self.server_id or not self.host:
            raise ValueError("Server ID and host are required")
        if not 1 <= self.port <= 65535:
            raise ValueError("Invalid port")
        if self.weight <= 0:
            raise ValueError("Weight must be positive")
        if self.max_connections <= 0:
            raise ValueError("Maximum connections must be positive")

    @property
    def eligible(self) -> bool:
        return (
            self.status == HealthStatus.HEALTHY
            and self.active_connections < self.max_connections
        )

    @property
    def average_response_time(self) -> float:
        if not self.response_times:
            return 0.0
        return sum(self.response_times) / len(self.response_times)

    def handle_request(self, request: dict) -> dict:
        """Simulate a backend request."""
        if not self.simulated_available:
            raise ConnectionError(f"{self.server_id} is unavailable")

        return {
            "server": self.server_id,
            "path": request["path"],
            "status_code": 200,
            "message": "Request processed successfully",
        }


@dataclass
class Request:
    request_id: str
    path: str
    method: str = "GET"
    client_ip: str = "127.0.0.1"
    payload: Optional[dict] = None

    @property
    def retry_safe(self) -> bool:
        return self.method.upper() in {"GET", "HEAD", "OPTIONS"}


@dataclass
class Metrics:
    total_requests: int = 0
    successful_requests: int = 0
    failed_requests: int = 0
    failover_attempts: int = 0
    failover_successes: int = 0
    total_latency_ms: float = 0.0

    @property
    def success_rate(self) -> float:
        if self.total_requests == 0:
            return 0.0
        return self.successful_requests / self.total_requests * 100

    @property
    def average_latency_ms(self) -> float:
        if self.successful_requests == 0:
            return 0.0
        return self.total_latency_ms / self.successful_requests


class HealthChecker:
    """
    Uses consecutive failures and successes to prevent
    unstable health-state changes.
    """

    def __init__(
        self,
        failure_threshold: int = 2,
        recovery_threshold: int = 2,
    ):
        if failure_threshold <= 0 or recovery_threshold <= 0:
            raise ValueError("Health thresholds must be positive")

        self.failure_threshold = failure_threshold
        self.recovery_threshold = recovery_threshold

    def check(
        self,
        server: Server,
        probe: Optional[Callable[[Server], bool]] = None,
    ) -> HealthStatus:

        if server.status == HealthStatus.DISABLED:
            return server.status

        healthy = (
            probe(server)
            if probe is not None
            else server.simulated_available
        )

        if healthy:
            server.consecutive_failures = 0
            server.consecutive_successes += 1

            if server.status != HealthStatus.HEALTHY:
                if server.consecutive_successes >= self.recovery_threshold:
                    server.status = HealthStatus.HEALTHY
                    server.consecutive_successes = 0
                    logger.info("%s recovered", server.server_id)
                else:
                    server.status = HealthStatus.RECOVERING
        else:
            server.consecutive_successes = 0
            server.consecutive_failures += 1

            if server.consecutive_failures >= self.failure_threshold:
                server.status = HealthStatus.UNHEALTHY
                logger.warning("%s marked unhealthy", server.server_id)

        return server.status


class ConsistentHashRing:
    """Consistent hashing with virtual nodes."""

    def __init__(self, virtual_nodes: int = 100):
        if virtual_nodes <= 0:
            raise ValueError("Virtual node count must be positive")

        self.virtual_nodes = virtual_nodes
        self.ring: dict[int, str] = {}
        self.sorted_positions: list[int] = []

    @staticmethod
    def hash_value(value: str) -> int:
        digest = hashlib.sha256(value.encode("utf-8")).digest()
        return int.from_bytes(digest[:8], "big")

    def rebuild(self, servers: list[Server]) -> None:
        self.ring.clear()

        for server in servers:
            if not server.eligible:
                continue

            for index in range(self.virtual_nodes):
                key = f"{server.server_id}:{index}"
                position = self.hash_value(key)
                self.ring[position] = server.server_id

        self.sorted_positions = sorted(self.ring)

    def select(self, key: str, servers: dict[str, Server]) -> Optional[Server]:
        if not self.sorted_positions:
            return None

        position = self.hash_value(key)

        import bisect

        index = bisect.bisect_left(self.sorted_positions, position)

        if index == len(self.sorted_positions):
            index = 0

        server_id = self.ring[self.sorted_positions[index]]
        server = servers.get(server_id)

        return server if server and server.eligible else None


class LoadBalancer:
    def __init__(
        self,
        servers: list[Server],
        algorithm: Algorithm = Algorithm.ROUND_ROBIN,
        health_checker: Optional[HealthChecker] = None,
        max_failover_attempts: int = 2,
    ):
        if not servers:
            raise ValueError("At least one server is required")

        if len({server.server_id for server in servers}) != len(servers):
            raise ValueError("Server IDs must be unique")

        if max_failover_attempts < 0:
            raise ValueError("Failover attempts cannot be negative")

        self.servers = {s.server_id: s for s in servers}
        self.algorithm = algorithm
        self.health_checker = health_checker or HealthChecker()
        self.max_failover_attempts = max_failover_attempts

        self.metrics = Metrics()
        self.round_robin_index = 0
        self.weight_current: dict[str, int] = {
            server.server_id: 0 for server in servers
        }

        self.hash_ring = ConsistentHashRing()
        self.hash_ring.rebuild(servers)

    def healthy_servers(self) -> list[Server]:
        return [
            server for server in self.servers.values()
            if server.eligible
        ]

    def select_server(self, request: Request) -> Server:
        available = self.healthy_servers()

        if not available:
            raise NoHealthyServersError("No eligible backend servers")

        if self.algorithm == Algorithm.ROUND_ROBIN:
            selected = available[
                self.round_robin_index % len(available)
            ]
            self.round_robin_index += 1
            return selected

        if self.algorithm == Algorithm.WEIGHTED_ROUND_ROBIN:
            total_weight = sum(s.weight for s in available)
            selected = None
            best_score = -math.inf

            # Smooth weighted round robin.
            for server in available:
                current = self.weight_current[server.server_id]
                current += server.weight
                self.weight_current[server.server_id] = current

                if current > best_score:
                    best_score = current
                    selected = server

            assert selected is not None
            self.weight_current[selected.server_id] -= total_weight
            return selected

        if self.algorithm == Algorithm.LEAST_CONNECTIONS:
            return min(
                available,
                key=lambda s: (
                    s.active_connections,
                    s.active_connections / s.weight,
                    s.server_id,
                ),
            )

        if self.algorithm == Algorithm.CONSISTENT_HASH:
            self.hash_ring.rebuild(available)

            selected = self.hash_ring.select(
                request.client_ip,
                self.servers,
            )

            if selected is None:
                raise NoHealthyServersError(
                    "Consistent hash could not select a backend"
                )

            return selected

        raise ValueError(f"Unsupported algorithm: {self.algorithm}")

    def perform_health_checks(
        self,
        probe: Optional[Callable[[Server], bool]] = None,
    ) -> None:
        for server in self.servers.values():
            self.health_checker.check(server, probe)

        self.hash_ring.rebuild(self.healthy_servers())

    def dispatch(self, request: Request) -> dict:
        if not request.request_id or not request.path.startswith("/"):
            raise ValueError("Invalid request ID or path")

        self.metrics.total_requests += 1
        attempted: set[str] = set()
        started = time.perf_counter()

        max_attempts = 1
        if request.retry_safe:
            max_attempts += self.max_failover_attempts

        try:
            for attempt in range(max_attempts):
                candidates = [
                    server for server in self.healthy_servers()
                    if server.server_id not in attempted
                ]

                if not candidates:
                    break

                server = self.select_server_excluding(
                    request,
                    attempted,
                )

                attempted.add(server.server_id)

                if attempt > 0:
                    self.metrics.failover_attempts += 1

                server.active_connections += 1
                server.total_requests += 1

                try:
                    result = server.handle_request(asdict(request))

                    server.consecutive_failures = 0
                    self.metrics.successful_requests += 1

                    if attempt > 0:
                        self.metrics.failover_successes += 1

                    elapsed = (
                        time.perf_counter() - started
                    ) * 1000

                    server.response_times.append(elapsed)
                    if len(server.response_times) > 1000:
                        server.response_times.pop(0)

                    self.metrics.total_latency_ms += elapsed

                    return result

                except (ConnectionError, TimeoutError) as exc:
                    server.total_failures += 1
                    server.consecutive_failures += 1
                    server.consecutive_successes = 0

                    if (
                        server.consecutive_failures
                        >= self.health_checker.failure_threshold
                    ):
                        server.status = HealthStatus.UNHEALTHY

                    logger.error(
                        "Backend failure: %s: %s",
                        server.server_id,
                        exc,
                    )

                    if not request.retry_safe:
                        break

                finally:
                    server.active_connections -= 1

            raise RequestFailedError(
                f"Request {request.request_id} could not be served"
            )

        except RequestFailedError:
            self.metrics.failed_requests += 1
            raise
        except NoHealthyServersError:
            self.metrics.failed_requests += 1
            raise

    def select_server_excluding(
        self,
        request: Request,
        excluded: set[str],
    ) -> Server:
        candidates = [
            s for s in self.healthy_servers()
            if s.server_id not in excluded
        ]

        if not candidates:
            raise NoHealthyServersError("No untried backend remains")

        if self.algorithm == Algorithm.LEAST_CONNECTIONS:
            return min(
                candidates,
                key=lambda s: (
                    s.active_connections,
                    s.active_connections / s.weight,
                ),
            )

        if self.algorithm == Algorithm.CONSISTENT_HASH:
            self.hash_ring.rebuild(candidates)
            selected = self.hash_ring.select(
                request.client_ip,
                self.servers,
            )
            if selected is not None:
                return selected

        # Round-robin and weighted selection use the remaining
        # eligible servers for failover.
        if self.algorithm == Algorithm.WEIGHTED_ROUND_ROBIN:
            return max(
                candidates,
                key=lambda s: (
                    self.weight_current[s.server_id] + s.weight,
                    s.server_id,
                ),
            )

        selected = candidates[
            self.round_robin_index % len(candidates)
        ]
        self.round_robin_index += 1
        return selected

    def server_report(self) -> list[dict]:
        return [
            {
                "server_id": s.server_id,
                "endpoint": f"{s.host}:{s.port}",
                "status": s.status.value,
                "weight": s.weight,
                "active_connections": s.active_connections,
                "requests": s.total_requests,
                "failures": s.total_failures,
                "average_response_ms": round(
                    s.average_response_time, 3
                ),
            }
            for s in self.servers.values()
        ]

    def metrics_report(self) -> dict:
        return {
            "total_requests": self.metrics.total_requests,
            "successful_requests": self.metrics.successful_requests,
            "failed_requests": self.metrics.failed_requests,
            "failover_attempts": self.metrics.failover_attempts,
            "failover_successes": self.metrics.failover_successes,
            "success_rate_percent": round(
                self.metrics.success_rate, 2
            ),
            "average_latency_ms": round(
                self.metrics.average_latency_ms, 3
            ),
        }

    def export_report(self, filename: str) -> None:
        """Write reports atomically to a JSON file."""
        path = Path(filename)
        temporary = path.with_suffix(path.suffix + ".tmp")

        data = {
            "metrics": self.metrics_report(),
            "servers": self.server_report(),
        }

        try:
            temporary.write_text(
                json.dumps(data, indent=2),
                encoding="utf-8",
            )
            temporary.replace(path)
        except OSError:
            temporary.unlink(missing_ok=True)
            raise


def demonstrate() -> None:
    servers = [
        Server("backend-1", "10.0.0.11", 8080, weight=5),
        Server("backend-2", "10.0.0.12", 8080, weight=3),
        Server("backend-3", "10.0.0.13", 8080, weight=2),
    ]

    balancer = LoadBalancer(
        servers,
        algorithm=Algorithm.WEIGHTED_ROUND_ROBIN,
        health_checker=HealthChecker(
            failure_threshold=2,
            recovery_threshold=2,
        ),
    )

    print("\nINITIAL REQUEST DISTRIBUTION")

    for number in range(1, 8):
        request = Request(
            request_id=f"REQ-{number:03d}",
            path="/api/orders",
            client_ip=f"192.168.1.{number}",
        )
        print(balancer.dispatch(request))

    print("\nSIMULATING BACKEND FAILURE")

    servers[0].simulated_available = False

    balancer.perform_health_checks()
    balancer.perform_health_checks()

    for number in range(8, 13):
        request = Request(
            request_id=f"REQ-{number:03d}",
            path="/api/products",
            client_ip=f"192.168.1.{number}",
        )
        print(balancer.dispatch(request))

    print("\nSERVER RECOVERY")

    servers[0].simulated_available = True

    balancer.perform_health_checks()
    balancer.perform_health_checks()

    print("\nFINAL SERVER REPORT")
    print(json.dumps(balancer.server_report(), indent=2))

    print("\nFINAL METRICS")
    print(json.dumps(balancer.metrics_report(), indent=2))

    balancer.export_report("load_balancer_report.json")
    print("\nReport saved to load_balancer_report.json")


def run_tests() -> None:
    assert HealthChecker().failure_threshold == 2

    server = Server("test-1", "127.0.0.1", 8080)
    checker = HealthChecker(2, 2)

    server.simulated_available = False
    checker.check(server)
    assert server.status == HealthStatus.HEALTHY

    checker.check(server)
    assert server.status == HealthStatus.UNHEALTHY

    server.simulated_available = True
    checker.check(server)
    assert server.status == HealthStatus.RECOVERING

    checker.check(server)
    assert server.status == HealthStatus.HEALTHY

    test_servers = [
        Server("a", "127.0.0.1", 8001),
        Server("b", "127.0.0.1", 8002),
    ]

    balancer = LoadBalancer(test_servers)

    response = balancer.dispatch(
        Request("TEST-1", "/health")
    )
    assert response["status_code"] == 200

    test_servers[0].simulated_available = False
    test_servers[1].simulated_available = False

    balancer.perform_health_checks()
    balancer.perform_health_checks()

    try:
        balancer.dispatch(Request("TEST-2", "/health"))
    except NoHealthyServersError:
        raise AssertionError("Unexpected exception")

    print("All Python assertions passed.")


if __name__ == "__main__":
    run_tests()
    demonstrate()
