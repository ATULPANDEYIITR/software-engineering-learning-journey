"use strict";

/*
 * API Gateway: Event-driven routing, authentication,
 * authorization, and asynchronous rate limiting.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const crypto = require("node:crypto");
const { EventEmitter } = require("node:events");

// -------------------------------------------------------
// Errors
// -------------------------------------------------------

class GatewayError extends Error {
    constructor(message, statusCode = 400) {
        super(message);
        this.name = this.constructor.name;
        this.statusCode = statusCode;
    }
}

class AuthenticationError extends GatewayError {
    constructor(message = "Invalid API credentials") {
        super(message, 401);
    }
}

class AuthorizationError extends GatewayError {
    constructor(message = "Insufficient permissions") {
        super(message, 403);
    }
}

class RateLimitError extends GatewayError {
    constructor(retryAfter) {
        super("Rate limit exceeded", 429);
        this.retryAfter = retryAfter;
    }
}

class RouteError extends GatewayError {
    constructor(message, statusCode = 404) {
        super(message, statusCode);
    }
}

// -------------------------------------------------------
// Utilities
// -------------------------------------------------------

function digest(value) {
    return crypto.createHash("sha256")
        .update(value)
        .digest("hex");
}

function secureEqual(first, second) {
    const a = Buffer.from(first);
    const b = Buffer.from(second);

    return a.length === b.length &&
        crypto.timingSafeEqual(a, b);
}

function validateIdentifier(value, field) {
    if (
        typeof value !== "string" ||
        value.length === 0 ||
        value.length > 128
    ) {
        throw new GatewayError(`Invalid ${field}`);
    }
}

// -------------------------------------------------------
// API client registry
// -------------------------------------------------------

class ClientRegistry {

    #clients = new Map();

    register(clientId, apiKey, roles) {
        validateIdentifier(clientId, "client ID");

        if (
            typeof apiKey !== "string" ||
            apiKey.length < 16 ||
            !Array.isArray(roles) ||
            roles.length === 0
        ) {
            throw new GatewayError("Invalid client configuration");
        }

        if (this.#clients.has(clientId)) {
            throw new GatewayError("Duplicate client");
        }

        this.#clients.set(clientId, {
            clientId,
            keyDigest: digest(apiKey),
            roles: new Set(roles),
            enabled: true
        });
    }

    authenticate(apiKey) {
        if (typeof apiKey !== "string") {
            throw new AuthenticationError("Missing API key");
        }

        const candidate = digest(apiKey);

        for (const client of this.#clients.values()) {
            if (secureEqual(candidate, client.keyDigest)) {
                if (!client.enabled) {
                    throw new AuthenticationError("Client disabled");
                }

                return client;
            }
        }

        throw new AuthenticationError();
    }

    disable(clientId) {
        const client = this.#clients.get(clientId);

        if (!client) {
            throw new GatewayError("Client not found", 404);
        }

        client.enabled = false;
    }
}

// -------------------------------------------------------
// Route registry
// -------------------------------------------------------

class RouteRegistry {

    #routes = [];

    #compile(path) {
        if (
            typeof path !== "string" ||
            !path.startsWith("/") ||
            path.includes("?") ||
            path.includes("#") ||
            path.split("/").includes("..")
        ) {
            throw new GatewayError("Invalid route pattern");
        }

        const parameters = new Set();

        const expression = path
            .split("/")
            .map(segment => {
                if (
                    segment.startsWith("{") &&
                    segment.endsWith("}")
                ) {
                    const name = segment.slice(1, -1);

                    if (
                        !/^[A-Za-z_][A-Za-z0-9_]*$/.test(name) ||
                        parameters.has(name)
                    ) {
                        throw new GatewayError(
                            "Invalid route parameter"
                        );
                    }

                    parameters.add(name);
                    return "(?<" + name + ">[^/]+)";
                }

                return segment.replace(
                    /[.*+?^${}()|[\]\\]/g,
                    "\\$&"
                );
            })
            .join("/");

        return new RegExp(`^${expression}$`);
    }

    register(route) {
        validateIdentifier(route.id, "route ID");

        if (
            !Array.isArray(route.methods) ||
            route.methods.length === 0 ||
            !route.upstream ||
            !Number.isFinite(route.timeoutMs) ||
            route.timeoutMs <= 0
        ) {
            throw new GatewayError("Invalid route configuration");
        }

        const methods = new Set(
            route.methods.map(method => {
                const normalized = method.toUpperCase();

                if (!/^[A-Z]+$/.test(normalized)) {
                    throw new GatewayError("Invalid HTTP method");
                }

                return normalized;
            })
        );

        const pattern = this.#compile(route.path);

        for (const existing of this.#routes) {
            if (
                existing.id === route.id ||
                (
                    existing.path === route.path &&
                    [...methods].some(m => existing.methods.has(m))
                )
            ) {
                throw new GatewayError("Conflicting route");
            }
        }

        this.#routes.push({
            ...route,
            methods,
            pattern
        });
    }

    resolve(method, path) {
        let pathFound = false;

        for (const route of this.#routes) {
            const match = route.pattern.exec(path);

            if (!match) {
                continue;
            }

            pathFound = true;

            if (route.methods.has(method.toUpperCase())) {
                return {
                    route,
                    parameters: match.groups || {}
                };
            }
        }

        if (pathFound) {
            throw new RouteError("Method not allowed", 405);
        }

        throw new RouteError("Route not found", 404);
    }
}

// -------------------------------------------------------
// Asynchronous fixed-window limiter
// -------------------------------------------------------

class AsyncRateLimiter {

    #buckets = new Map();
    #locks = new Map();

    constructor(limit, windowMs) {
        if (
            !Number.isInteger(limit) ||
            limit <= 0 ||
            !Number.isInteger(windowMs) ||
            windowMs <= 0
        ) {
            throw new GatewayError("Invalid limiter configuration");
        }

        this.limit = limit;
        this.windowMs = windowMs;
    }

    async consume(clientId, now = Date.now()) {
        /*
         * Promise chaining serializes updates for each client.
         * This protects the in-memory counter from concurrent
         * asynchronous request interleaving.
         */

        const previous = this.#locks.get(clientId) ||
            Promise.resolve();

        let release;

        const current = new Promise(resolve => {
            release = resolve;
        });

        this.#locks.set(clientId, current);

        await previous;

        try {
            const window = Math.floor(now / this.windowMs);
            let bucket = this.#buckets.get(clientId);

            if (!bucket || bucket.window !== window) {
                bucket = {
                    window,
                    count: 0
                };

                this.#buckets.set(clientId, bucket);
            }

            if (bucket.count >= this.limit) {
                const retryAfter = Math.ceil(
                    (this.windowMs - now % this.windowMs) / 1000
                );

                throw new RateLimitError(retryAfter);
            }

            bucket.count++;

            return {
                remaining: this.limit - bucket.count,
                limit: this.limit
            };

        } finally {
            release();

            if (this.#locks.get(clientId) === current) {
                this.#locks.delete(clientId);
            }
        }
    }
}

// -------------------------------------------------------
// Upstream registry
// -------------------------------------------------------

class UpstreamRegistry {

    #handlers = new Map();

    register(name, handler) {
        validateIdentifier(name, "upstream name");

        if (
            typeof handler !== "function" ||
            this.#handlers.has(name)
        ) {
            throw new GatewayError("Invalid upstream handler");
        }

        this.#handlers.set(name, handler);
    }

    async forward(name, context, timeoutMs) {
        const handler = this.#handlers.get(name);

        if (!handler) {
            throw new GatewayError(
                "Upstream unavailable",
                502
            );
        }

        let timer;

        try {
            return await Promise.race([
                Promise.resolve().then(() => handler(context)),
                new Promise((_, reject) => {
                    timer = setTimeout(
                        () => reject(
                            new GatewayError(
                                "Upstream timeout",
                                504
                            )
                        ),
                        timeoutMs
                    );
                })
            ]);
        } finally {
            clearTimeout(timer);
        }
    }
}

// -------------------------------------------------------
// Gateway
// -------------------------------------------------------

class APIGateway extends EventEmitter {

    constructor({
        clients,
        routes,
        limiter,
        upstreams
    }) {
        super();

        this.clients = clients;
        this.routes = routes;
        this.limiter = limiter;
        this.upstreams = upstreams;

        this.metrics = {
            requests: 0,
            successes: 0,
            authenticationFailures: 0,
            authorizationFailures: 0,
            rateLimitFailures: 0,
            routingFailures: 0,
            upstreamFailures: 0
        };
    }

    async handle(request) {
        this.metrics.requests++;

        const traceId = crypto.randomUUID();

        try {
            if (
                !request ||
                typeof request.method !== "string" ||
                typeof request.path !== "string" ||
                !request.path.startsWith("/") ||
                request.path.length > 2048 ||
                !request.headers ||
                typeof request.headers !== "object"
            ) {
                throw new GatewayError("Invalid request");
            }

            const { route, parameters } =
                this.routes.resolve(
                    request.method,
                    request.path
                );

            let client = null;

            if (route.authenticated !== false) {
                client = this.clients.authenticate(
                    request.headers["x-api-key"]
                );

                if (client.clientId !== request.clientId) {
                    throw new AuthenticationError(
                        "Client identity mismatch"
                    );
                }
            }

            if (
                route.requiredRole &&
                (
                    !client ||
                    !client.roles.has(route.requiredRole)
                )
            ) {
                throw new AuthorizationError();
            }

            const quota = await this.limiter.consume(
                request.clientId
            );

            const result = await this.upstreams.forward(
                route.upstream,
                {
                    request,
                    parameters,
                    client,
                    traceId
                },
                route.timeoutMs
            );

            this.metrics.successes++;

            const response = {
                statusCode: 200,
                body: result,
                headers: {
                    "X-Trace-ID": traceId,
                    "X-RateLimit-Limit": String(quota.limit),
                    "X-RateLimit-Remaining": String(
                        quota.remaining
                    )
                }
            };

            this.emit("request:success", {
                traceId,
                routeId: route.id
            });

            return response;

        } catch (error) {
            if (error instanceof AuthenticationError) {
                this.metrics.authenticationFailures++;
            } else if (error instanceof AuthorizationError) {
                this.metrics.authorizationFailures++;
            } else if (error instanceof RateLimitError) {
                this.metrics.rateLimitFailures++;
            } else if (error instanceof RouteError) {
                this.metrics.routingFailures++;
            } else if (error.statusCode >= 500) {
                this.metrics.upstreamFailures++;
            }

            const statusCode = error.statusCode || 500;

            this.emit("request:failure", {
                traceId,
                statusCode,
                error: error.message
            });

            return {
                statusCode,
                body: {
                    error: error.message,
                    traceId
                },
                headers: {
                    "X-Trace-ID": traceId,
                    ...(error.retryAfter
                        ? {
                            "Retry-After": String(
                                error.retryAfter
                            )
                        }
                        : {})
                }
            };
        }
    }
}

// -------------------------------------------------------
// Application configuration
// -------------------------------------------------------

async function main() {
    const clients = new ClientRegistry();
    const routes = new RouteRegistry();
    const limiter = new AsyncRateLimiter(3, 60000);
    const upstreams = new UpstreamRegistry();

    clients.register(
        "application-001",
        "application-secret-key-2026",
        ["user"]
    );

    clients.register(
        "administrator-001",
        "administrator-secret-key-2026",
        ["user", "admin"]
    );

    routes.register({
        id: "user-profile",
        path: "/api/v1/users/{userId}",
        methods: ["GET"],
        upstream: "user-service",
        requiredRole: "user",
        authenticated: true,
        timeoutMs: 2000
    });

    routes.register({
        id: "admin-dashboard",
        path: "/api/v1/admin",
        methods: ["GET"],
        upstream: "admin-service",
        requiredRole: "admin",
        authenticated: true,
        timeoutMs: 2000
    });

    upstreams.register(
        "user-service",
        async ({ parameters, client }) => ({
            service: "user-service",
            userId: parameters.userId,
            authenticatedClient: client.clientId
        })
    );

    upstreams.register(
        "admin-service",
        async () => ({
            service: "admin-service",
            access: "granted"
        })
    );

    const gateway = new APIGateway({
        clients,
        routes,
        limiter,
        upstreams
    });

    gateway.on("request:success", event => {
        console.log("SUCCESS", event);
    });

    gateway.on("request:failure", event => {
        console.log("REJECTED", event);
    });

    const requests = [
        {
            method: "GET",
            path: "/api/v1/users/1001",
            clientId: "application-001",
            headers: {
                "x-api-key": "application-secret-key-2026"
            }
        },
        {
            method: "GET",
            path: "/api/v1/admin",
            clientId: "application-001",
            headers: {
                "x-api-key": "application-secret-key-2026"
            }
        },
        {
            method: "GET",
            path: "/api/v1/admin",
            clientId: "administrator-001",
            headers: {
                "x-api-key": "administrator-secret-key-2026"
            }
        }
    ];

    const responses = await Promise.all(
        requests.map(request => gateway.handle(request))
    );

    console.log("\nGATEWAY RESPONSES");

    for (const response of responses) {
        console.log(
            response.statusCode,
            response.body,
            response.headers
        );
    }

    console.log("\nMETRICS");
    console.log(gateway.metrics);
}

if (require.main === module) {
    main().catch(error => {
        console.error("Gateway initialization failed:", error);
        process.exitCode = 1;
    });
}

module.exports = {
    APIGateway,
    ClientRegistry,
    RouteRegistry,
    AsyncRateLimiter,
    UpstreamRegistry,
    GatewayError,
    AuthenticationError,
    AuthorizationError,
    RateLimitError
};
