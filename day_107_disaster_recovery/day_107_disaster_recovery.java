import java.util.ArrayList;
import java.util.List;
import java.util.Map;

public class DisasterRecovery {

    enum RecoveryStrategy {
        BACKUP_RESTORE("backup-restore"),
        WARM_STANDBY("warm-standby"),
        HOT_STANDBY("hot-standby");

        private final String label;

        RecoveryStrategy(String label) {
            this.label = label;
        }

        public String getLabel() {
            return label;
        }
    }

    record DisasterRecoveryPlan(
        String workload,
        double targetRPO,
        double targetRTO,
        double backupInterval,
        double replicationLag,
        double restoreTime,
        double failoverTime,
        RecoveryStrategy strategy,
        int retentionDays
    ) {}

    record RecoveryResult(
        double achievedRPO,
        double achievedRTO,
        boolean rpoPass,
        boolean rtoPass,
        boolean overallPass,
        List<String> recommendations
    ) {}

    static void validate(DisasterRecoveryPlan plan) {
        if (
            plan.workload() == null ||
            plan.workload().isBlank() ||
            plan.workload().length() > 100
        ) {
            throw new IllegalArgumentException("Invalid workload name.");
        }

        if (plan.workload().chars().anyMatch(
            c -> Character.isISOControl(c)
        )) {
            throw new IllegalArgumentException("Invalid workload characters.");
        }

        Map<String, Double> values = Map.of(
            "targetRPO", plan.targetRPO(),
            "targetRTO", plan.targetRTO(),
            "backupInterval", plan.backupInterval(),
            "replicationLag", plan.replicationLag(),
            "restoreTime", plan.restoreTime(),
            "failoverTime", plan.failoverTime()
        );

        for (var entry : values.entrySet()) {
            double value = entry.getValue();

            if (!Double.isFinite(value) || value < 0 || value > 525600) {
                throw new IllegalArgumentException(
                    "Invalid value for " + entry.getKey()
                );
            }
        }

        if (plan.targetRPO() <= 0 || plan.targetRTO() <= 0) {
            throw new IllegalArgumentException(
                "RPO and RTO targets must be positive."
            );
        }

        if (plan.backupInterval() <= 0) {
            throw new IllegalArgumentException(
                "Backup interval must be positive."
            );
        }

        if (plan.retentionDays() < 1 || plan.retentionDays() > 3650) {
            throw new IllegalArgumentException(
                "Retention must be between 1 and 3650 days."
            );
        }

        if (plan.strategy() == null) {
            throw new IllegalArgumentException(
                "Recovery strategy is required."
            );
        }

        if (
            plan.strategy() != RecoveryStrategy.BACKUP_RESTORE &&
            plan.replicationLag() <= 0
        ) {
            throw new IllegalArgumentException(
                "Standby strategies require positive replication lag."
            );
        }
    }

    static RecoveryResult evaluate(DisasterRecoveryPlan plan) {
        validate(plan);

        double achievedRPO;
        double achievedRTO;

        switch (plan.strategy()) {
            case BACKUP_RESTORE -> {
                achievedRPO = plan.backupInterval();
                achievedRTO = plan.restoreTime() + plan.failoverTime();
            }

            case WARM_STANDBY -> {
                achievedRPO = plan.replicationLag();
                achievedRTO = plan.restoreTime() * 0.25
                    + plan.failoverTime();
            }

            case HOT_STANDBY -> {
                achievedRPO = plan.replicationLag();
                achievedRTO = plan.failoverTime();
            }

            default -> throw new IllegalArgumentException(
                "Unsupported recovery strategy."
            );
        }

        boolean rpoPass = achievedRPO <= plan.targetRPO();
        boolean rtoPass = achievedRTO <= plan.targetRTO();

        List<String> recommendations = new ArrayList<>();

        if (!rpoPass) {
            recommendations.add(
                "Reduce backup interval or replication lag."
            );
        }

        if (!rtoPass) {
            recommendations.add(
                "Reduce restoration or failover duration."
            );
        }

        if (plan.retentionDays() < 30) {
            recommendations.add(
                "Consider extending backup retention to at least 30 days."
            );
        }

        if (plan.strategy() == RecoveryStrategy.BACKUP_RESTORE) {
            recommendations.add(
                "Consider warm or hot standby for faster recovery."
            );
        }

        recommendations.add(
            "Perform periodic backup restoration and disaster recovery tests."
        );

        return new RecoveryResult(
            achievedRPO,
            achievedRTO,
            rpoPass,
            rtoPass,
            rpoPass && rtoPass,
            List.copyOf(recommendations)
        );
    }

    static void printResult(
        DisasterRecoveryPlan plan,
        RecoveryResult result
    ) {
        System.out.println("{");

        System.out.println("  \"workload\": \"" + plan.workload() + "\",");
        System.out.println(
            "  \"strategy\": \"" + plan.strategy().getLabel() + "\","
        );

        System.out.println("  \"targets\": {");
        System.out.println("    \"rpo_minutes\": " + plan.targetRPO() + ",");
        System.out.println("    \"rto_minutes\": " + plan.targetRTO());
        System.out.println("  },");

        System.out.println("  \"achieved\": {");
        System.out.println(
            "    \"rpo_minutes\": " + result.achievedRPO() + ","
        );
        System.out.println(
            "    \"rto_minutes\": " + result.achievedRTO()
        );
        System.out.println("  },");

        System.out.println("  \"backup\": {");
        System.out.println(
            "    \"interval_minutes\": " + plan.backupInterval() + ","
        );
        System.out.println(
            "    \"retention_days\": " + plan.retentionDays()
        );
        System.out.println("  },");

        System.out.println("  \"compliance\": {");
        System.out.println("    \"rpo\": " + result.rpoPass() + ",");
        System.out.println("    \"rto\": " + result.rtoPass() + ",");
        System.out.println("    \"overall\": " + result.overallPass());
        System.out.println("  },");

        System.out.println("  \"recommendations\": [");

        for (int i = 0; i < result.recommendations().size(); i++) {
            String recommendation = result.recommendations().get(i);

            System.out.print("    \"" + recommendation + "\"");

            if (i + 1 < result.recommendations().size()) {
                System.out.print(",");
            }

            System.out.println();
        }

        System.out.println("  ]");
        System.out.println("}");
    }

    public static void main(String[] args) {
        try {
            DisasterRecoveryPlan plan = new DisasterRecoveryPlan(
                "Production Database",
                15,
                60,
                10,
                2,
                120,
                5,
                RecoveryStrategy.WARM_STANDBY,
                30
            );

            RecoveryResult result = evaluate(plan);

            printResult(plan, result);

        } catch (IllegalArgumentException error) {
            System.err.println("Error: " + error.getMessage());
            System.exit(1);
        }
    }
}
