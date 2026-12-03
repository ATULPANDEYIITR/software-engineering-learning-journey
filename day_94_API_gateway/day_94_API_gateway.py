#!/usr/bin/env python3
"""
API Gateway: Routing, Authentication, and Rate Limiting.

A self-contained API gateway simulator demonstrating:
- Route registration and path parameter matching
- HTTP method and upstream selection
- API-key authentication
- Role-based access control
- Fixed-window rate limiting
- Request validation and policy enforcement
- Request tracing, structured logging, and metrics
- Error handling and automated tests

Python 3.10+
No external dependencies.
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import re
import secrets
import time
import unittest

from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable


# ---------------------------------------------------------
# Configuration and logging
# ---------------------------------------------------------

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("api-gateway")


class GatewayError(Exception):
    """Base gateway exception."""


class AuthenticationError(GatewayError):
    pass


class AuthorizationError(GatewayError):
    pass


class RateLimitError(GatewayError):
    pass


class RouteNotFoundError(GatewayError):
    pass


class ConfigurationError(GatewayError):
    pass


class GatewayStatus(Enum):
    SUCCESS = "success"
    REJECTED = "rejected"
    ERROR = "error"


# ---------------------------------------------------------
# Domain models
# ---------------------------------------------------------

@dataclass(frozen=True)
class Request:
    method: str
    path: str
    headers: dict[str, str] = field(default_factory=dict)
    client_id: str = "anonymous"
    body: dict[str, Any] | None = None


@dataclass(frozen=True)
class Response:
    status_code: int
    body: dict[str, Any]
    headers: dict[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class Route:
    route_id: str
    path_pattern: str
    methods: frozenset[str]
    upstream: str
    required_role: str | None = None
    authenticated: bool = True
    timeout_seconds: float = 5.0


@dataclass(frozen=True)
class APIClient:
    client_id: str
    key_digest: str
    roles: frozenset[str]
    enabled: bool = True


@dataclass
class GatewayMetrics:
    total_requests: int = 0
    successful_requests: int = 0
    authentication_failures: int = 0
    authorization_failures: int = 0
    rate_limit_rejections: int = 0
    route_failures: int = 0

    def snapshot(self) -> dict[str, int]:
        return {
            "total_requests": self.total_requests,
            "successful_requests": self.successful_requests,
            "authentication_failures": self.authentication_failures,
            "authorization_failures": self.authorization_failures,
            "rate_limit_rejections": self.rate_limit_rejections,
            "route_failures": self.route_failures,
        }


# ---------------------------------------------------------
# API key authentication
# ---------------------------------------------------------

class AuthenticationService:
    """
    Stores API key digests rather than plaintext credentials.

    SHA-256 is appropriate here for high-entropy randomly
    generated API keys. Passwords require a password hashing
    algorithm such as Argon2id.
    """

    def __init__(self) -> None:
        self.clients: dict[str, APIClient] = {}

    @staticmethod
    def generate_key() -> str:
        return secrets.token_urlsafe(32)

    @staticmethod
    def digest_key(api_key: str) -> str:
        return hashlib.sha256(api_key.encode("utf-8")).hexdigest()

    def register(
        self,
        client_id: str,
        api_key: str,
        roles: set[str],
    ) -> None:
        if not client_id or not api_key or not roles:
            raise ConfigurationError("Invalid client registration")

        if client_id in self.clients:
            raise ConfigurationError("Client already exists")

        self.clients[client_id] = APIClient(
            client_id=client_id,
            key_digest=self.digest_key(api_key),
            roles=frozenset(roles),
        )

    def authenticate(self, api_key: str | None) -> APIClient:
        if not api_key:
            raise AuthenticationError("Missing API key")

        digest = self.digest_key(api_key)

        for client in self.clients.values():
            if hmac.compare_digest(client.key_digest, digest):
                if not client.enabled:
                    raise AuthenticationError("Client disabled")
                return client

        raise AuthenticationError("Invalid API key")


# ---------------------------------------------------------
# Routing engine
# ---------------------------------------------------------

class RoutingService:

    def __init__(self) -> None:
        self.routes: list[tuple[Route, re.Pattern[str]]] = []

    @staticmethod
    def compile_path(path: str) -> re.Pattern[str]:
        if not path.startswith("/") or ".." in path.split("/"):
            raise ConfigurationError("Invalid route path")

        names: set[str] = set()
        segments = []

        for segment in path.strip("/").split("/"):
            if segment.startswith("{") and segment.endswith("}"):
                name = segment[1:-1]

                if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_]*", name):
                    raise ConfigurationError("Invalid path parameter")

                if name in names:
                    raise ConfigurationError("Duplicate path parameter")

                names.add(name)
                segments.append(f"(?P<{name}>[^/]+)")
            else:
                segments.append(re.escape(segment))

        expression = "/" + "/".join(segments)
        if path == "/":
            expression = "/"

        return re.compile("^" + expression + "$")

    def register(self, route: Route) -> None:
        if not route.route_id or not route.upstream:
            raise ConfigurationError("Route identity and upstream are required")

        if not route.methods:
            raise ConfigurationError("At least one HTTP method is required")

        if route.timeout_seconds <= 0:
            raise ConfigurationError("Timeout must be positive")

        normalized = frozenset(m.upper() for m in route.methods)

        for existing, _ in self.routes:
            if existing.route_id == route.route_id:
                raise ConfigurationError("Duplicate route ID")

            if (
                existing.path_pattern == route.path_pattern
                and existing.methods.intersection(normalized)
            ):
                raise ConfigurationError("Conflicting route configuration")

        normalized_route = Route(
            route_id=route.route_id,
            path_pattern=route.path_pattern,
            methods=normalized,
            upstream=route.upstream,
            required_role=route.required_role,
            authenticated=route.authenticated,
            timeout_seconds=route.timeout_seconds,
        )

        pattern = self.compile_path(route.path_pattern)
        self.routes.append((normalized_route, pattern))

    def resolve(
        self,
        method: str,
        path: str,
    ) -> tuple[Route, dict[str, str]]:

        method = method.upper()

        if not method.isalpha() or not path.startswith("/"):
            raise RouteNotFoundError("Invalid request target")

        path_match = False

        for route, pattern in self.routes:
            match = pattern.fullmatch(path)

            if match:
                path_match = True

                if method in route.methods:
                    return route, match.groupdict()

        if path_match:
            raise RouteNotFoundError("HTTP method not allowed")

        raise RouteNotFoundError("Route not found")


# ---------------------------------------------------------
# Rate limiter
# ---------------------------------------------------------

@dataclass
class RateBucket:
    window_start: int
    request_count: int


class FixedWindowRateLimiter:
    """
    Fixed-window rate limiting.

    Complexity: O(1) average per request.

    A production distributed gateway should use an atomic
    Redis operation or equivalent shared storage.
    """

    def __init__(
        self,
        limit: int,
        window_seconds: int,
    ) -> None:

        if limit <= 0 or window_seconds <= 0:
            raise ConfigurationError("Invalid rate limit configuration")

        self.limit = limit
        self.window_seconds = window_seconds
        self.buckets: dict[str, RateBucket] = defaultdict(
            lambda: RateBucket(0, 0)
        )

    def allow(
        self,
        client_id: str,
        now: float | None = None,
    ) -> tuple[bool, int]:

        timestamp = time.time() if now is None else now

        if timestamp < 0:
            raise ValueError("Invalid timestamp")

        window = int(timestamp // self.window_seconds)
        bucket = self.buckets[client_id]

        if bucket.window_start != window:
            bucket.window_start = window
            bucket.request_count = 0

        if bucket.request_count >= self.limit:
            remaining = self.window_seconds - int(
                timestamp % self.window_seconds
            )
            return False, remaining

        bucket.request_count += 1

        return True, self.limit - bucket.request_count


# ---------------------------------------------------------
# Upstream service simulation
# ---------------------------------------------------------

class UpstreamRegistry:

    def __init__(self) -> None:
        self.services: dict[str, Callable[..., Response]] = {}

    def register(
        self,
        name: str,
        handler: Callable[..., Response],
    ) -> None:

        if not name or name in self.services:
            raise ConfigurationError("Invalid upstream registration")

        self.services[name] = handler

    def forward(
        self,
        upstream: str,
        request: Request,
        path_parameters: dict[str, str],
    ) -> Response:

        handler = self.services.get(upstream)

        if handler is None:
            return Response(
                502,
                {"error": "upstream_unavailable"},
            )

        try:
            return handler(request, path_parameters)
        except TimeoutError:
            return Response(504, {"error": "upstream_timeout"})
        except Exception:
            logger.exception("Upstream execution failed")
            return Response(502, {"error": "upstream_failure"})


# ---------------------------------------------------------
# API Gateway
# ---------------------------------------------------------

class APIGateway:

    def __init__(
        self,
        authentication: AuthenticationService,
        routing: RoutingService,
        limiter: FixedWindowRateLimiter,
        upstreams: UpstreamRegistry,
    ) -> None:

        self.authentication = authentication
        self.routing = routing
        self.limiter = limiter
        self.upstreams = upstreams
        self.metrics = GatewayMetrics()

    def handle(self, request: Request) -> Response:

        self.metrics.total_requests += 1
        trace_id = secrets.token_hex(8)

        try:
            route, parameters = self.routing.resolve(
                request.method,
                request.path,
            )

            client = None

            if route.authenticated:
                api_key = request.headers.get("X-API-Key")
                client = self.authentication.authenticate(api_key)

                if client.client_id != request.client_id:
                    raise AuthenticationError("Client identity mismatch")

            if route.required_role:
                if client is None or route.required_role not in client.roles:
                    raise AuthorizationError("Insufficient permissions")

            allowed, remaining = self.limiter.allow(
                request.client_id
            )

            if not allowed:
                self.metrics.rate_limit_rejections += 1

                return Response(
                    429,
                    {"error": "rate_limit_exceeded"},
                    {
                        "Retry-After": str(remaining),
                        "X-Trace-ID": trace_id,
                    },
                )

            response = self.upstreams.forward(
                route.upstream,
                request,
                parameters,
            )

            if 200 <= response.status_code < 300:
                self.metrics.successful_requests += 1

            return Response(
                response.status_code,
                response.body,
                {
                    **response.headers,
                    "X-Trace-ID": trace_id,
                    "X-RateLimit-Remaining": str(remaining),
                },
            )

        except AuthenticationError as exc:
            self.metrics.authentication_failures += 1
            return Response(401, {"error": str(exc)})

        except AuthorizationError as exc:
            self.metrics.authorization_failures += 1
            return Response(403, {"error": str(exc)})

        except RouteNotFoundError as exc:
            self.metrics.route_failures += 1

            status = 405 if str(exc) == "HTTP method not allowed" else 404
            return Response(status, {"error": str(exc)})

        except GatewayError as exc:
            return Response(400, {"error": str(exc)})


# ---------------------------------------------------------
# Example upstream services
# ---------------------------------------------------------

def user_service(
    request: Request,
    parameters: dict[str, str],
) -> Response:

    return Response(
        200,
        {
            "service": "user-service",
            "user_id": parameters["user_id"],
            "method": request.method,
        },
    )


def admin_service(
    request: Request,
    parameters: dict[str, str],
) -> Response:

    return Response(
        200,
        {
            "service": "admin-service",
            "operation": "authorized",
        },
    )


# ---------------------------------------------------------
# Automated tests
# ---------------------------------------------------------

class GatewayTests(unittest.TestCase):

    def setUp(self) -> None:
        self.auth = AuthenticationService()
        self.routing = RoutingService()
        self.limiter = FixedWindowRateLimiter(2, 60)
        self.upstreams = UpstreamRegistry()

        self.user_key = "user-test-secret"
        self.admin_key = "admin-test-secret"

        self.auth.register(
            "user-1",
            self.user_key,
            {"user"},
        )

        self.auth.register(
            "admin-1",
            self.admin_key,
            {"user", "admin"},
        )

        self.routing.register(
            Route(
                "users",
                "/users/{user_id}",
                frozenset({"GET"}),
                "user-service",
                "user",
            )
        )

        self.routing.register(
            Route(
                "admin",
                "/admin",
                frozenset({"GET"}),
                "admin-service",
                "admin",
            )
        )

        self.upstreams.register("user-service", user_service)
        self.upstreams.register("admin-service", admin_service)

        self.gateway = APIGateway(
            self.auth,
            self.routing,
            self.limiter,
            self.upstreams,
        )

    def request(
        self,
        path: str,
        key: str,
        client: str,
    ) -> Response:

        return self.gateway.handle(
            Request(
                "GET",
                path,
                {"X-API-Key": key},
                client,
            )
        )

    def test_successful_routing(self) -> None:
        response = self.request(
            "/users/101",
            self.user_key,
            "user-1",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.body["user_id"], "101")

    def test_invalid_credentials(self) -> None:
        response = self.request(
            "/users/101",
            "invalid",
            "user-1",
        )

        self.assertEqual(response.status_code, 401)

    def test_authorization(self) -> None:
        response = self.request(
            "/admin",
            self.user_key,
            "user-1",
        )

        self.assertEqual(response.status_code, 403)

    def test_admin_access(self) -> None:
        response = self.request(
            "/admin",
            self.admin_key,
            "admin-1",
        )

        self.assertEqual(response.status_code, 200)

    def test_rate_limiting(self) -> None:
        first = self.request("/users/1", self.user_key, "user-1")
        second = self.request("/users/2", self.user_key, "user-1")
        third = self.request("/users/3", self.user_key, "user-1")

        self.assertEqual(first.status_code, 200)
        self.assertEqual(second.status_code, 200)
        self.assertEqual(third.status_code, 429)

    def test_missing_route(self) -> None:
        response = self.request(
            "/unknown",
            self.user_key,
            "user-1",
        )

        self.assertEqual(response.status_code, 404)

    def test_method_not_allowed(self) -> None:
        response = self.gateway.handle(
            Request(
                "POST",
                "/users/101",
                {"X-API-Key": self.user_key},
                "user-1",
            )
        )

        self.assertEqual(response.status_code, 405)

    def test_invalid_client_identity(self) -> None:
        response = self.request(
            "/users/101",
            self.user_key,
            "different-client",
        )

        self.assertEqual(response.status_code, 401)


# ---------------------------------------------------------
# Demonstration
# ---------------------------------------------------------

def main() -> None:

    auth = AuthenticationService()
    routing = RoutingService()
    limiter = FixedWindowRateLimiter(5, 60)
    upstreams = UpstreamRegistry()

    key = "production-example-key"

    auth.register(
        "client-001",
        key,
        {"user", "admin"},
    )

    routing.register(
        Route(
            "user-route",
            "/api/v1/users/{user_id}",
            frozenset({"GET"}),
            "user-service",
            "user",
        )
    )

    upstreams.register("user-service", user_service)

    gateway = APIGateway(
        auth,
        routing,
        limiter,
        upstreams,
    )

    response = gateway.handle(
        Request(
            "GET",
            "/api/v1/users/1001",
            {"X-API-Key": key},
            "client-001",
        )
    )

    print("\nAPI GATEWAY RESPONSE")
    print("Status:", response.status_code)
    print("Body:", response.body)
    print("Headers:", response.headers)

    print("\nGATEWAY METRICS")
    for metric, value in gateway.metrics.snapshot().items():
        print(f"{metric}: {value}")


if __name__ == "__main__":
    unittest.main(exit=False)
    main()
