import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * API Gateway enterprise governance implementation.
 *
 * Java 17
 * No third-party dependencies.
 *
 * Compile: javac ApiGatewayDemo.java
 * Execute: java ApiGatewayDemo
 */
public class ApiGatewayDemo {

    // -----------------------------------------------------
    // Enumerations
    // -----------------------------------------------------

    enum HttpMethod {
        GET, POST, PUT, PATCH, DELETE
    }

    enum ClientStatus {
        ACTIVE, DISABLED, REVOKED
    }

    enum GatewayStatus {
        SUCCESS,
        UNAUTHENTICATED,
        FORBIDDEN,
        RATE_LIMITED,
        NOT_FOUND,
        METHOD_NOT_ALLOWED,
        BAD_GATEWAY,
        GATEWAY_TIMEOUT,
        BAD_REQUEST
    }

    // -----------------------------------------------------
    // Custom exceptions
    // -----------------------------------------------------

    static class GatewayException extends RuntimeException {

        private final int statusCode;

        GatewayException(String message, int statusCode) {
            super(message);
            this.statusCode = statusCode;
        }

        int statusCode() {
            return statusCode;
        }
    }

    static class AuthenticationException
            extends GatewayException {

        AuthenticationException(String message) {
            super(message, 401);
        }
    }

    static class AuthorizationException
            extends GatewayException {

        AuthorizationException(String message) {
            super(message, 403);
        }
    }

    static class RateLimitException
            extends GatewayException {

        private final long retryAfter;

        RateLimitException(long retryAfter) {
            super("Rate limit exceeded", 429);
            this.retryAfter = retryAfter;
        }

        long retryAfter() {
            return retryAfter;
        }
    }

    // -----------------------------------------------------
    // Immutable domain records
    // -----------------------------------------------------

    record Client(
            String clientId,
            String keyDigest,
            Set<String> roles,
            ClientStatus status
    ) {
        Client {
            validateIdentifier(clientId);
            roles = Set.copyOf(roles);

            if (roles.isEmpty() || keyDigest == null) {
                throw new IllegalArgumentException(
                    "Invalid client configuration"
                );
            }
        }
    }

    record GatewayRequest(
            HttpMethod method,
            String path,
            String clientId,
            String apiKey,
            Map<String, String> headers
    ) {
        GatewayRequest {
            if (
                method == null ||
                path == null ||
                clientId == null ||
                path.length() > 2048 ||
                !path.startsWith("/")
            ) {
                throw new IllegalArgumentException(
                    "Invalid gateway request"
                );
            }

            headers = Map.copyOf(headers);
        }
    }

    record GatewayResponse(
            int statusCode,
            String body,
            String traceId,
            Map<String, String> headers
    ) {
        GatewayResponse {
            headers = Map.copyOf(headers);
        }
    }

    record RouteDefinition(
            String routeId,
            String pathPattern,
            Set<HttpMethod> methods,
            String upstream,
            Optional<String> requiredRole,
            boolean authenticationRequired,
            Duration timeout
    ) {
        RouteDefinition {
            validateIdentifier(routeId);
            validateIdentifier(upstream);

            methods = Set.copyOf(methods);
            requiredRole = requiredRole == null
                ? Optional.empty()
                : requiredRole;

            if (
                methods.isEmpty() ||
                timeout == null ||
                timeout.isNegative() ||
                timeout.isZero()
            ) {
                throw new IllegalArgumentException(
                    "Invalid route policy"
                );
            }
        }
    }

    record RouteMatch(
            RouteDefinition route,
            Map<String, String> parameters
    ) {
        RouteMatch {
            parameters = Map.copyOf(parameters);
        }
    }

    // -----------------------------------------------------
    // Validation and security utilities
    // -----------------------------------------------------

    static void validateIdentifier(String value) {
        if (
            value == null ||
            !value.matches("[A-Za-z0-9_-]{1,128}")
        ) {
            throw new IllegalArgumentException(
                "Invalid identifier"
            );
        }
    }

    static String digest(String value) {
        try {
            var md = java.security.MessageDigest.getInstance(
                "SHA-256"
            );

            byte[] hash = md.digest(
                value.getBytes(
                    java.nio.charset.StandardCharsets.UTF_8
                )
            );

            return java.util.HexFormat.of().formatHex(hash);

        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    static boolean secureEquals(String a, String b) {
        return java.security.MessageDigest.isEqual(
            a.getBytes(
                java.nio.charset.StandardCharsets.UTF_8
            ),
            b.getBytes(
                java.nio.charset.StandardCharsets.UTF_8
            )
        );
    }

    // -----------------------------------------------------
    // Authentication service
    // -----------------------------------------------------

    static class AuthenticationService {

        private final ConcurrentMap<String, Client> clients =
            new ConcurrentHashMap<>();

        void register(
                String clientId,
                String apiKey,
                Set<String> roles) {

            if (
                apiKey == null ||
                apiKey.length() < 16
            ) {
                throw new IllegalArgumentException(
                    "API key must contain at least 16 characters"
                );
            }

            Client client = new Client(
                clientId,
                digest(apiKey),
                roles,
                ClientStatus.ACTIVE
            );

            if (
                clients.putIfAbsent(clientId, client) != null
            ) {
                throw new IllegalArgumentException(
                    "Duplicate client"
                );
            }
        }

        Client authenticate(
                String clientId,
                String suppliedKey) {

            Client client = clients.get(clientId);

            if (
                client == null ||
                suppliedKey == null ||
                client.status() != ClientStatus.ACTIVE ||
                !secureEquals(
                    client.keyDigest(),
                    digest(suppliedKey)
                )
            ) {
                throw new AuthenticationException(
                    "Authentication failed"
                );
            }

            return client;
        }

        void updateStatus(
                String clientId,
                ClientStatus status) {

            clients.compute(clientId, (id, current) -> {
                if (current == null) {
                    throw new IllegalArgumentException(
                        "Unknown client"
                    );
                }

                return new Client(
                    current.clientId(),
                    current.keyDigest(),
                    current.roles(),
                    status
                );
            });
        }
    }

    // -----------------------------------------------------
    // Route matching service
    // -----------------------------------------------------

    static class RoutingService {

        private record CompiledRoute(
            RouteDefinition definition,
            Pattern pattern,
            List<String> parameterNames
        ) {}

        private final List<CompiledRoute> routes =
            new ArrayList<>();

        private synchronized void register(
                RouteDefinition route) {

            for (CompiledRoute existing : routes) {
                if (
                    existing.definition().routeId()
                        .equals(route.routeId())
                ) {
                    throw new IllegalArgumentException(
                        "Duplicate route ID"
                    );
                }

                if (
                    existing.definition().pathPattern()
                        .equals(route.pathPattern()) &&
                    !Collections.disjoint(
                        existing.definition().methods(),
                        route.methods()
                    )
                ) {
                    throw new IllegalArgumentException(
                        "Conflicting route"
                    );
                }
            }

            List<String> names = new ArrayList<>();
            String expression = compilePath(
                route.pathPattern(),
                names
            );

            routes.add(
                new CompiledRoute(
                    route,
                    Pattern.compile(expression),
                    List.copyOf(names)
                )
            );
        }

        private String compilePath(
                String path,
                List<String> names) {

            if (
                path == null ||
                !path.startsWith("/") ||
                path.contains("..")
            ) {
                throw new IllegalArgumentException(
                    "Invalid route pattern"
                );
            }

            StringBuilder expression = new StringBuilder("^");

            for (int i = 0; i < path.length(); i++) {
                char c = path.charAt(i);

                if (c == '{') {
                    int end = path.indexOf('}', i);

                    if (end < 0) {
                        throw new IllegalArgumentException(
                            "Unclosed route parameter"
                        );
                    }

                    String name = path.substring(i + 1, end);

                    validateIdentifier(name);

                    if (names.contains(name)) {
                        throw new IllegalArgumentException(
                            "Duplicate route parameter"
                        );
                    }

                    names.add(name);
                    expression.append("([^/]+)");
                    i = end;

                } else if (c == '}') {
                    throw new IllegalArgumentException(
                        "Unexpected route delimiter"
                    );

                } else {
                    if ("\\.^$|?*+()[]{}".indexOf(c) >= 0) {
                        expression.append('\\');
                    }

                    expression.append(c);
                }
            }

            expression.append("$");

            return expression.toString();
        }

        RouteMatch resolve(
                HttpMethod method,
                String path) {

            boolean pathFound = false;

            for (CompiledRoute compiled : routes) {
                Matcher matcher =
                    compiled.pattern().matcher(path);

                if (!matcher.matches()) {
                    continue;
                }

                pathFound = true;

                if (
                    !compiled.definition()
                        .methods().contains(method)
                ) {
                    continue;
                }

                Map<String, String> parameters =
                    new HashMap<>();

                for (
                    int i = 0;
                    i < compiled.parameterNames().size();
                    i++
                ) {
                    parameters.put(
                        compiled.parameterNames().get(i),
                        matcher.group(i + 1)
                    );
                }

                return new RouteMatch(
                    compiled.definition(),
                    parameters
                );
            }

            if (pathFound) {
                throw new GatewayException(
                    "Method not allowed",
                    405
                );
            }

            throw new GatewayException(
                "Route not found",
                404
            );
        }
    }

    // -----------------------------------------------------
    // Concurrent token bucket
    // -----------------------------------------------------

    static class TokenBucketRateLimiter {

        private static class Bucket {

            double tokens;
            long lastRefillNanos;

            Bucket(double capacity, long now) {
                tokens = capacity;
                lastRefillNanos = now;
            }
        }

        private final ConcurrentMap<String, Bucket> buckets =
            new ConcurrentHashMap<>();

        private final double capacity;
        private final double refillPerSecond;

        TokenBucketRateLimiter(
                double capacity,
                double refillPerSecond) {

            if (
                capacity <= 0 ||
                refillPerSecond <= 0
            ) {
                throw new IllegalArgumentException(
                    "Invalid rate limiter configuration"
                );
            }

            this.capacity = capacity;
            this.refillPerSecond = refillPerSecond;
        }

        int consume(String clientId) {

            Bucket bucket = buckets.computeIfAbsent(
                clientId,
                id -> new Bucket(
                    capacity,
                    System.nanoTime()
                )
            );

            synchronized (bucket) {
                long now = System.nanoTime();

                double elapsed =
                    (now - bucket.lastRefillNanos) / 1_000_000_000.0;

                bucket.tokens = Math.min(
                    capacity,
                    bucket.tokens + elapsed * refillPerSecond
                );

                bucket.lastRefillNanos = now;

                if (bucket.tokens < 1.0) {
                    long retry = (long) Math.ceil(
                        (1.0 - bucket.tokens) /
                        refillPerSecond
                    );

                    throw new RateLimitException(retry);
                }

                bucket.tokens--;

                return (int) bucket.tokens;
            }
        }
    }

    // -----------------------------------------------------
    // Upstream service abstraction
    // -----------------------------------------------------

    @FunctionalInterface
    interface UpstreamHandler {
        String execute(
            GatewayRequest request,
            Map<String, String> parameters,
            Client client
        ) throws Exception;
    }

    static class UpstreamService {

        private final ConcurrentMap<String, UpstreamHandler>
            handlers = new ConcurrentHashMap<>();

        void register(
                String name,
                UpstreamHandler handler) {

            validateIdentifier(name);

            if (
                handlers.putIfAbsent(name, handler) != null
            ) {
                throw new IllegalArgumentException(
                    "Duplicate upstream"
                );
            }
        }

        String invoke(
                String name,
                GatewayRequest request,
                Map<String, String> parameters,
                Client client) throws Exception {

            UpstreamHandler handler = handlers.get(name);

            if (handler == null) {
                throw new GatewayException(
                    "Upstream unavailable",
                    502
                );
            }

            return handler.execute(
                request,
                parameters,
                client
            );
        }
    }

    // -----------------------------------------------------
    // Observability
    // -----------------------------------------------------

    static class GatewayMetrics {

        private final ConcurrentMap<String, AtomicLong> counters =
            new ConcurrentHashMap<>();

        void increment(String name) {
            counters.computeIfAbsent(
                name,
                key -> new AtomicLong()
            ).incrementAndGet();
        }

        Map<String, Long> snapshot() {
            Map<String, Long> result = new HashMap<>();

            counters.forEach(
                (name, value) ->
                    result.put(name, value.get())
            );

            return Map.copyOf(result);
        }
    }

    // -----------------------------------------------------
    // Merge of gateway services into a single request flow
    // -----------------------------------------------------

    static class GatewayService {

        private final AuthenticationService authentication;
        private final RoutingService routing;
        private final TokenBucketRateLimiter limiter;
        private final UpstreamService upstreams;
        private final GatewayMetrics metrics;

        GatewayService(
                AuthenticationService authentication,
                RoutingService routing,
                TokenBucketRateLimiter limiter,
                UpstreamService upstreams,
                GatewayMetrics metrics) {

            this.authentication = authentication;
            this.routing = routing;
            this.limiter = limiter;
            this.upstreams = upstreams;
            this.metrics = metrics;
        }

        GatewayResponse handle(GatewayRequest request) {

            String traceId = UUID.randomUUID().toString();

            metrics.increment("requests");

            try {
                RouteMatch match = routing.resolve(
                    request.method(),
                    request.path()
                );

                RouteDefinition route = match.route();

                Client client = null;

                if (route.authenticationRequired()) {
                    client = authentication.authenticate(
                        request.clientId(),
                        request.apiKey()
                    );

                    if (!client.clientId().equals(
                        request.clientId()
                    )) {
                        throw new AuthenticationException(
                            "Client identity mismatch"
                        );
                    }
                }

                if (route.requiredRole().isPresent()) {
                    String required =
                        route.requiredRole().get();

                    if (
                        client == null ||
                        !client.roles().contains(required)
                    ) {
                        throw new AuthorizationException(
                            "Role requirement not satisfied"
                        );
                    }
                }

                int remaining = limiter.consume(
                    request.clientId()
                );

                String result = upstreams.invoke(
                    route.upstream(),
                    request,
                    match.parameters(),
                    client
                );

                metrics.increment("success");

                return new GatewayResponse(
                    200,
                    result,
                    traceId,
                    Map.of(
                        "X-Trace-ID", traceId,
                        "X-RateLimit-Remaining",
                        Integer.toString(remaining)
                    )
                );

            } catch (GatewayException error) {

                metrics.increment(
                    "rejection_" + error.statusCode()
                );

                Map<String, String> headers =
                    new HashMap<>();

                headers.put("X-Trace-ID", traceId);

                if (error instanceof RateLimitException rate) {
                    headers.put(
                        "Retry-After",
                        Long.toString(rate.retryAfter())
                    );
                }

                return new GatewayResponse(
                    error.statusCode(),
                    error.getMessage(),
                    traceId,
                    headers
                );

            } catch (Exception error) {

                metrics.increment("upstream_errors");

                return new GatewayResponse(
                    502,
                    "Upstream execution failed",
                    traceId,
                    Map.of("X-Trace-ID", traceId)
                );
            }
        }

        Map<String, Long> metrics() {
            return metrics.snapshot();
        }
    }

    // -----------------------------------------------------
    // Application entry point
    // -----------------------------------------------------

    public static void main(String[] args) {

        AuthenticationService authentication =
            new AuthenticationService();

        RoutingService routing = new RoutingService();

        TokenBucketRateLimiter limiter =
            new TokenBucketRateLimiter(3, 0.5);

        UpstreamService upstreams =
            new UpstreamService();

        GatewayMetrics metrics =
            new GatewayMetrics();

        authentication.register(
            "client-001",
            "user-secret-key-2026",
            Set.of("user")
        );

        authentication.register(
            "admin-001",
            "admin-secret-key-2026",
            Set.of("user", "admin")
        );

        routing.register(
            new RouteDefinition(
                "user-profile",
                "/api/v1/users/{userId}",
                EnumSet.of(HttpMethod.GET),
                "user-service",
                Optional.of("user"),
                true,
                Duration.ofSeconds(3)
            )
        );

        routing.register(
            new RouteDefinition(
                "admin-dashboard",
                "/api/v1/admin",
                EnumSet.of(HttpMethod.GET),
                "admin-service",
                Optional.of("admin"),
                true,
                Duration.ofSeconds(3)
            )
        );

        upstreams.register(
            "user-service",
            (request, parameters, client) ->
                "User profile: " +
                parameters.get("userId") +
                ", Client: " +
                client.clientId()
        );

        upstreams.register(
            "admin-service",
            (request, parameters, client) ->
                "Administrator access granted"
        );

        GatewayService gateway = new GatewayService(
            authentication,
            routing,
            limiter,
            upstreams,
            metrics
        );

        List<GatewayRequest> requests = List.of(
            new GatewayRequest(
                HttpMethod.GET,
                "/api/v1/users/1001",
                "client-001",
                "user-secret-key-2026",
                Map.of()
            ),
            new GatewayRequest(
                HttpMethod.GET,
                "/api/v1/admin",
                "client-001",
                "user-secret-key-2026",
                Map.of()
            ),
            new GatewayRequest(
                HttpMethod.GET,
                "/api/v1/admin",
                "admin-001",
                "admin-secret-key-2026",
                Map.of()
            ),
            new GatewayRequest(
                HttpMethod.POST,
                "/api/v1/users/1001",
                "client-001",
                "user-secret-key-2026",
                Map.of()
            )
        );

        System.out.println("API GATEWAY EXECUTION");

        requests.forEach(request -> {
            GatewayResponse response = gateway.handle(request);

            System.out.println(
                response.statusCode() +
                " | " +
                response.body() +
                " | Trace: " +
                response.traceId()
            );
        });

        System.out.println("\nGATEWAY METRICS");

        gateway.metrics().forEach(
            (name, value) ->
                System.out.println(name + ": " + value)
        );
    }
}
