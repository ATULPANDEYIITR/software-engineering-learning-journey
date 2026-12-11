import java.util.*;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/**
 * SYSTEM DESIGN PROCESS
 *
 * Enterprise-oriented functional and non-functional requirement
 * management and architecture governance.
 *
 * Java 17
 * External dependencies: None
 *
 * Features:
 * - Explicit domain types and immutable records
 * - Requirement lifecycle management
 * - Stakeholder management
 * - MoSCoW prioritization
 * - Dependency graph validation
 * - Quality attribute policies
 * - Approval and implementation state transitions
 * - Capacity planning
 * - Availability SLO calculations
 * - Architecture decision records
 * - Risk assessment
 * - Design readiness evaluation
 * - Audit events
 */
public class SystemDesignProcess {

    // ========================================================
    // ENUMERATIONS
    // ========================================================

    enum RequirementType {
        FUNCTIONAL,
        NON_FUNCTIONAL
    }

    enum Priority {
        MUST,
        SHOULD,
        COULD,
        WONT
    }

    enum Status {
        PROPOSED,
        APPROVED,
        IMPLEMENTED,
        VERIFIED,
        REJECTED
    }

    enum QualityAttribute {
        PERFORMANCE,
        AVAILABILITY,
        SECURITY,
        SCALABILITY,
        RELIABILITY,
        MAINTAINABILITY,
        OBSERVABILITY
    }

    enum RiskLevel {
        LOW,
        MEDIUM,
        HIGH,
        CRITICAL
    }

    // ========================================================
    // CUSTOM EXCEPTIONS
    // ========================================================

    static class DesignException extends RuntimeException {
        DesignException(String message) {
            super(message);
        }
    }

    static class ValidationException extends DesignException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class ConflictException extends DesignException {
        ConflictException(String message) {
            super(message);
        }
    }

    // ========================================================
    // VALIDATION UTILITIES
    // ========================================================

    static String requireText(String value, String field) {
        if (value == null || value.isBlank()) {
            throw new ValidationException(
                field + " cannot be empty."
            );
        }

        return value.trim();
    }

    static double requirePositive(double value, String field) {
        if (!Double.isFinite(value) || value <= 0) {
            throw new ValidationException(
                field + " must be positive."
            );
        }

        return value;
    }

    // ========================================================
    // STAKEHOLDER DOMAIN
    // ========================================================

    record Stakeholder(
        String id,
        String name,
        String role,
        int influence,
        int interest
    ) {
        Stakeholder {
            requireText(id, "Stakeholder ID");
            requireText(name, "Stakeholder name");
            requireText(role, "Stakeholder role");

            if (influence < 1 || influence > 5 ||
                interest < 1 || interest > 5) {
                throw new ValidationException(
                    "Influence and interest must be between 1 and 5."
                );
            }
        }
    }

    // ========================================================
    // REQUIREMENT DOMAIN
    // ========================================================

    record Requirement(
        String id,
        String title,
        String description,
        RequirementType type,
        Priority priority,
        QualityAttribute qualityAttribute,
        String measurableTarget,
        List<String> acceptanceCriteria,
        String stakeholder,
        Set<String> dependencies,
        double effort,
        Status status
    ) {
        Requirement {
            requireText(id, "Requirement ID");
            requireText(title, "Requirement title");
            requireText(description, "Description");
            requireText(stakeholder, "Stakeholder");

            Objects.requireNonNull(type);
            Objects.requireNonNull(priority);
            Objects.requireNonNull(status);

            if (description.length() < 10) {
                throw new ValidationException(
                    "Requirement description is too short."
                );
            }

            acceptanceCriteria = List.copyOf(acceptanceCriteria);
            dependencies = Set.copyOf(dependencies);

            if (acceptanceCriteria.isEmpty() ||
                acceptanceCriteria.stream().anyMatch(
                    value -> value == null || value.isBlank()
                )) {
                throw new ValidationException(
                    "Valid acceptance criteria are required."
                );
            }

            requirePositive(effort, "Effort");

            if (type == RequirementType.NON_FUNCTIONAL) {
                Objects.requireNonNull(
                    qualityAttribute,
                    "Non-functional requirements need a quality attribute."
                );

                requireText(measurableTarget, "Measurable target");

            } else if (qualityAttribute != null ||
                       measurableTarget != null) {
                throw new ValidationException(
                    "Functional requirements cannot contain NFR targets."
                );
            }
        }

        Requirement withStatus(Status next) {
            return new Requirement(
                id,
                title,
                description,
                type,
                priority,
                qualityAttribute,
                measurableTarget,
                acceptanceCriteria,
                stakeholder,
                dependencies,
                effort,
                next
            );
        }
    }

    // ========================================================
    // STATE TRANSITION POLICY
    // ========================================================

    static class RequirementStatePolicy {

        private static final Map<Status, Set<Status>> TRANSITIONS =
            Map.of(
                Status.PROPOSED,
                Set.of(Status.APPROVED, Status.REJECTED),

                Status.APPROVED,
                Set.of(Status.IMPLEMENTED, Status.REJECTED),

                Status.IMPLEMENTED,
                Set.of(Status.VERIFIED, Status.APPROVED),

                Status.VERIFIED,
                Set.of(),

                Status.REJECTED,
                Set.of(Status.PROPOSED)
            );

        static void validate(Status current, Status next) {
            if (!TRANSITIONS.get(current).contains(next)) {
                throw new ConflictException(
                    "Invalid state transition: " +
                    current + " -> " + next
                );
            }
        }
    }

    // ========================================================
    // AUDIT EVENT
    // ========================================================

    record AuditEvent(
        String requirementId,
        Status previousStatus,
        Status newStatus,
        long revision,
        java.time.Instant timestamp
    ) {}

    // ========================================================
    // REQUIREMENT MANAGEMENT SERVICE
    // ========================================================

    static class RequirementService {

        private final Map<String, Requirement> requirements =
            new LinkedHashMap<>();

        private final List<AuditEvent> auditEvents =
            new ArrayList<>();

        private long revision = 0;

        public synchronized void register(Requirement requirement) {
            Objects.requireNonNull(requirement);

            if (requirements.containsKey(requirement.id())) {
                throw new ConflictException(
                    "Duplicate requirement: " + requirement.id()
                );
            }

            requirements.put(requirement.id(), requirement);
            revision++;
        }

        public synchronized Requirement get(String id) {
            Requirement requirement = requirements.get(id);

            if (requirement == null) {
                throw new ValidationException(
                    "Unknown requirement: " + id
                );
            }

            return requirement;
        }

        public synchronized Requirement transition(
            String id,
            Status next
        ) {
            Requirement current = get(id);

            RequirementStatePolicy.validate(
                current.status(),
                next
            );

            Requirement updated = current.withStatus(next);

            requirements.put(id, updated);
            revision++;

            auditEvents.add(new AuditEvent(
                id,
                current.status(),
                next,
                revision,
                java.time.Instant.now()
            ));

            return updated;
        }

        public synchronized List<Requirement> list(
            Predicate<Requirement> filter
        ) {
            return requirements.values()
                .stream()
                .filter(filter)
                .toList();
        }

        public synchronized List<Requirement> all() {
            return List.copyOf(requirements.values());
        }

        public synchronized List<AuditEvent> auditTrail() {
            return List.copyOf(auditEvents);
        }

        public synchronized long revision() {
            return revision;
        }

        // DFS detects missing references and circular dependencies.
        public synchronized void validateDependencies() {
            Set<String> visited = new HashSet<>();
            Set<String> active = new HashSet<>();

            for (String id : requirements.keySet()) {
                visit(id, visited, active);
            }
        }

        private void visit(
            String id,
            Set<String> visited,
            Set<String> active
        ) {
            if (active.contains(id)) {
                throw new ConflictException(
                    "Circular dependency detected: " + id
                );
            }

            if (visited.contains(id)) {
                return;
            }

            Requirement requirement = get(id);

            active.add(id);

            for (String dependency : requirement.dependencies()) {
                if (!requirements.containsKey(dependency)) {
                    throw new ValidationException(
                        id + " depends on missing requirement " + dependency
                    );
                }

                visit(dependency, visited, active);
            }

            active.remove(id);
            visited.add(id);
        }
    }

    // ========================================================
    // QUALITY POLICY
    // ========================================================

    record QualityPolicy(
        QualityAttribute attribute,
        double target,
        String unit,
        boolean higherIsBetter
    ) {
        QualityPolicy {
            Objects.requireNonNull(attribute);
            requirePositive(target, "Quality target");
            requireText(unit, "Measurement unit");
        }

        QualityResult evaluate(double actual) {
            if (!Double.isFinite(actual) || actual < 0) {
                throw new ValidationException(
                    "Actual quality measurement is invalid."
                );
            }

            boolean passed = higherIsBetter
                ? actual >= target
                : actual <= target;

            return new QualityResult(
                attribute,
                target,
                actual,
                unit,
                passed
            );
        }
    }

    record QualityResult(
        QualityAttribute attribute,
        double target,
        double actual,
        String unit,
        boolean passed
    ) {}

    // ========================================================
    // CAPACITY PLANNING
    // ========================================================

    record CapacityInput(
        long dailyUsers,
        long requestsPerUser,
        double peakMultiplier,
        double averageLatencyMs,
        double utilization
    ) {
        CapacityInput {
            if (dailyUsers <= 0 || requestsPerUser <= 0) {
                throw new ValidationException(
                    "User and request counts must be positive."
                );
            }

            requirePositive(peakMultiplier, "Peak multiplier");
            requirePositive(averageLatencyMs, "Average latency");

            if (peakMultiplier < 1 ||
                utilization <= 0 ||
                utilization > 1) {
                throw new ValidationException(
                    "Invalid capacity parameters."
                );
            }
        }
    }

    record CapacityResult(
        long dailyRequests,
        double averageRps,
        double peakRps,
        long estimatedConcurrency,
        long recommendedConcurrency
    ) {}

    static class CapacityService {

        static CapacityResult calculate(CapacityInput input) {
            long dailyRequests = Math.multiplyExact(
                input.dailyUsers(),
                input.requestsPerUser()
            );

            double averageRps = dailyRequests / 86400.0;

            double peakRps =
                averageRps * input.peakMultiplier();

            // Little's Law: L = lambda * W.
            double concurrency =
                peakRps * input.averageLatencyMs() / 1000.0;

            return new CapacityResult(
                dailyRequests,
                averageRps,
                peakRps,
                (long) Math.ceil(concurrency),
                (long) Math.ceil(
                    concurrency / input.utilization()
                )
            );
        }
    }

    // ========================================================
    // AVAILABILITY SERVICE
    // ========================================================

    static class AvailabilityService {

        static double downtimeBudget(
            double availability,
            int days
        ) {
            if (!Double.isFinite(availability) ||
                availability < 0 ||
                availability > 100 ||
                days <= 0) {
                throw new ValidationException(
                    "Invalid availability parameters."
                );
            }

            return days * 1440.0 *
                (1.0 - availability / 100.0);
        }

        static double calculate(
            double totalMinutes,
            double downtimeMinutes
        ) {
            requirePositive(totalMinutes, "Total minutes");

            if (!Double.isFinite(downtimeMinutes) ||
                downtimeMinutes < 0 ||
                downtimeMinutes > totalMinutes) {
                throw new ValidationException("Invalid downtime.");
            }

            return 100.0 *
                (1.0 - downtimeMinutes / totalMinutes);
        }
    }

    // ========================================================
    // ARCHITECTURE DECISIONS
    // ========================================================

    record ArchitectureDecision(
        String id,
        String title,
        String context,
        String decision,
        List<String> consequences,
        List<String> alternatives,
        Set<String> relatedRequirements
    ) {
        ArchitectureDecision {
            requireText(id, "Decision ID");
            requireText(title, "Decision title");
            requireText(context, "Decision context");
            requireText(decision, "Decision");

            consequences = List.copyOf(consequences);
            alternatives = List.copyOf(alternatives);
            relatedRequirements = Set.copyOf(relatedRequirements);

            if (consequences.isEmpty()) {
                throw new ValidationException(
                    "Decision consequences are required."
                );
            }
        }
    }

    static class DecisionRegister {

        private final Map<String, ArchitectureDecision> decisions =
            new LinkedHashMap<>();

        void add(ArchitectureDecision decision) {
            if (decisions.putIfAbsent(
                decision.id(),
                decision
            ) != null) {
                throw new ConflictException(
                    "Duplicate architecture decision."
                );
            }
        }

        List<ArchitectureDecision> all() {
            return List.copyOf(decisions.values());
        }
    }

    // ========================================================
    // RISK ASSESSMENT
    // ========================================================

    record Risk(
        String id,
        String description,
        int probability,
        int impact,
        String mitigation
    ) {
        Risk {
            requireText(id, "Risk ID");
            requireText(description, "Risk description");
            requireText(mitigation, "Risk mitigation");

            if (probability < 1 || probability > 5 ||
                impact < 1 || impact > 5) {
                throw new ValidationException(
                    "Risk probability and impact must be 1-5."
                );
            }
        }

        int score() {
            return probability * impact;
        }

        RiskLevel level() {
            int score = score();

            if (score >= 20) return RiskLevel.CRITICAL;
            if (score >= 15) return RiskLevel.HIGH;
            if (score >= 8) return RiskLevel.MEDIUM;

            return RiskLevel.LOW;
        }
    }

    // ========================================================
    // DESIGN READINESS
    // ========================================================

    record DesignReport(
        int totalRequirements,
        int functionalRequirements,
        int nonFunctionalRequirements,
        int approvedRequirements,
        boolean qualityPassed,
        boolean decisionsValid,
        boolean ready
    ) {}

    static class DesignGovernanceService {

        DesignReport evaluate(
            RequirementService service,
            List<QualityResult> qualityResults,
            List<ArchitectureDecision> decisions
        ) {
            service.validateDependencies();

            List<Requirement> requirements = service.all();

            if (requirements.isEmpty()) {
                throw new ValidationException(
                    "Empty requirement register."
                );
            }

            int functional = (int) requirements.stream()
                .filter(r -> r.type() == RequirementType.FUNCTIONAL)
                .count();

            int nonFunctional = requirements.size() - functional;

            int approved = (int) requirements.stream()
                .filter(r -> EnumSet.of(
                    Status.APPROVED,
                    Status.IMPLEMENTED,
                    Status.VERIFIED
                ).contains(r.status()))
                .count();

            boolean qualityPassed = !qualityResults.isEmpty()
                && qualityResults.stream().allMatch(
                    QualityResult::passed
                );

            if (decisions.isEmpty()) {
                throw new ValidationException(
                    "At least one architecture decision is required."
                );
            }

            Set<String> knownIds = requirements.stream()
                .map(Requirement::id)
                .collect(Collectors.toSet());

            for (ArchitectureDecision decision : decisions) {
                if (!knownIds.containsAll(
                    decision.relatedRequirements()
                )) {
                    throw new ValidationException(
                        "Architecture decision references unknown requirements."
                    );
                }
            }

            boolean ready =
                approved == requirements.size() &&
                qualityPassed &&
                !decisions.isEmpty();

            return new DesignReport(
                requirements.size(),
                functional,
                nonFunctional,
                approved,
                qualityPassed,
                true,
                ready
            );
        }
    }

    // ========================================================
    // REQUIREMENT FACTORIES
    // ========================================================

    static Requirement functional(
        String id,
        String title,
        String description,
        Priority priority,
        String stakeholder,
        List<String> criteria,
        Set<String> dependencies
    ) {
        return new Requirement(
            id, title, description,
            RequirementType.FUNCTIONAL,
            priority,
            null,
            null,
            criteria,
            stakeholder,
            dependencies,
            5,
            Status.PROPOSED
        );
    }

    static Requirement nonFunctional(
        String id,
        String title,
        String description,
        Priority priority,
        QualityAttribute attribute,
        String target,
        String stakeholder,
        List<String> criteria
    ) {
        return new Requirement(
            id, title, description,
            RequirementType.NON_FUNCTIONAL,
            priority,
            attribute,
            target,
            criteria,
            stakeholder,
            Set.of(),
            8,
            Status.PROPOSED
        );
    }

    // ========================================================
    // TESTS
    // ========================================================

    static void runTests() {
        double downtime = AvailabilityService.downtimeBudget(
            99.9, 30
        );

        if (Math.abs(downtime - 43.2) > 0.001) {
            throw new DesignException(
                "Availability test failed."
            );
        }

        CapacityResult capacity = CapacityService.calculate(
            new CapacityInput(
                100000,
                20,
                5,
                200,
                0.70
            )
        );

        if (capacity.dailyRequests() != 2000000 ||
            capacity.recommendedConcurrency() <= 0) {
            throw new DesignException(
                "Capacity test failed."
            );
        }

        try {
            RequirementStatePolicy.validate(
                Status.VERIFIED,
                Status.PROPOSED
            );

            throw new DesignException(
                "Invalid transition was accepted."
            );

        } catch (ConflictException expected) {
            // Expected rejection.
        }

        System.out.println("All Java 17 tests passed.");
    }

    // ========================================================
    // MAIN
    // ========================================================

    public static void main(String[] args) {
        try {
            System.out.println("SYSTEM DESIGN PROCESS");
            System.out.println(
                "Functional and Non-Functional Requirements\n"
            );

            runTests();

            RequirementService service = new RequirementService();

            List<Requirement> requirements = List.of(
                functional(
                    "FR-001",
                    "User authentication",
                    "Users authenticate before accessing protected resources.",
                    Priority.MUST,
                    "Security Team",
                    List.of(
                        "Valid credentials create a session.",
                        "Invalid credentials are rejected."
                    ),
                    Set.of()
                ),

                functional(
                    "FR-002",
                    "Order processing",
                    "Authenticated customers can submit orders.",
                    Priority.MUST,
                    "Business Team",
                    List.of(
                        "Valid orders are persisted.",
                        "Duplicate requests are idempotent."
                    ),
                    Set.of("FR-001")
                ),

                functional(
                    "FR-003",
                    "Order tracking",
                    "Customers can retrieve their own order history.",
                    Priority.SHOULD,
                    "Product Team",
                    List.of(
                        "Results are paginated.",
                        "Unauthorized records are inaccessible."
                    ),
                    Set.of("FR-001", "FR-002")
                ),

                nonFunctional(
                    "NFR-001",
                    "Response latency",
                    "The service must maintain predictable response times.",
                    Priority.MUST,
                    QualityAttribute.PERFORMANCE,
                    "p95 <= 200 ms at 1000 RPS",
                    "Engineering Team",
                    List.of(
                        "p95 latency remains within 200 ms.",
                        "Peak traffic is included in load tests."
                    )
                ),

                nonFunctional(
                    "NFR-002",
                    "Service availability",
                    "The production service must meet its availability objective.",
                    Priority.MUST,
                    QualityAttribute.AVAILABILITY,
                    "Monthly availability >= 99.95%",
                    "Operations Team",
                    List.of(
                        "Availability is measured monthly.",
                        "Recovery procedures are tested."
                    )
                ),

                nonFunctional(
                    "NFR-003",
                    "Transport security",
                    "External communication must use encrypted transport.",
                    Priority.MUST,
                    QualityAttribute.SECURITY,
                    "TLS 1.2 or higher",
                    "Security Team",
                    List.of(
                        "Unencrypted communication is rejected.",
                        "Certificate validation is enabled."
                    )
                ),

                nonFunctional(
                    "NFR-004",
                    "Horizontal scalability",
                    "The application must support increasing transaction volumes.",
                    Priority.SHOULD,
                    QualityAttribute.SCALABILITY,
                    "Three times baseline traffic",
                    "Architecture Team",
                    List.of(
                        "Application instances scale horizontally.",
                        "Shared state does not prevent scaling."
                    )
                )
            );

            for (Requirement requirement : requirements) {
                service.register(requirement);
            }

            service.validateDependencies();

            for (Requirement requirement : service.all()) {
                service.transition(
                    requirement.id(),
                    Status.APPROVED
                );
            }

            System.out.println("\nREQUIREMENT REGISTER");

            service.all().forEach(requirement ->
                System.out.printf(
                    "%s | %s | %s | %s%n",
                    requirement.id(),
                    requirement.type(),
                    requirement.priority(),
                    requirement.status()
                )
            );

            List<QualityResult> qualityResults = List.of(
                new QualityPolicy(
                    QualityAttribute.PERFORMANCE,
                    200,
                    "ms",
                    false
                ).evaluate(185),

                new QualityPolicy(
                    QualityAttribute.AVAILABILITY,
                    99.95,
                    "%",
                    true
                ).evaluate(99.97),

                new QualityPolicy(
                    QualityAttribute.SCALABILITY,
                    3,
                    "x",
                    true
                ).evaluate(3.5)
            );

            System.out.println("\nQUALITY EVALUATION");

            qualityResults.forEach(result ->
                System.out.printf(
                    "%s | target=%s%s | actual=%s%s | %s%n",
                    result.attribute(),
                    result.target(),
                    result.unit(),
                    result.actual(),
                    result.unit(),
                    result.passed() ? "PASS" : "FAIL"
                )
            );

            CapacityResult capacity = CapacityService.calculate(
                new CapacityInput(
                    100000,
                    20,
                    5,
                    200,
                    0.70
                )
            );

            System.out.println("\nCAPACITY PLANNING");
            System.out.println("Daily requests: " + capacity.dailyRequests());
            System.out.printf(
                "Average RPS: %.2f%n",
                capacity.averageRps()
            );
            System.out.printf(
                "Peak RPS: %.2f%n",
                capacity.peakRps()
            );
            System.out.println(
                "Estimated concurrency: " +
                capacity.estimatedConcurrency()
            );
            System.out.println(
                "Recommended concurrency: " +
                capacity.recommendedConcurrency()
            );

            System.out.println("\nAVAILABILITY");

            System.out.printf(
                "99.95%% monthly downtime budget: %.2f minutes%n",
                AvailabilityService.downtimeBudget(99.95, 30)
            );

            DecisionRegister register = new DecisionRegister();

            register.add(new ArchitectureDecision(
                "ADR-001",
                "Stateless application services",
                "The application must support horizontal scaling.",
                "Use stateless application instances with centralized session storage.",
                List.of(
                    "Application instances scale independently.",
                    "Centralized session infrastructure requires monitoring."
                ),
                List.of("Local in-memory sessions"),
                Set.of("FR-001", "NFR-004")
            ));

            register.add(new ArchitectureDecision(
                "ADR-002",
                "Transactional relational storage",
                "Order operations require durable and consistent writes.",
                "Use PostgreSQL transactions and unique idempotency keys.",
                List.of(
                    "ACID transaction integrity.",
                    "Database capacity requires monitoring."
                ),
                List.of("Non-transactional persistence"),
                Set.of("FR-002", "NFR-002")
            ));

            DesignReport report =
                new DesignGovernanceService().evaluate(
                    service,
                    qualityResults,
                    register.all()
                );

            System.out.println("\nDESIGN READINESS");
            System.out.println(
                "Total requirements: " + report.totalRequirements()
            );
            System.out.println(
                "Functional: " + report.functionalRequirements()
            );
            System.out.println(
                "Non-functional: " + report.nonFunctionalRequirements()
            );
            System.out.println(
                "Approved: " + report.approvedRequirements()
            );
            System.out.println(
                "Quality passed: " + report.qualityPassed()
            );
            System.out.println(
                "Architecture decisions valid: " + report.decisionsValid()
            );
            System.out.println(
                "Design ready: " + report.ready()
            );

            List<Risk> risks = new ArrayList<>(List.of(
                new Risk(
                    "R-001",
                    "Database saturation during traffic spikes",
                    4,
                    5,
                    "Connection pooling and capacity monitoring."
                ),
                new Risk(
                    "R-002",
                    "Unauthorized transaction access",
                    3,
                    5,
                    "Authorization controls and audit logging."
                )
            ));

            risks.sort(
                Comparator.comparingInt(Risk::score).reversed()
            );

            System.out.println("\nRISK REGISTER");

            risks.forEach(risk ->
                System.out.printf(
                    "%s | score=%d | level=%s | %s%n",
                    risk.id(),
                    risk.score(),
                    risk.level(),
                    risk.description()
                )
            );

            System.out.println("\nAUDIT EVENTS");

            service.auditTrail().forEach(event ->
                System.out.printf(
                    "%s | %s -> %s | revision=%d%n",
                    event.requirementId(),
                    event.previousStatus(),
                    event.newStatus(),
                    event.revision()
                )
            );

            System.out.println("\nSystem design assessment completed.");

        } catch (DesignException | ArithmeticException error) {
            System.err.println(
                "SYSTEM DESIGN ERROR: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}
