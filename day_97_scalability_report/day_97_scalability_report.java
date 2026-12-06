import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicInteger;

/*
 * Scalability Engineering: Java 17
 *
 * Enterprise infrastructure capacity governance.
 *
 * Provides:
 * - Vertical and horizontal scaling
 * - Resource and capacity modeling
 * - Policy-based autoscaling
 * - Cost controls
 * - Cooldown and state transitions
 * - Audit events
 * - Capacity planning
 * - Validation and failure handling
 */

public class ScalabilityEnterprise {

    enum ScalingMode {
        VERTICAL, HORIZONTAL
    }

    enum InstanceStatus {
        ACTIVE, DRAINING, INACTIVE, FAILED
    }

    enum ScalingAction {
        SCALE_UP, SCALE_DOWN, SCALE_OUT, SCALE_IN, NO_CHANGE
    }

    enum MetricType {
        CPU, MEMORY, LATENCY, ERROR_RATE
    }

    static class ScalabilityException extends RuntimeException {
        ScalabilityException(String message) {
            super(message);
        }
    }

    static class ValidationException extends RuntimeException {
        ValidationException(String message) {
            super(message);
        }
    }

    record ResourceMetrics(
        double incomingRps,
        double cpuPercent,
        double memoryPercent,
        double latencyMs,
        double errorRate
    ) {
        ResourceMetrics {
            if (
                !Double.isFinite(incomingRps) ||
                incomingRps < 0 ||
                !Double.isFinite(cpuPercent) ||
                !Double.isFinite(memoryPercent) ||
                !Double.isFinite(latencyMs) ||
                !Double.isFinite(errorRate) ||
                cpuPercent < 0 || cpuPercent > 100 ||
                memoryPercent < 0 || memoryPercent > 100 ||
                latencyMs < 0 ||
                errorRate < 0 || errorRate > 100
            ) {
                throw new ValidationException(
                    "Invalid infrastructure metrics"
                );
            }
        }
    }

    record ScalingEvent(
        Instant timestamp,
        ScalingAction action,
        ScalingMode mode,
        String reason,
        int previousInstances,
        int currentInstances,
        double previousCost,
        double currentCost
    ) {}

    record CapacityReport(
        int requiredInstances,
        double totalRequiredCapacity,
        double estimatedMonthlyCost,
        double targetUtilization
    ) {}

    interface ScalingObserver {
        void onScaling(ScalingEvent event);
    }

    static final class Instance {
        private final String id;
        private int cpuCores;
        private double memoryGb;
        private double monthlyCost;
        private double assignedRps;
        private InstanceStatus status;

        Instance(
            String id,
            int cpuCores,
            double memoryGb,
            double monthlyCost
        ) {
            this.id = Objects.requireNonNull(id);

            if (
                id.isBlank() ||
                cpuCores < 1 ||
                memoryGb <= 0 ||
                monthlyCost < 0
            ) {
                throw new ValidationException(
                    "Invalid machine configuration"
                );
            }

            this.cpuCores = cpuCores;
            this.memoryGb = memoryGb;
            this.monthlyCost = monthlyCost;
            this.status = InstanceStatus.ACTIVE;
        }

        String id() {
            return id;
        }

        int cpuCores() {
            return cpuCores;
        }

        double memoryGb() {
            return memoryGb;
        }

        double monthlyCost() {
            return monthlyCost;
        }

        double assignedRps() {
            return assignedRps;
        }

        InstanceStatus status() {
            return status;
        }

        double capacity() {
            return cpuCores * 100.0;
        }

        void assignTraffic(double traffic) {
            if (status != InstanceStatus.ACTIVE || traffic < 0) {
                throw new ScalabilityException(
                    "Instance cannot accept traffic"
                );
            }
            assignedRps = traffic;
        }

        void resizeVertically(
            int newCores,
            double newMemory,
            double newCost
        ) {
            if (
                status != InstanceStatus.ACTIVE ||
                newCores < cpuCores ||
                newMemory < memoryGb ||
                newCost < monthlyCost
            ) {
                throw new ScalabilityException(
                    "Invalid vertical scale-up"
                );
            }

            cpuCores = newCores;
            memoryGb = newMemory;
            monthlyCost = newCost;
        }

        void reduceResources() {
            if (
                status != InstanceStatus.ACTIVE ||
                cpuCores <= 2 ||
                memoryGb <= 4
            ) {
                throw new ScalabilityException(
                    "Vertical scale-down not permitted"
                );
            }

            cpuCores = Math.max(2, cpuCores / 2);
            memoryGb = Math.max(4, memoryGb / 2);
            monthlyCost /= 2;
        }

        void drainAndTerminate() {
            if (status != InstanceStatus.ACTIVE) {
                throw new ScalabilityException(
                    "Instance is not active"
                );
            }

            status = InstanceStatus.DRAINING;

            // A real platform waits for active requests to finish.
            assignedRps = 0;
            status = InstanceStatus.INACTIVE;
        }
    }

    static final class Cluster {
        private final List<Instance> instances =
            new ArrayList<>();

        private final AtomicInteger sequence =
            new AtomicInteger(1);

        void provision(
            int cores,
            double memory,
            double cost
        ) {
            instances.add(new Instance(
                "node-" + sequence.getAndIncrement(),
                cores,
                memory,
                cost
            ));
        }

        List<Instance> activeInstances() {
            return instances.stream()
                .filter(i -> i.status() == InstanceStatus.ACTIVE)
                .toList();
        }

        int activeCount() {
            return activeInstances().size();
        }

        double totalCapacity() {
            return activeInstances().stream()
                .mapToDouble(Instance::capacity)
                .sum();
        }

        double monthlyCost() {
            return activeInstances().stream()
                .mapToDouble(Instance::monthlyCost)
                .sum();
        }

        void distributeTraffic(double incomingRps) {
            if (incomingRps < 0 || totalCapacity() <= 0) {
                throw new ScalabilityException(
                    "Traffic cannot be distributed"
                );
            }

            for (Instance instance : activeInstances()) {
                double share = incomingRps *
                    instance.capacity() / totalCapacity();

                instance.assignTraffic(share);
            }
        }

        Instance leastLoaded() {
            return activeInstances().stream()
                .min(Comparator.comparingDouble(
                    Instance::assignedRps
                ))
                .orElseThrow(() ->
                    new ScalabilityException(
                        "No active instance"
                    )
                );
        }

        Instance largestInstance() {
            return activeInstances().stream()
                .max(Comparator.comparingInt(
                    Instance::cpuCores
                ))
                .orElseThrow(() ->
                    new ScalabilityException(
                        "No active instance"
                    )
                );
        }

        List<Instance> inventory() {
            return List.copyOf(instances);
        }
    }

    static final class ScalingPolicy {
        private final double cpuUpper;
        private final double cpuLower;
        private final double memoryUpper;
        private final double latencyUpperMs;
        private final double targetUtilization;
        private final int minInstances;
        private final int maxInstances;
        private final int maxVerticalCores;
        private final double maxVerticalMemory;
        private final double maximumMonthlyCost;
        private final long cooldownSeconds;

        ScalingPolicy(
            double cpuUpper,
            double cpuLower,
            double memoryUpper,
            double latencyUpperMs,
            double targetUtilization,
            int minInstances,
            int maxInstances,
            int maxVerticalCores,
            double maxVerticalMemory,
            double maximumMonthlyCost,
            long cooldownSeconds
        ) {
            if (
                cpuLower <= 0 ||
                cpuLower >= cpuUpper ||
                cpuUpper > 100 ||
                memoryUpper <= 0 ||
                memoryUpper > 100 ||
                targetUtilization <= 0 ||
                targetUtilization > 100 ||
                minInstances < 1 ||
                maxInstances < minInstances ||
                maxVerticalCores < 1 ||
                maxVerticalMemory <= 0 ||
                maximumMonthlyCost < 0 ||
                cooldownSeconds < 0
            ) {
                throw new ValidationException(
                    "Invalid enterprise scaling policy"
                );
            }

            this.cpuUpper = cpuUpper;
            this.cpuLower = cpuLower;
            this.memoryUpper = memoryUpper;
            this.latencyUpperMs = latencyUpperMs;
            this.targetUtilization = targetUtilization;
            this.minInstances = minInstances;
            this.maxInstances = maxInstances;
            this.maxVerticalCores = maxVerticalCores;
            this.maxVerticalMemory = maxVerticalMemory;
            this.maximumMonthlyCost = maximumMonthlyCost;
            this.cooldownSeconds = cooldownSeconds;
        }

        static ScalingPolicy standard() {
            return new ScalingPolicy(
                75, 30, 80, 250,
                60, 2, 10, 32, 128,
                10000, 60
            );
        }
    }

    static final class CapacityPlanningService {
        CapacityReport plan(
            double incomingRps,
            double capacityPerInstance,
            double utilization,
            double instanceCost
        ) {
            if (
                incomingRps < 0 ||
                capacityPerInstance <= 0 ||
                utilization <= 0 ||
                utilization > 100 ||
                instanceCost < 0
            ) {
                throw new ValidationException(
                    "Invalid capacity planning inputs"
                );
            }

            double effectiveCapacity =
                capacityPerInstance * utilization / 100;

            int required = Math.max(
                1,
                (int) Math.ceil(incomingRps / effectiveCapacity)
            );

            return new CapacityReport(
                required,
                required * effectiveCapacity,
                required * instanceCost,
                utilization
            );
        }

        double estimateLatency(
            double incomingRps,
            double capacity,
            double baselineMs
        ) {
            if (
                incomingRps < 0 ||
                capacity <= 0 ||
                baselineMs < 0
            ) {
                throw new ValidationException(
                    "Invalid latency estimation input"
                );
            }

            if (incomingRps >= capacity) {
                return Double.POSITIVE_INFINITY;
            }

            return baselineMs /
                (1 - incomingRps / capacity);
        }
    }

    static final class ScalingService {
        private final Cluster cluster;
        private final ScalingPolicy policy;
        private final List<ScalingObserver> observers =
            new ArrayList<>();
        private final List<ScalingEvent> auditLog =
            new ArrayList<>();

        private Instant lastScalingTime =
            Instant.MIN;

        ScalingService(
            Cluster cluster,
            ScalingPolicy policy
        ) {
            this.cluster = Objects.requireNonNull(cluster);
            this.policy = Objects.requireNonNull(policy);
        }

        void addObserver(ScalingObserver observer) {
            observers.add(Objects.requireNonNull(observer));
        }

        List<ScalingEvent> auditLog() {
            return List.copyOf(auditLog);
        }

        ScalingAction evaluate(
            ResourceMetrics metrics,
            ScalingMode mode,
            Instant now
        ) {
            Objects.requireNonNull(metrics);
            Objects.requireNonNull(mode);
            Objects.requireNonNull(now);

            int previousCount = cluster.activeCount();
            double previousCost = cluster.monthlyCost();

            if (previousCount == 0) {
                throw new ScalabilityException(
                    "Cluster has no active instances"
                );
            }

            if (
                lastScalingTime != Instant.MIN &&
                now.isBefore(lastScalingTime)
            ) {
                throw new ScalabilityException(
                    "Scaling timestamps cannot move backwards"
                );
            }

            if (
                lastScalingTime != Instant.MIN &&
                now.getEpochSecond() -
                    lastScalingTime.getEpochSecond()
                    < policy.cooldownSeconds
            ) {
                return ScalingAction.NO_CHANGE;
            }

            boolean overloaded =
                metrics.cpuPercent() >= policy.cpuUpper ||
                metrics.memoryPercent() >= policy.memoryUpper ||
                metrics.latencyMs() >= policy.latencyUpperMs;

            boolean underutilized =
                metrics.cpuPercent() <= policy.cpuLower &&
                metrics.memoryPercent() < 50 &&
                metrics.latencyMs() < policy.latencyUpperMs / 2;

            ScalingAction action = ScalingAction.NO_CHANGE;
            String reason = "Capacity remains within limits";

            if (mode == ScalingMode.HORIZONTAL) {
                if (
                    overloaded &&
                    previousCount < policy.maxInstances
                ) {
                    double projectedCost = previousCost + 200;

                    if (projectedCost <= policy.maximumMonthlyCost) {
                        cluster.provision(4, 16, 200);
                        action = ScalingAction.SCALE_OUT;
                        reason = "New instance provisioned";
                    } else {
                        reason = "Monthly budget exceeded";
                    }
                } else if (
                    underutilized &&
                    previousCount > policy.minInstances
                ) {
                    cluster.leastLoaded().drainAndTerminate();
                    action = ScalingAction.SCALE_IN;
                    reason = "Least-loaded instance terminated";
                } else if (overloaded) {
                    reason = "Maximum instance count reached";
                }
            } else {
                Instance machine = cluster.largestInstance();

                if (overloaded) {
                    int cores = Math.min(
                        machine.cpuCores() * 2,
                        policy.maxVerticalCores
                    );

                    double memory = Math.min(
                        machine.memoryGb() * 2,
                        policy.maxVerticalMemory
                    );

                    if (
                        cores > machine.cpuCores() ||
                        memory > machine.memoryGb()
                    ) {
                        double projectedCost =
                            previousCost + machine.monthlyCost();

                        if (
                            projectedCost <=
                            policy.maximumMonthlyCost
                        ) {
                            machine.resizeVertically(
                                cores,
                                memory,
                                machine.monthlyCost() * 2
                            );
                            action = ScalingAction.SCALE_UP;
                            reason = "Instance resources increased";
                        } else {
                            reason = "Monthly budget exceeded";
                        }
                    } else {
                        reason = "Vertical limits reached";
                    }
                } else if (
                    underutilized &&
                    machine.cpuCores() > 2 &&
                    machine.memoryGb() > 4
                ) {
                    machine.reduceResources();
                    action = ScalingAction.SCALE_DOWN;
                    reason = "Instance resources reduced";
                }
            }

            if (action != ScalingAction.NO_CHANGE) {
                lastScalingTime = now;

                ScalingEvent event = new ScalingEvent(
                    now,
                    action,
                    mode,
                    reason,
                    previousCount,
                    cluster.activeCount(),
                    previousCost,
                    cluster.monthlyCost()
                );

                auditLog.add(event);

                for (ScalingObserver observer : observers) {
                    observer.onScaling(event);
                }
            }

            return action;
        }
    }

    public static void main(String[] args) {
        try {
            ScalingPolicy policy = ScalingPolicy.standard();

            Cluster cluster = new Cluster();
            cluster.provision(4, 16, 200);
            cluster.provision(4, 16, 200);

            ScalingService service = new ScalingService(
                cluster,
                policy
            );

            service.addObserver(event ->
                System.out.println("AUDIT: " + event)
            );

            Instant start = Instant.parse(
                "2026-12-06T03:00:00Z"
            );

            System.out.println("INITIAL CLUSTER");
            System.out.println(
                "Instances: " + cluster.activeCount()
            );
            System.out.println(
                "Capacity: " + cluster.totalCapacity()
            );
            System.out.println(
                "Monthly cost: $" + cluster.monthlyCost()
            );

            System.out.println("\nHORIZONTAL SCALING");

            ScalingAction first = service.evaluate(
                new ResourceMetrics(
                    1200, 90, 88, 400, 3
                ),
                ScalingMode.HORIZONTAL,
                start
            );

            System.out.println("Action: " + first);

            cluster.distributeTraffic(1200);

            ScalingAction second = service.evaluate(
                new ResourceMetrics(
                    200, 15, 20, 40, 0
                ),
                ScalingMode.HORIZONTAL,
                start.plusSeconds(120)
            );

            System.out.println("Action: " + second);

            System.out.println("\nVERTICAL SCALING");

            Cluster verticalCluster = new Cluster();
            verticalCluster.provision(2, 4, 100);

            ScalingService verticalService =
                new ScalingService(verticalCluster, policy);

            ScalingAction verticalAction =
                verticalService.evaluate(
                    new ResourceMetrics(
                        300, 95, 90, 500, 5
                    ),
                    ScalingMode.VERTICAL,
                    start
                );

            System.out.println(
                "Action: " + verticalAction
            );

            System.out.println("\nCAPACITY PLANNING");

            CapacityPlanningService planner =
                new CapacityPlanningService();

            CapacityReport report = planner.plan(
                3000, 400, 60, 200
            );

            System.out.println(report);

            System.out.println(
                "Estimated latency: " +
                planner.estimateLatency(300, 400, 40) +
                " ms"
            );

            System.out.println("\nINSTANCE INVENTORY");

            cluster.inventory().forEach(instance ->
                System.out.printf(
                    "%s | CPU=%d | RAM=%.1f GB | " +
                    "Status=%s | Cost=$%.2f%n",
                    instance.id(),
                    instance.cpuCores(),
                    instance.memoryGb(),
                    instance.status(),
                    instance.monthlyCost()
                )
            );

            if (report.requiredInstances() != 13) {
                throw new ScalabilityException(
                    "Capacity planning test failed"
                );
            }

            System.out.println(
                "\nEnterprise scaling execution completed."
            );

        } catch (RuntimeException exception) {
            System.err.println(
                "Enterprise scaling failure: " +
                exception.getMessage()
            );
            System.exitCode = 1;
        }
    }
}
