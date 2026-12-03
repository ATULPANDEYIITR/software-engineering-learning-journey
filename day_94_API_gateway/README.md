# API Gateway: Routing, Authentication, and Rate Limiting

## 1. System Architecture

An API Gateway is an entry point between API consumers and backend services. It receives client requests, applies configured policies, selects an upstream service, and returns the upstream response.

The gateway provides a centralized location for request routing, authentication, authorization, traffic control, and operational monitoring.

The implementation contains five independent technical perspectives:

| Deliverable | Engineering responsibility |
|---|---|
| Python | Repository-independent API gateway simulation and testing |
| JavaScript | Asynchronous, event-driven gateway |
| C++17 | Efficient routing and token-bucket enforcement |
| Java 17 | Enterprise gateway domain model and services |
| PostgreSQL | Persistent configuration, authorization, rate accounting, and audit |

## 2. API Gateway Request Lifecycle

A typical request follows this sequence:

1. A client submits an HTTP request.
2. The gateway validates the request structure.
3. The routing engine identifies the matching route.
4. Authentication verifies the client credentials.
5. Authorization evaluates the client's roles and permissions.
6. Rate limiting determines whether the request can proceed.
7. The gateway selects the configured upstream.
8. The upstream processes the request.
9. The gateway returns the response.
10. Metrics and audit information are recorded.

Architecture:

    API Consumer
         |
         v
    API Gateway
         |
         v
    Request Validation
         |
         v
    Route Resolution
         |
         v
    Authentication
         |
         v
    Authorization
         |
         v
    Rate Limiting
         |
         v
    Upstream Selection
         |
         v
    Backend Service
         |
         v
    Gateway Response
         |
         v
    Metrics and Audit

The gateway must reject unauthorized or excessive requests before forwarding them to backend services.

## 3. Routing

### 3.1 Routing Fundamentals

Routing determines which backend service receives a request.

A routing rule generally contains:

- Route identifier
- HTTP method
- URL path or path pattern
- Upstream service
- Authentication requirement
- Authorization requirement
- Request timeout
- Route activation status

Example route configuration:

| Method | Gateway path | Upstream |
|---|---|---|
| GET | `/api/v1/users/{userId}` | User Service |
| GET | `/api/v1/admin` | Admin Service |
| POST | `/api/v1/payments` | Payment Service |

The gateway distinguishes between HTTP methods even when two requests use the same path.

A matching path with an unsupported HTTP method should produce HTTP 405. An unknown path should produce HTTP 404.

### 3.2 Path Parameters

Path parameters allow routes to handle multiple resources through a common definition.

For example:

- `/api/v1/users/1001`
- `/api/v1/users/1002`
- `/api/v1/users/1003`

All three requests match `/api/v1/users/{userId}`.

The gateway extracts the identifier and supplies it to the selected upstream.

### 3.3 Route Matching

The Python, JavaScript, C++17, and Java implementations use compiled regular expressions to recognize parameterized paths.

Compiling patterns during configuration avoids repeatedly compiling the same expression for every request.

The PostgreSQL implementation uses exact configured-pattern lookup. It deliberately separates database route configuration from application-level parameterized path matching.

### 3.4 Upstream Selection

An upstream is the backend destination associated with a route.

An upstream configuration can include:

- Service name
- Base URL
- Connection timeout
- Request timeout
- Health status

The PostgreSQL implementation stores upstream configuration and health status.

The other implementations use an upstream registry containing executable handlers.

An upstream that is unavailable must not be treated as a successful request. The gateway returns an appropriate server error, such as HTTP 502.

### 3.5 Routing Failure Conditions

| Condition | HTTP status |
|---|---:|
| Unknown route | 404 |
| Unsupported method | 405 |
| Invalid request | 400 |
| Upstream unavailable | 502 |
| Upstream timeout | 504 |

Production routing also requires careful handling of URL normalization, percent-encoding, query strings, path traversal, and overlapping route patterns.

## 4. Authentication

### 4.1 Authentication Fundamentals

Authentication verifies the identity of an API consumer.

The implementations use API keys as an example of application authentication.

A client submits an API key through the `X-API-Key` request header.

The gateway compares the supplied credential with the registered client credential.

The decision is independent of route selection.

### 4.2 API Key Management

A client registry maintains:

- Client identifier
- Credential digest
- Account status
- Assigned roles
- Registration information

The Python implementation uses SHA-256 digests and constant-time digest comparison.

JavaScript uses Node.js cryptographic functions and timing-safe comparison.

Java 17 uses the standard cryptographic API.

C++17 demonstrates credential comparison but does not provide production-grade credential storage or cryptographic key management.

PostgreSQL stores SHA-256 credential digests rather than plaintext API keys.

High-entropy API keys are suitable for digest-based verification. Passwords require dedicated password-hashing algorithms.

### 4.3 Client States

| Client state | Authentication behavior |
|---|---|
| ACTIVE | Authentication permitted |
| DISABLED | Authentication rejected |
| REVOKED | Authentication rejected |

Credential expiration and rotation should also be enforced.

### 4.4 Authentication Failure

Typical authentication failures include:

- Missing API key
- Invalid API key
- Disabled client
- Revoked credential
- Expired credential
- Client identity mismatch

The implementations return HTTP 401 when authentication fails.

Authentication must occur before protected upstream services receive requests.

## 5. Authorization

Authentication and authorization are separate security operations.

Authentication answers:

**Who is making the request?**

Authorization answers:

**What is this client permitted to access?**

### 5.1 Role-Based Access Control

Role-Based Access Control (RBAC) assigns permissions through roles.

The example system defines:

| Role | Access |
|---|---|
| user | Standard user APIs |
| admin | Administrative APIs |
| service | Internal service operations |

A route can specify a required role.

For example, `/api/v1/admin` requires the `admin` role.

An authenticated user without that role receives HTTP 403.

### 5.2 Authorization Workflow

    Client Credentials
          |
          v
    Authentication
          |
          v
    Client Identity
          |
          v
    Assigned Roles
          |
          v
    Route Permission
          |
       +--+--+
       |     |
     Allow  Deny
       |     |
    Forward 403

The Python, JavaScript, C++17, Java, and PostgreSQL implementations all maintain an explicit distinction between authentication and authorization.

## 6. Rate Limiting

### 6.1 Rate Limiting Fundamentals

Rate limiting controls how frequently a client can submit requests.

Its principal objectives are:

- Prevent excessive API consumption.
- Reduce resource exhaustion.
- Protect backend services.
- Enforce client quotas.
- Improve traffic fairness.
- Control abuse and automated request floods.

A rate-limit policy defines:

- Client or identity scope
- Request allowance
- Time interval
- Enforcement algorithm
- Rejection behavior

Example:

| Client category | Request limit | Time window |
|---|---:|---:|
| Standard application | 100 | 60 seconds |
| Administrative application | 30 | 60 seconds |
| Payment application | 10 | 60 seconds |

These values are illustrative policy settings.

### 6.2 Fixed-Window Algorithm

A fixed-window limiter divides time into equal intervals.

For a 100-request-per-minute policy:

- Requests 1 through 100 are accepted.
- Subsequent requests within that window are rejected.
- The counter resets when the next window begins.

Conceptually:

    window = floor(current_time / window_size)

    if current_count < request_limit:
        increment counter
        allow request
    else:
        reject request

Advantages:

- Simple implementation.
- Low computational overhead.
- Straightforward persistent storage.

Limitation:

Requests can accumulate near a window boundary. This creates a burst that may exceed the intended average traffic rate.

The Python, JavaScript, and PostgreSQL implementations demonstrate fixed-window enforcement.

### 6.3 Token-Bucket Algorithm

The token-bucket algorithm maintains a bucket containing a limited number of tokens.

Each accepted request consumes one token.

Tokens are replenished over time.

Let:

- \(C\) = bucket capacity
- \(R\) = refill rate per second
- \(\Delta t\) = elapsed time
- \(T\) = available tokens

The refill calculation is:

\[
T_{\text{new}} =
\min(C,T_{\text{old}}+R\Delta t)
\]

A request is accepted when:

\[
T_{\text{new}}\geq 1
\]

After acceptance:

\[
T_{\text{remaining}}=T_{\text{new}}-1
\]

This allows controlled bursts while maintaining an average refill rate.

The C++17 and Java 17 implementations use token-bucket rate limiting.

### 6.4 Sliding-Window Algorithm

A sliding-window limiter evaluates requests over a continuously moving interval rather than fixed calendar boundaries.

It provides smoother traffic control than a basic fixed-window limiter.

Its implementation generally requires timestamp tracking or weighted aggregation of adjacent windows.

### 6.5 Rate-Limit Responses

When the client exceeds its quota, the gateway returns HTTP 429.

Useful response headers include:

| Header | Purpose |
|---|---|
| `X-RateLimit-Limit` | Configured request allowance |
| `X-RateLimit-Remaining` | Remaining quota |
| `Retry-After` | Suggested waiting period |

### 6.6 Distributed Rate Limiting

An in-memory counter is local to a gateway instance.

For example, three gateway instances each enforcing 100 requests per minute could collectively allow approximately 300 requests per minute if they do not share state.

Distributed deployments require coordinated counters.

A shared data store must provide atomic updates to avoid concurrent requests bypassing the quota.

The PostgreSQL implementation demonstrates atomic fixed-window counter updates using `INSERT ... ON CONFLICT DO UPDATE`.

Production deployments may use a shared Redis-based limiter, a distributed gateway data plane, or another atomic centralized enforcement mechanism.

## 7. HTTP Status Codes

The gateway uses standard HTTP status codes to communicate request outcomes.

| Status | Meaning | Gateway condition |
|---|---|---|
| 200 | OK | Successful upstream operation |
| 400 | Bad Request | Invalid request |
| 401 | Unauthorized | Authentication failure |
| 403 | Forbidden | Authorization failure |
| 404 | Not Found | Unknown route |
| 405 | Method Not Allowed | Unsupported HTTP method |
| 429 | Too Many Requests | Rate-limit rejection |
| 502 | Bad Gateway | Upstream failure |
| 504 | Gateway Timeout | Upstream timeout |

The distinction between HTTP 401 and HTTP 403 is important.

A 401 response indicates that the client's identity has not been successfully authenticated.

A 403 response indicates that the request is not permitted under the applicable authorization policy.

## 8. Python Implementation

The Python file models the gateway as a collection of cooperating services.

### Components

| Component | Responsibility |
|---|---|
| `AuthenticationService` | Client registration and API-key verification |
| `RoutingService` | Route registration and resolution |
| `FixedWindowRateLimiter` | Per-client request accounting |
| `UpstreamRegistry` | Backend handler registration |
| `APIGateway` | Request orchestration |
| `GatewayMetrics` | Operational counters |

### Design Decisions

Dataclasses represent immutable requests, responses, routes, and client records.

Enums represent gateway states.

Dictionaries provide average constant-time lookup for clients and rate-limit buckets.

Regular expressions support path parameter extraction.

Exceptions separate authentication, authorization, routing, and configuration failures.

The automated tests cover:

- Successful route resolution.
- Invalid credentials.
- Authorization rejection.
- Administrative access.
- Rate-limit rejection.
- Missing routes.
- Unsupported methods.
- Client identity mismatch.

The implementation uses an in-memory fixed-window limiter. It is suitable for simulation and single-process learning, not distributed production enforcement.

## 9. JavaScript Implementation

The JavaScript implementation emphasizes asynchronous execution and event-driven behavior.

### Components

| Component | Responsibility |
|---|---|
| `ClientRegistry` | Client credential and role management |
| `RouteRegistry` | Route registration and matching |
| `AsyncRateLimiter` | Serialized asynchronous quota updates |
| `UpstreamRegistry` | Asynchronous backend execution |
| `APIGateway` | Request processing and response generation |

### Event-Driven Architecture

The gateway extends Node.js `EventEmitter`.

It emits:

- `request:success`
- `request:failure`

This separates request processing from operational monitoring.

A monitoring subscriber can observe events without changing routing or authentication logic.

### Asynchronous Processing

The upstream registry accepts asynchronous handlers.

`Promise.race()` enforces an upstream timeout from the gateway's perspective.

The rate limiter uses per-client promise chaining to serialize updates within the JavaScript process.

This does not provide distributed synchronization between multiple Node.js processes.

### Security Considerations

The client registry uses private class fields to restrict direct access to stored credentials.

Timing-safe digest comparison reduces credential-comparison timing leakage.

The implementation does not expose internal stack traces in API responses.

## 10. C++17 Implementation

The C++ implementation focuses on efficient domain modeling and request processing.

### Components

| Component | Responsibility |
|---|---|
| `AuthenticationService` | Client authentication |
| `RoutingEngine` | Route matching |
| `TokenBucketLimiter` | Token-bucket traffic control |
| `UpstreamRegistry` | Backend registration |
| `APIGateway` | Central request-processing engine |

### Data Structures

- `unordered_map` maintains client and rate-limit records.
- `vector` stores configured routes.
- `set` maintains unique methods and roles.
- `map` maintains deterministic service and metric records.
- `optional` represents optional role requirements.

### Performance

The client registry offers average constant-time lookup.

The token-bucket registry also provides average constant-time lookup.

Route matching evaluates registered route patterns sequentially. For \(n\) routes, worst-case route lookup is approximately \(O(n)\), excluding regular-expression matching costs.

A large production gateway would benefit from a trie or another indexed routing structure.

### Concurrency Limitation

The C++ token-bucket implementation is intentionally single-threaded.

Concurrent production request processing would require synchronization around shared bucket state, such as a mutex or carefully designed sharded data structures.

The example credential comparison is not a substitute for secure credential storage or a complete cryptographic authentication design.

## 11. Java 17 Implementation

The Java implementation models an enterprise-oriented gateway using explicit domain types and service boundaries.

### Components

| Component | Responsibility |
|---|---|
| `AuthenticationService` | Credential verification and client status |
| `RoutingService` | Route registration and matching |
| `TokenBucketRateLimiter` | Concurrent rate enforcement |
| `UpstreamService` | Backend service execution |
| `GatewayMetrics` | Concurrent operational counters |
| `GatewayService` | Complete gateway request lifecycle |

### Java 17 Features

The implementation uses:

- Records for immutable domain objects.
- Enums for HTTP methods and gateway states.
- Interfaces for upstream handlers.
- `ConcurrentHashMap` for concurrent registries.
- `AtomicLong` for operational counters.
- `synchronized` for per-bucket state updates.
- `Optional` for optional authorization requirements.
- Standard cryptographic APIs for API-key digest verification.

### State Management

Client status is explicitly modeled as:

- ACTIVE
- DISABLED
- REVOKED

The authentication service updates client status through atomic map operations.

A disabled or revoked client cannot authenticate successfully.

### Enterprise Considerations

The gateway uses separate service classes rather than placing all behavior inside the entry-point method.

This allows routing, authentication, rate limiting, upstream execution, and metrics to evolve independently.

The example includes a concurrent in-memory limiter. A multi-instance enterprise gateway requires shared distributed state.

The route timeout is part of the route domain model. Actual timeout enforcement and cancellation should be implemented by the production HTTP client and upstream execution layer.

## 12. PostgreSQL Database Architecture

The PostgreSQL implementation provides persistent storage for gateway configuration, client authorization, rate-limit accounting, and request auditing.

### Relational Model

    api_clients
        |
        +---- client_roles ---- gateway_roles
        |
        +---- client_rate_policies ---- rate_limit_policies
        |
        +---- rate_limit_counters

    gateway_routes
        |
        +---- upstream_services

    gateway_request_logs
        |
        +---- api_clients
        |
        +---- gateway_routes

### Table Responsibilities

| Table | Purpose |
|---|---|
| `api_clients` | API consumer identities and credential digests |
| `gateway_roles` | Available authorization roles |
| `client_roles` | Client-to-role assignments |
| `upstream_services` | Backend service configuration |
| `gateway_routes` | Gateway routing definitions |
| `rate_limit_policies` | Traffic-control policies |
| `client_rate_policies` | Client-specific quota assignments |
| `rate_limit_counters` | Persistent request counters |
| `gateway_request_logs` | Request audit and operational records |

### Integrity Enforcement

Primary keys uniquely identify records.

Foreign keys maintain relationships between clients, routes, services, roles, and policies.

Unique constraints prevent duplicate client codes and conflicting route definitions.

Check constraints validate request limits, time windows, HTTP methods, response statuses, and timeout values.

Indexes support common route, client, status, and time-based queries.

### Database Functions

The SQL implementation includes:

| Function | Responsibility |
|---|---|
| `authenticate_client` | Verify client credentials |
| `client_has_role` | Check authorization |
| `resolve_route` | Retrieve route configuration |
| `consume_rate_limit` | Atomically update request counters |
| `process_gateway_request` | Execute the database-side policy workflow |
| `validate_request_log` | Enforce audit consistency |

The `disable_upstream` procedure changes the operational state of a backend service.

### Atomic Rate-Limit Processing

The rate-limit function uses an atomic UPSERT.

The primary key identifies a specific client, policy, and time window.

When multiple transactions update the same counter, PostgreSQL coordinates conflicting writes.

This prevents simple concurrent counter-update races.

### Request Auditing

The request log stores:

- Trace identifier
- Client identifier
- Route identifier
- HTTP method
- Request path
- Response status
- Gateway request state
- Processing latency
- Timestamp

The daily reporting view aggregates traffic and failures.

The SQL script also includes CTE-based client activity analysis and operational validation queries.

### Database and Gateway Responsibilities

PostgreSQL stores configuration, policies, counters, and audit information.

The application gateway performs actual HTTP routing, request forwarding, network-level authentication integration, upstream timeout management, and health-check execution.

The database workflow is an educational policy-processing model, not a replacement for an HTTP gateway server.

## 13. Comparison of Rate-Limiting Algorithms

| Property | Fixed Window | Sliding Window | Token Bucket |
|---|---|---|---|
| Implementation complexity | Low | Medium to high | Medium |
| Burst handling | Boundary bursts | Smoother control | Controlled bursts |
| State requirements | Counter | Timestamp or weighted counters | Token count and refill time |
| Memory requirements | Low | Higher | Low |
| Distributed enforcement | Requires shared counters | Requires shared state | Requires shared state |
| Best suited for | Simple quotas | Smoother traffic limits | APIs allowing controlled bursts |

The correct algorithm depends on the traffic pattern, acceptable burst size, storage requirements, and consistency guarantees.

## 14. Security Architecture

A production gateway should enforce multiple independent security controls.

### Credential Protection

- Generate high-entropy API keys.
- Store credential digests rather than plaintext keys.
- Rotate credentials periodically.
- Support immediate credential revocation.
- Avoid exposing credentials in logs.
- Use secure secret-management systems.

### Transport Security

Use HTTPS for external and internal service communication.

Certificate verification should remain enabled.

Backend services should not trust arbitrary client-supplied identity headers.

### Authorization

Apply least-privilege access.

Clients should receive only the roles required by their applications.

Administrative endpoints should use stronger access controls.

### Request Validation

Validate:

- HTTP method
- Request path
- Header sizes
- Body sizes
- Content type
- Query parameters
- Path parameters
- Request timeouts

### Abuse Prevention

Use rate limits, request-size limits, concurrency limits, and connection limits.

Monitor abnormal request patterns and repeated authentication failures.

### Logging

Record request identifiers, decisions, status codes, and latency.

Avoid logging API keys, passwords, access tokens, or sensitive request bodies.

## 15. Performance and Scalability

The gateway introduces an additional processing layer, so its performance depends on both policy evaluation and upstream execution.

Important performance considerations include:

- Compile route patterns during configuration.
- Use indexed route lookup.
- Cache validated client information carefully.
- Avoid unnecessary database queries.
- Use atomic distributed counters.
- Apply connection pooling.
- Configure upstream timeouts.
- Limit concurrent upstream requests.
- Monitor latency percentiles.
- Partition large audit tables.
- Expire obsolete rate-limit counters.

### Complexity Comparison

| Operation | Expected complexity |
|---|---|
| Client lookup using hash maps | O(1) average |
| Role lookup using hash sets | O(1) average |
| Python and JavaScript route scan | O(n) route checks |
| C++ route scan | O(n) route checks |
| Java route scan | O(n) route checks |
| Fixed-window counter update | O(1) average |
| Token-bucket update | O(1) average |
| Indexed PostgreSQL lookup | Depends on index and selectivity |

Here, \(n\) represents the number of configured routes.

## 16. Failure Handling

The gateway must distinguish policy failures from infrastructure failures.

| Failure | Expected behavior |
|---|---|
| Invalid request | Reject with 400 |
| Missing credentials | Reject with 401 |
| Insufficient role | Reject with 403 |
| Unknown endpoint | Reject with 404 |
| Unsupported method | Reject with 405 |
| Quota exceeded | Reject with 429 |
| Backend unavailable | Return 502 |
| Backend timeout | Return 504 |

Production systems should also consider:

- Circuit breakers
- Retry policies
- Retry budgets
- Connection pooling
- Upstream health checks
- Graceful degradation
- Distributed tracing
- Idempotency for retryable operations

Retries should be applied carefully. Repeating a non-idempotent payment or transaction request can create duplicate operations.

## 17. Execution

### Python

Requirements: Python 3.10 or newer.

Run the script directly using Python.

The included tests exercise route resolution, authentication, authorization, and rate limiting before displaying the gateway demonstration.

### JavaScript

Requirements: Node.js 18 or newer.

Execute the file using Node.js.

The program demonstrates asynchronous request processing, event notifications, and gateway metrics.

### C++17

Requirements: A C++17-compatible compiler.

The program uses only the standard library.

Compile with C++17 enabled and execute the resulting program.

### Java 17

Requirements: JDK 17.

The program is a standalone Java application with one public class.

Compile `ApiGatewayDemo.java` and run `ApiGatewayDemo`.

### PostgreSQL

Requirements: PostgreSQL 15 or newer.

Execute the complete SQL script in a database where the executing user has permission to create schemas, tables, functions, triggers, and procedures.

The script recreates the `api_gateway` schema, inserts sample data, defines the processing functions, and runs demonstration queries.

## 18. Implementation Limitations

The five implementations deliberately use different engineering models.

| Area | Implementation limitation |
|---|---|
| Python | In-memory client registry and fixed-window counters |
| JavaScript | Per-process asynchronous synchronization |
| C++17 | Single-threaded demonstration and simplified credential storage |
| Java 17 | In-memory service registry and rate limiter |
| PostgreSQL | Configuration and policy engine rather than an HTTP forwarding server |

None of the in-memory implementations provides shared quota enforcement across multiple gateway instances.

The SQL demonstration supports exact configured-path matching rather than complete production URL-template routing.

Real upstream networking, TLS termination, distributed identity management, and external secret management are outside the executable scope of these examples.

These boundaries distinguish an API gateway's policy-processing model from a fully deployed, distributed API management platform.
