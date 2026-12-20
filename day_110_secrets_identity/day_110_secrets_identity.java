// Identity Access and Secret Lifecycle Auditor
// Topic: Secrets and Identity
// Compile: javac day_110_secrets_identity.java
// Run: java Day110SecretsIdentity
//
// Java 17 implementation of an evidence-based assessment. A PASS describes
// the supplied checks only and is not a guarantee about every real-world risk.

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

class Day110SecretsIdentity {

    record Rule(String name, double observed, String operator,
                double target, String rationale) {}

    record Control(String name, boolean passed, String rationale) {}

    static boolean compare(double observed, String operator, double target) {
        return switch (operator) {
            case "<" -> observed < target;
            case "<=" -> observed <= target;
            case "==" -> observed == target;
            case ">=" -> observed >= target;
            case ">" -> observed > target;
            default -> throw new IllegalArgumentException(
                "Unsupported comparison operator: " + operator);
        };
    }

    static String escapeJson(String value) {
        return value.replace("\\", "\\\\")
                    .replace("\"", "\\\"")
                    .replace("\n", "\\n")
                    .replace("\r", "\\r")
                    .replace("\t", "\\t");
    }

    static void printArray(String key, List<String> values) {
        System.out.print("  \"" + key + "\": [");
        for (int i = 0; i < values.size(); i++) {
            if (i > 0) System.out.print(", ");
            System.out.print("\"" + escapeJson(values.get(i)) + "\"");
        }
        System.out.println("]");
    }

    public static void main(String[] args) {
        try {
            String topic = "Secrets and Identity";
            String subject = "Production platform review";

            List<Rule> rules = List.of(
            new Rule("oldest_active_secret_age_days", 74, "<=", 60, "Production secrets should be rotated within the approved maximum age for their risk class."),
            new Rule("secret_rotation_sla_days", 30, "<=", 30, "The configured rotation interval must not exceed the approved rotation service level."),
            new Rule("stale_privileged_identities", 2, "==", 0, "Unused privileged identities must be disabled or removed after ownership verification.")
            );
            List<Control> controls = List.of(
            new Control("multifactor_authentication_enabled", true, "Require strong multifactor authentication for human privileged access."),
            new Control("least_privilege_roles_reviewed", false, "Remove broad roles and grant only the permissions needed for a defined task."),
            new Control("secret_store_used", true, "Keep credentials in a managed secret store rather than source code or plain configuration."),
            new Control("identity_activity_audited", true, "Record access, role changes, secret retrieval, and administrative actions."),
            new Control("revocation_and_rotation_tested", true, "Demonstrate that compromised credentials can be rotated and revoked without unsafe downtime.")
            );

            if (rules.isEmpty() || controls.isEmpty()) {
                throw new IllegalArgumentException("Rules and controls must not be empty.");
            }

            List<String> findings = new ArrayList<>();
            List<String> recommendations = new ArrayList<>();
            int passedCount = 0;
            int totalCount = 0;

            for (Rule rule : rules) {
                if (!Double.isFinite(rule.observed()) || !Double.isFinite(rule.target())) {
                    throw new IllegalArgumentException("Rule values must be finite numbers.");
                }
                boolean passed = compare(rule.observed(), rule.operator(), rule.target());
                totalCount++;
                if (passed) passedCount++;

                findings.add(String.format(Locale.ROOT,
                    "%s: %s | observed %.2f %s target %.2f | %s",
                    rule.name(), passed ? "PASS" : "FAIL",
                    rule.observed(), rule.operator(), rule.target(), rule.rationale()));

                if (!passed) {
                    recommendations.add("Remediate " + rule.name() + ": " + rule.rationale());
                }
            }

            for (Control control : controls) {
                totalCount++;
                if (control.passed()) passedCount++;
                findings.add(control.name() + ": " +
                    (control.passed() ? "PASS" : "FAIL") + " | " + control.rationale());

                if (!control.passed()) {
                    recommendations.add("Implement or verify " +
                        control.name() + ": " + control.rationale());
                }
            }

            double score = totalCount == 0 ? 0.0 : (passedCount * 100.0 / totalCount);
            String status = passedCount == totalCount ? "PASS" : "ACTION_REQUIRED";
            String maturity = score >= 90.0 ? "STRONG"
                : score >= 75.0 ? "DEVELOPING" : "AT_RISK";

            System.out.println("{");
            System.out.println("  \"topic\": \"" + escapeJson(topic) + "\",");
            System.out.println("  \"subject\": \"" + escapeJson(subject) + "\",");
            System.out.printf(Locale.ROOT, "  \"score_percent\": %.2f,%n", score);
            System.out.println("  \"passed_checks\": " + passedCount + ",");
            System.out.println("  \"total_checks\": " + totalCount + ",");
            System.out.println("  \"status\": \"" + status + "\",");
            System.out.println("  \"maturity\": \"" + maturity + "\",");
            printArray("findings", findings);
            System.out.println(",");
            printArray("recommended_actions", recommendations);
            System.out.println("}");

            if (!"PASS".equals(status)) System.exitCode = 2;
        } catch (IllegalArgumentException error) {
            System.err.println("Assessment error: " + error.getMessage());
            System.exit(1);
        }
    }
}
