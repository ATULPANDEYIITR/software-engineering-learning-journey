#include <algorithm>
#include <chrono>
#include <cctype>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <optional>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

// ---------------------------------------------------------
// Domain types
// ---------------------------------------------------------

enum class HttpMethod {
    GET,
    POST,
    PUT,
    PATCH,
    DELETE
};

enum class GatewayStatus {
    Success,
    AuthenticationFailed,
    AuthorizationFailed,
    RateLimited,
    RouteNotFound,
    MethodNotAllowed,
    UpstreamUnavailable
};

string methodName(HttpMethod method) {
    switch (method) {
        case HttpMethod::GET: return "GET";
        case HttpMethod::POST: return "POST";
        case HttpMethod::PUT: return "PUT";
        case HttpMethod::PATCH: return "PATCH";
        case HttpMethod::DELETE: return "DELETE";
    }

    throw invalid_argument("Unknown HTTP method");
}

HttpMethod parseMethod(const string& method) {
    if (method == "GET") return HttpMethod::GET;
    if (method == "POST") return HttpMethod::POST;
    if (method == "PUT") return HttpMethod::PUT;
    if (method == "PATCH") return HttpMethod::PATCH;
    if (method == "DELETE") return HttpMethod::DELETE;

    throw invalid_argument("Unsupported HTTP method");
}

struct Request {
    HttpMethod method;
    string path;
    string clientId;
    string apiKey;
};

struct Response {
    int statusCode;
    string body;
    string upstream;
    int remainingQuota;
};

struct Client {
    string id;
    string apiKey;
    set<string> roles;
    bool enabled = true;
};

struct Route {
    string id;
    string pattern;
    regex compiledPattern;
    set<HttpMethod> methods;
    string upstream;
    optional<string> requiredRole;
    bool authenticated = true;
};

// ---------------------------------------------------------
// Security-oriented input validation
// ---------------------------------------------------------

void validateIdentifier(const string& value) {
    if (
        value.empty() ||
        value.size() > 128 ||
        !all_of(
            value.begin(),
            value.end(),
            [](unsigned char c) {
                return isalnum(c) || c == '-' || c == '_';
            }
        )
    ) {
        throw invalid_argument("Invalid identifier");
    }
}

bool constantTimeEqual(
    const string& first,
    const string& second
) {
    if (first.size() != second.size()) {
        return false;
    }

    unsigned char difference = 0;

    for (size_t i = 0; i < first.size(); ++i) {
        difference |= static_cast<unsigned char>(
            first[i] ^ second[i]
        );
    }

    return difference == 0;
}

// ---------------------------------------------------------
// Client authentication registry
// ---------------------------------------------------------

class AuthenticationService {

private:
    unordered_map<string, Client> clients;

public:

    void registerClient(Client client) {
        validateIdentifier(client.id);

        if (
            client.apiKey.size() < 16 ||
            client.roles.empty() ||
            clients.count(client.id)
        ) {
            throw invalid_argument(
                "Invalid or duplicate client"
            );
        }

        clients.emplace(client.id, move(client));
    }

    const Client& authenticate(
        const string& clientId,
        const string& suppliedKey
    ) const {

        auto it = clients.find(clientId);

        if (it == clients.end()) {
            throw runtime_error("Authentication failed");
        }

        const Client& client = it->second;

        if (
            !client.enabled ||
            !constantTimeEqual(client.apiKey, suppliedKey)
        ) {
            throw runtime_error("Authentication failed");
        }

        return client;
    }
};

// ---------------------------------------------------------
// Routing engine
// ---------------------------------------------------------

class RoutingEngine {

private:
    vector<Route> routes;

    static string compilePattern(const string& pattern) {
        if (
            pattern.empty() ||
            pattern.front() != '/' ||
            pattern.find("..") != string::npos
        ) {
            throw invalid_argument("Invalid route pattern");
        }

        string expression = "^";
        set<string> parameters;

        for (size_t i = 0; i < pattern.size(); ++i) {
            char c = pattern[i];

            if (c == '{') {
                size_t end = pattern.find('}', i);

                if (end == string::npos) {
                    throw invalid_argument(
                        "Unclosed route parameter"
                    );
                }

                string name = pattern.substr(
                    i + 1,
                    end - i - 1
                );

                if (
                    name.empty() ||
                    !all_of(
                        name.begin(),
                        name.end(),
                        [](unsigned char ch) {
                            return isalnum(ch) || ch == '_';
                        }
                    ) ||
                    !parameters.insert(name).second
                ) {
                    throw invalid_argument(
                        "Invalid route parameter"
                    );
                }

                expression += "([^/]+)";
                i = end;

            } else if (c == '}') {
                throw invalid_argument(
                    "Unexpected route delimiter"
                );

            } else if (
                isalnum(static_cast<unsigned char>(c)) ||
                c == '/' || c == '-' || c == '_' || c == '.'
            ) {
                expression += c;

            } else {
                expression += '\\';
                expression += c;
            }
        }

        expression += "$";
        return expression;
    }

public:

    void registerRoute(
        const string& id,
        const string& pattern,
        set<HttpMethod> methods,
        const string& upstream,
        optional<string> requiredRole = nullopt,
        bool authenticated = true
    ) {

        validateIdentifier(id);
        validateIdentifier(upstream);

        if (methods.empty()) {
            throw invalid_argument("Route needs HTTP methods");
        }

        for (const auto& existing : routes) {
            if (existing.id == id) {
                throw invalid_argument("Duplicate route ID");
            }

            if (existing.pattern == pattern) {
                for (auto method : methods) {
                    if (existing.methods.count(method)) {
                        throw invalid_argument(
                            "Conflicting route"
                        );
                    }
                }
            }
        }

        if (requiredRole) {
            validateIdentifier(*requiredRole);
        }

        routes.push_back({
            id,
            pattern,
            regex(compilePattern(pattern)),
            move(methods),
            upstream,
            requiredRole,
            authenticated
        });
    }

    const Route& resolve(
        HttpMethod method,
        const string& path
    ) const {

        bool pathFound = false;

        for (const auto& route : routes) {
            if (regex_match(path, route.compiledPattern)) {
                pathFound = true;

                if (route.methods.count(method)) {
                    return route;
                }
            }
        }

        if (pathFound) {
            throw domain_error("METHOD_NOT_ALLOWED");
        }

        throw out_of_range("ROUTE_NOT_FOUND");
    }
};

// ---------------------------------------------------------
// Token bucket rate limiter
// ---------------------------------------------------------

class TokenBucketLimiter {

private:

    struct Bucket {
        double tokens;
        chrono::steady_clock::time_point lastRefill;
    };

    unordered_map<string, Bucket> buckets;

    const double capacity;
    const double refillPerSecond;

public:

    TokenBucketLimiter(
        double capacity,
        double refillPerSecond
    )
        : capacity(capacity),
          refillPerSecond(refillPerSecond) {

        if (
            capacity <= 0 ||
            refillPerSecond <= 0
        ) {
            throw invalid_argument(
                "Invalid token bucket configuration"
            );
        }
    }

    pair<bool, int> consume(const string& clientId) {

        auto now = chrono::steady_clock::now();

        auto [it, inserted] = buckets.try_emplace(
            clientId,
            Bucket{capacity, now}
        );

        Bucket& bucket = it->second;

        double elapsed = chrono::duration<double>(
            now - bucket.lastRefill
        ).count();

        bucket.tokens = min(
            capacity,
            bucket.tokens + elapsed * refillPerSecond
        );

        bucket.lastRefill = now;

        if (bucket.tokens < 1.0) {
            double waitSeconds =
                (1.0 - bucket.tokens) / refillPerSecond;

            return {
                false,
                static_cast<int>(waitSeconds) + 1
            };
        }

        bucket.tokens -= 1.0;

        return {
            true,
            static_cast<int>(bucket.tokens)
        };
    }
};

// ---------------------------------------------------------
// Upstream service registry
// ---------------------------------------------------------

class UpstreamRegistry {

private:
    map<string, string> services;

public:

    void registerService(
        const string& name,
        const string& description
    ) {
        validateIdentifier(name);

        if (
            description.empty() ||
            services.count(name)
        ) {
            throw invalid_argument(
                "Invalid upstream registration"
            );
        }

        services.emplace(name, description);
    }

    bool available(const string& name) const {
        return services.count(name) > 0;
    }

    string invoke(const string& name) const {
        auto it = services.find(name);

        if (it == services.end()) {
            throw runtime_error("UPSTREAM_UNAVAILABLE");
        }

        return it->second;
    }
};

// ---------------------------------------------------------
// Gateway governance engine
// ---------------------------------------------------------

class APIGateway {

private:

    AuthenticationService authentication;
    RoutingEngine routing;
    TokenBucketLimiter limiter;
    UpstreamRegistry upstreams;

    map<string, uint64_t> metrics;

public:

    APIGateway(
        double bucketCapacity,
        double refillRate
    )
        : limiter(bucketCapacity, refillRate) {}

    AuthenticationService& clients() {
        return authentication;
    }

    RoutingEngine& routes() {
        return routing;
    }

    UpstreamRegistry& services() {
        return upstreams;
    }

    Response handle(const Request& request) {

        metrics["total"]++;

        try {
            if (
                request.path.empty() ||
                request.path.front() != '/' ||
                request.path.size() > 2048
            ) {
                throw invalid_argument("Invalid request path");
            }

            const Route& route = routing.resolve(
                request.method,
                request.path
            );

            if (route.authenticated) {
                const Client& client =
                    authentication.authenticate(
                        request.clientId,
                        request.apiKey
                    );

                if (
                    route.requiredRole &&
                    !client.roles.count(*route.requiredRole)
                ) {
                    metrics["authorization_failures"]++;

                    return {
                        403,
                        "Insufficient permissions",
                        "",
                        0
                    };
                }
            }

            auto [allowed, remaining] =
                limiter.consume(request.clientId);

            if (!allowed) {
                metrics["rate_limit_rejections"]++;

                return {
                    429,
                    "Rate limit exceeded",
                    "",
                    remaining
                };
            }

            if (!upstreams.available(route.upstream)) {
                metrics["upstream_failures"]++;

                return {
                    502,
                    "Upstream unavailable",
                    route.upstream,
                    remaining
                };
            }

            string result = upstreams.invoke(route.upstream);

            metrics["successful"]++;

            return {
                200,
                result,
                route.upstream,
                remaining
            };

        } catch (const domain_error& error) {
            if (string(error.what()) == "METHOD_NOT_ALLOWED") {
                metrics["method_rejections"]++;

                return {
                    405,
                    "Method not allowed",
                    "",
                    0
                };
            }

            return {
                400,
                error.what(),
                "",
                0
            };

        } catch (const out_of_range&) {
            metrics["routing_failures"]++;

            return {
                404,
                "Route not found",
                "",
                0
            };

        } catch (const invalid_argument& error) {
            metrics["validation_failures"]++;

            return {
                400,
                error.what(),
                "",
                0
            };

        } catch (const exception&) {
            metrics["authentication_failures"]++;

            return {
                401,
                "Authentication failed",
                "",
                0
            };
        }
    }

    void printMetrics() const {
        cout << "\nGATEWAY METRICS\n";

        for (const auto& [name, value] : metrics) {
            cout << name << ": " << value << '\n';
        }
    }
};

// ---------------------------------------------------------
// Demonstration
// ---------------------------------------------------------

int main() {

    try {
        APIGateway gateway(3.0, 0.5);

        gateway.clients().registerClient({
            "user-001",
            "user-secret-key-2026",
            {"user"},
            true
        });

        gateway.clients().registerClient({
            "admin-001",
            "admin-secret-key-2026",
            {"user", "admin"},
            true
        });

        gateway.services().registerService(
            "user-service",
            "User profile service"
        );

        gateway.services().registerService(
            "admin-service",
            "Administrative service"
        );

        gateway.routes().registerRoute(
            "user-profile",
            "/api/v1/users/{userId}",
            {HttpMethod::GET},
            "user-service",
            "user"
        );

        gateway.routes().registerRoute(
            "admin-dashboard",
            "/api/v1/admin",
            {HttpMethod::GET},
            "admin-service",
            "admin"
        );

        vector<Request> requests = {
            {
                HttpMethod::GET,
                "/api/v1/users/1001",
                "user-001",
                "user-secret-key-2026"
            },
            {
                HttpMethod::GET,
                "/api/v1/admin",
                "user-001",
                "user-secret-key-2026"
            },
            {
                HttpMethod::GET,
                "/api/v1/admin",
                "admin-001",
                "admin-secret-key-2026"
            },
            {
                HttpMethod::POST,
                "/api/v1/users/1001",
                "user-001",
                "user-secret-key-2026"
            },
            {
                HttpMethod::GET,
                "/api/v1/unknown",
                "user-001",
                "user-secret-key-2026"
            }
        };

        cout << "API GATEWAY EXECUTION\n";

        for (const auto& request : requests) {
            Response response = gateway.handle(request);

            cout
                << methodName(request.method)
                << " "
                << request.path
                << " -> "
                << response.statusCode
                << " | "
                << response.body
                << " | Upstream: "
                << response.upstream
                << '\n';
        }

        gateway.printMetrics();

    } catch (const exception& error) {
        cerr << "Gateway initialization error: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}
