import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeSet;

/**
 * System Design Fundamentals.
 *
 * Requirements, constraints, estimation, and enterprise feasibility.
 *
 * Java version: 17
 * Dependencies: Java standard library only.
 */
public class SystemDesignFundamentals {

    private static final long SECONDS_PER_DAY = 86_400L;
    private static final double MONTH_MINUTES = 43_200.0;

    enum RequirementType {
        FUNCTIONAL,
        NON_FUNCTIONAL,
        CONSTRAINT
    }

    enum Priority {
        MUST,
        SHOULD,
        COULD
    }

    enum RiskLevel {
        LOW,
        MEDIUM,
        HIGH
    }

    enum FeasibilityStatus {
        FEASIBLE,
        INFEASIBLE
    }

    static final class DesignException extends RuntimeException {
        DesignException(String message) {
            super(message);
        }
    }

    record Requirement(
        String id,
        String description,
        RequirementType type,
        Priority priority,
        String measurableTarget,
        String acceptanceCriteria
    ) {
        Requirement {
            requireText(id, "Requirement ID");
            requireText(description, "Requirement description");
            requireText(measurableTarget, "Measurable target");
            requireText(acceptanceCriteria, "Acceptance criteria");

            Objects.requireNonNull(type, "Requirement type");
            Objects.requireNonNull(priority, "Priority");
        }
    }

    record Constraint(
        String name,
        String description,
        boolean mandatory,
        RiskLevel risk
    ) {
        Constraint {
            requireText(name, "Constraint name");
            requireText(description, "Constraint description");
            Objects.requireNonNull(risk, "Risk level");
        }
    }

    record Workload(
        long dailyActiveUsers,
        long requestsPerUser,
        double peakMultiplier,
        long requestBytes,
        long responseBytes,
        long storageBytesPerUser,
        int replicationFactor,
        double annualGrowthRate,
        double availabilityTarget
    ) {
        Workload {
            if (dailyActiveUsers <= 0 ||
                requestsPerUser <= 0 ||
                requestBytes <= 0 ||
                responseBytes <= 0 ||
                storageBytesPerUser <= 0 ||
                replicationFactor <= 0) {
                throw new DesignException(
                    "Workload integer fields must be positive"
                );
            }

            if (!Double.isFinite(peakMultiplier) ||
                peakMultiplier < 1) {
                throw new DesignException("Invalid peak multiplier");
            }

            if (!Double.isFinite(annualGrowthRate) ||
                annualGrowthRate < 0 || annualGrowthRate > 5) {
                throw new DesignException("Invalid growth rate");
            }

            if (!Double.isFinite(availabilityTarget) ||
                availabilityTarget <= 0 ||
                availabilityTarget >= 1) {
                throw new DesignException("Invalid availability target");
            }

            try {
                Math.multiplyExact(dailyActiveUsers, requestsPerUser);
            } catch (ArithmeticException exception) {
                throw new DesignException(
                    "Daily request count overflows a long"
                );
            }
        }
    }

    record CapacityEstimate(
        long dailyRequests,
        double averageRps,
        double peakRps,
        double inboundBytesPerSecond,
        double outboundBytesPerSecond,
        double annualStorageBytes,
        double threeYearStorageBytes,
        double replicatedStorageBytes,
        double monthlyDowntimeMinutes
    ) {}

    record CostInputs(
        double computeHours,
        double computeHourlyRate,
        double storageGb,
        double storageRate,
        double networkGb,
        double networkRate
    ) {
        CostInputs {
            requireNonNegative(computeHours, "Compute hours");
            requireNonNegative(computeHourlyRate, "Compute rate");
            requireNonNegative(storageGb, "Storage GB");
            requireNonNegative(storageRate, "Storage rate");
            requireNonNegative(networkGb, "Network GB");
            requireNonNegative(networkRate, "Network rate");
        }

        double monthlyCost() {
            return computeHours * computeHourlyRate
                + storageGb * storageRate
                + networkGb * networkRate;
        }
    }

    record EffortEstimate(
        double baseHours,
        double contingencyHours,
        double totalHours
    ) {}

    record FeasibilityLimits(
        double maximumPeakRps,
        double maximumMonthlyCost,
        double maximumP95LatencyMs
    ) {
        FeasibilityLimits {
            requirePositive(maximumPeakRps, "Maximum peak RPS");
            requirePositive(maximumMonthlyCost, "Maximum monthly cost");
            requirePositive(maximumP95LatencyMs, "Maximum P95 latency");
        }
    }

    record Measurements(
        double peakRps,
        double monthlyCost,
        double p95LatencyMs
    ) {
        Measurements {
            requireNonNegative(peakRps, "Measured peak RPS");
            requireNonNegative(monthlyCost, "Measured monthly cost");
            requireNonNegative(p95LatencyMs, "Measured P95 latency");
        }
    }

    record FeasibilityResult(
        FeasibilityStatus status,
        List<String> violations
    ) {
        FeasibilityResult {
            Objects.requireNonNull(status);
            violations = List.copyOf(violations);
        }
    }

    static void requireText(String value, String name) {
        if (value == null || value.isBlank()) {
            throw new DesignException(name + " cannot be blank");
        }
    }

    static void requirePositive(double value, String name) {
        if (!Double.isFinite(value) || value <= 0) {
            throw new DesignException(name + " must be positive");
        }
    }

    static void requireNonNegative(double value, String name) {
        if (!Double.isFinite(value) || value < 0) {
            throw new DesignException(
                name + " must be finite and non-negative"
            );
        }
    }

    static final class RequirementRegistry {
        private final Map<String, Requirement> requirements =
            new LinkedHashMap<>();

        private final Map<String, Constraint> constraints =
            new LinkedHashMap<>();

        public void register(Requirement requirement) {
            Objects.requireNonNull(requirement);

            if (requirements.putIfAbsent(
                requirement.id(),
                requirement
            ) != null) {
                throw new DesignException(
                    "Duplicate requirement: " + requirement.id()
                );
            }
        }

        public void registerConstraint(Constraint constraint) {
            Objects.requireNonNull(constraint);

            if (constraints.putIfAbsent(
                constraint.name(),
                constraint
            ) != null) {
                throw new DesignException(
                    "Duplicate constraint: " + constraint.name()
                );
            }
        }

        public Map<RequirementType, Long> coverage() {
            Map<RequirementType, Long> result =
                new EnumMap<>(RequirementType.class);

            for (RequirementType type : RequirementType.values()) {
                result.put(type, 0L);
            }

            for (Requirement requirement : requirements.values()) {
                result.merge(requirement.type(), 1L, Long::sum);
            }

            return Collections.unmodifiableMap(result);
        }

        public void validateCoverage() {
            Map<RequirementType, Long> coverage = coverage();

            List<String> missing = coverage.entrySet()
                .stream()
                .filter(entry -> entry.getValue() == 0)
                .map(entry -> entry.getKey().name())
                .toList();

            if (!missing.isEmpty()) {
                throw new DesignException(
                    "Missing requirement categories: " +
                    String.join(", ", missing)
                );
            }
        }

        public List<Requirement> requirements() {
            return List.copyOf(requirements.values());
        }

        public List<Constraint> constraints() {
            return List.copyOf(constraints.values());
        }
    }

    static final class CapacityEstimator {

        public CapacityEstimate estimate(Workload workload) {
            Objects.requireNonNull(workload);

            long dailyRequests = Math.multiplyExact(
                workload.dailyActiveUsers(),
                workload.requestsPerUser()
            );

            double averageRps =
                (double) dailyRequests / SECONDS_PER_DAY;

            double peakRps =
                averageRps * workload.peakMultiplier();

            double annualStorage =
                (double) workload.dailyActiveUsers()
                * workload.storageBytesPerUser()
                * 365;

            double projectedStorage = 0;
            double growthMultiplier = 1;

            for (int year = 0; year < 3; year++) {
                projectedStorage += annualStorage * growthMultiplier;
                growthMultiplier *= 1 + workload.annualGrowthRate();
            }

            return new CapacityEstimate(
                dailyRequests,
                averageRps,
                peakRps,
                peakRps * workload.requestBytes(),
                peakRps * workload.responseBytes(),
                annualStorage,
                projectedStorage,
                projectedStorage * workload.replicationFactor(),
                MONTH_MINUTES * (1 - workload.availabilityTarget())
            );
        }
    }

    static final class EffortEstimator {

        public EffortEstimate estimate(
            Map<String, Double> taskHours,
            double contingencyRate
        ) {
            if (taskHours == null || taskHours.isEmpty()) {
                throw new DesignException("Project tasks are required");
            }

            if (!Double.isFinite(contingencyRate) ||
                contingencyRate < 0 || contingencyRate > 1) {
                throw new DesignException("Invalid contingency rate");
            }

            double base = 0;

            for (Map.Entry<String, Double> entry : taskHours.entrySet()) {
                requireText(entry.getKey(), "Task name");
                requireNonNegative(entry.getValue(), "Task hours");
                base += entry.getValue();
            }

            return new EffortEstimate(
                base,
                base * contingencyRate,
                base * (1 + contingencyRate)
            );
        }
    }

    static final class FeasibilityService {
        private final FeasibilityLimits limits;

        FeasibilityService(FeasibilityLimits limits) {
            this.limits = Objects.requireNonNull(limits);
        }

        FeasibilityResult evaluate(Measurements measurements) {
            Objects.requireNonNull(measurements);

            List<String> violations = new ArrayList<>();

            if (measurements.peakRps() > limits.maximumPeakRps()) {
                violations.add("Peak throughput exceeds capacity");
            }

            if (measurements.monthlyCost() >
                limits.maximumMonthlyCost()) {
                violations.add("Monthly cost exceeds budget");
            }

            if (measurements.p95LatencyMs() >
                limits.maximumP95LatencyMs()) {
                violations.add("P95 latency exceeds target");
            }

            return new FeasibilityResult(
                violations.isEmpty()
                    ? FeasibilityStatus.FEASIBLE
                    : FeasibilityStatus.INFEASIBLE,
                violations
            );
        }
    }

    static final class ProjectPlan {
        private final Map<String, Set<String>> dependencies =
            new LinkedHashMap<>();

        public void addTask(String task, Set<String> prerequisites) {
            requireText(task, "Task");

            if (dependencies.containsKey(task)) {
                throw new DesignException("Duplicate task: " + task);
            }

            Objects.requireNonNull(prerequisites);

            dependencies.put(
                task,
                Collections.unmodifiableSet(
                    new HashSet<>(prerequisites)
                )
            );
        }

        private void visit(
            String task,
            Set<String> visiting,
            Set<String> visited,
            List<String> result
        ) {
            if (visiting.contains(task)) {
                throw new DesignException(
                    "Circular project dependency: " + task
                );
            }

            if (visited.contains(task)) {
                return;
            }

            visiting.add(task);

            for (String dependency : dependencies.get(task)) {
                if (!dependencies.containsKey(dependency)) {
                    throw new DesignException(
                        "Unknown dependency: " + dependency
                    );
                }

                visit(dependency, visiting, visited, result);
            }

            visiting.remove(task);
            visited.add(task);
            result.add(task);
        }

        public List<String> executionOrder() {
            Set<String> visiting = new HashSet<>();
            Set<String> visited = new HashSet<>();
            List<String> result = new ArrayList<>();

            for (String task : dependencies.keySet()) {
                visit(task, visiting, visited, result);
            }

            return List.copyOf(result);
        }
    }

    static double nearestRankPercentile(
        List<Double> measurements,
        double percentile
    ) {
        if (measurements == null || measurements.isEmpty()) {
            throw new DesignException("Measurements cannot be empty");
        }

        if (!Double.isFinite(percentile) ||
            percentile < 0 || percentile > 100) {
            throw new DesignException("Invalid percentile");
        }

        List<Double> sorted = new ArrayList<>(measurements);

        for (double value : sorted) {
            requireNonNegative(value, "Measurement");
        }

        Collections.sort(sorted);

        int index = Math.max(
            0,
            (int) Math.ceil(percentile / 100.0 * sorted.size()) - 1
        );

        return sorted.get(index);
    }

    static RequirementRegistry buildRequirements() {
        RequirementRegistry registry = new RequirementRegistry();

        registry.register(new Requirement(
            "FR-001",
            "Submit customer orders",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            "10,000 orders per day",
            "Each valid order receives a unique identifier"
        ));

        registry.register(new Requirement(
            "FR-002",
            "Retrieve order status",
            RequirementType.FUNCTIONAL,
            Priority.MUST,
            "5,000 read requests per second",
            "Authorized users retrieve their orders"
        ));

        registry.register(new Requirement(
            "NFR-001",
            "API latency",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            "P95 <= 200 ms",
            "P95 stays within the target under peak load"
        ));

        registry.register(new Requirement(
            "NFR-002",
            "Platform availability",
            RequirementType.NON_FUNCTIONAL,
            Priority.MUST,
            "99.95%",
            "Monthly availability reaches the target"
        ));

        registry.register(new Requirement(
            "CON-001",
            "Regional data residency",
            RequirementType.CONSTRAINT,
            Priority.MUST,
            "Approved regions",
            "Deployment satisfies regional restrictions"
        ));

        registry.register(new Requirement(
            "CON-002",
            "Customer data encryption",
            RequirementType.CONSTRAINT,
            Priority.MUST,
            "At rest and in transit",
            "Security validation confirms encryption"
        ));

        registry.registerConstraint(new Constraint(
            "REGION_POLICY",
            "Production data remains in approved regions",
            true,
            RiskLevel.HIGH
        ));

        registry.registerConstraint(new Constraint(
            "MONTHLY_BUDGET",
            "Infrastructure expenditure has a monthly ceiling",
            true,
            RiskLevel.MEDIUM
        ));

        registry.validateCoverage();
        return registry;
    }

    static void runTests() {
        Workload workload = new Workload(
            100_000,
            20,
            4,
            2_000,
            8_000,
            50_000,
            3,
            0.25,
            0.9995
        );

        CapacityEstimate estimate =
            new CapacityEstimator().estimate(workload);

        if (estimate.dailyRequests() != 2_000_000) {
            throw new AssertionError("Daily request test failed");
        }

        if (estimate.peakRps() <= estimate.averageRps()) {
            throw new AssertionError("Peak RPS test failed");
        }

        if (Math.abs(
            estimate.monthlyDowntimeMinutes() - 21.6
        ) > 1e-8) {
            throw new AssertionError("Availability calculation failed");
        }

        if (nearestRankPercentile(
            List.of(10.0, 20.0, 30.0, 40.0), 95
        ) != 40.0) {
            throw new AssertionError("Percentile test failed");
        }

        ProjectPlan plan = new ProjectPlan();
        plan.addTask("requirements", Set.of());
        plan.addTask("architecture", Set.of("requirements"));
        plan.addTask("implementation", Set.of("architecture"));
        plan.addTask("testing", Set.of("implementation"));

        if (!plan.executionOrder().get(0).equals("requirements")) {
            throw new AssertionError("Dependency test failed");
        }

        FeasibilityService service = new FeasibilityService(
            new FeasibilityLimits(2_000, 1_000, 200)
        );

        FeasibilityResult result = service.evaluate(
            new Measurements(1_000, 500, 150)
        );

        if (result.status() != FeasibilityStatus.FEASIBLE) {
            throw new AssertionError("Feasibility test failed");
        }

        System.out.println("All Java 17 tests passed.");
    }

    public static void main(String[] args) {
        try {
            runTests();

            RequirementRegistry registry = buildRequirements();

            Workload workload = new Workload(
                100_000,
                20,
                4,
                2_000,
                8_000,
                50_000,
                3,
                0.25,
                0.9995
            );

            CapacityEstimate capacity =
                new CapacityEstimator().estimate(workload);

            CostInputs cost = new CostInputs(
                2_000,
                0.12,
                2_000,
                0.02,
                5_000,
                0.05
            );

            EffortEstimate effort = new EffortEstimator().estimate(
                Map.of(
                    "requirements", 80.0,
                    "architecture", 120.0,
                    "implementation", 400.0,
                    "testing", 140.0,
                    "deployment", 60.0
                ),
                0.20
            );

            FeasibilityService feasibility =
                new FeasibilityService(
                    new FeasibilityLimits(2_000, 1_000, 200)
                );

            FeasibilityResult result = feasibility.evaluate(
                new Measurements(
                    capacity.peakRps(),
                    cost.monthlyCost(),
                    180
                )
            );

            ProjectPlan plan = new ProjectPlan();
            plan.addTask("Requirements", Set.of());
            plan.addTask("Architecture", Set.of("Requirements"));
            plan.addTask("Implementation", Set.of("Architecture"));
            plan.addTask("Testing", Set.of("Implementation"));
            plan.addTask("Deployment", Set.of("Testing"));

            System.out.println("\nSYSTEM DESIGN ASSESSMENT");
            System.out.println("System: Enterprise Order Management Platform");
            System.out.println("Generated: " + Instant.now());

            System.out.println("\nREQUIREMENT COVERAGE");
            registry.coverage().forEach(
                (type, count) ->
                    System.out.println(type + ": " + count)
            );

            System.out.println("\nREQUIREMENTS");
            for (Requirement requirement : registry.requirements()) {
                System.out.printf(
                    "%s | %s | %s | %s | %s%n",
                    requirement.id(),
                    requirement.type(),
                    requirement.priority(),
                    requirement.description(),
                    requirement.measurableTarget()
                );
            }

            System.out.println("\nCAPACITY");
            System.out.printf(
                "Daily requests: %,d%n",
                capacity.dailyRequests()
            );
            System.out.printf(
                "Average RPS: %.2f%n",
                capacity.averageRps()
            );
            System.out.printf(
                "Peak RPS: %.2f%n",
                capacity.peakRps()
            );
            System.out.printf(
                "Annual storage: %.2f GB%n",
                capacity.annualStorageBytes() / 1e9
            );
            System.out.printf(
                "Three-year replicated storage: %.2f GB%n",
                capacity.replicatedStorageBytes() / 1e9
            );
            System.out.printf(
                "Monthly downtime budget: %.2f minutes%n",
                capacity.monthlyDowntimeMinutes()
            );

            System.out.println("\nESTIMATION");
            System.out.printf(
                "Base effort: %.2f hours%n",
                effort.baseHours()
            );
            System.out.printf(
                "Contingency: %.2f hours%n",
                effort.contingencyHours()
            );
            System.out.printf(
                "Total effort: %.2f hours%n",
                effort.totalHours()
            );
            System.out.printf(
                "Monthly cost: $%.2f%n",
                cost.monthlyCost()
            );

            System.out.println("\nFEASIBILITY");
            System.out.println("Status: " + result.status());

            for (String violation : result.violations()) {
                System.out.println("Violation: " + violation);
            }

            System.out.println("\nPROJECT EXECUTION ORDER");
            for (String task : plan.executionOrder()) {
                System.out.println(task);
            }

        } catch (ArithmeticException exception) {
            System.err.println(
                "Numeric overflow: " + exception.getMessage()
            );
            System.exit(1);
        } catch (DesignException exception) {
            System.err.println(
                "Design assessment error: " + exception.getMessage()
            );
            System.exit(1);
        }
    }
}
