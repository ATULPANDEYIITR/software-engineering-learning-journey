// Threat Model and Secure Design Risk Evaluator
// Topic: Security Engineering
// Compile: javac day_108_security_engineering.java
// Run: java Day108SecurityEngineering
//
// Java 17 implementation of an evidence-based assessment. A PASS describes
// the supplied checks only and is not a guarantee about every real-world risk.

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

class Day108SecurityEngineering {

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
            String topic = "Security Engineering";
            String subject = "Production platform review";

            List<Rule> rules = List.of(
            new Rule("highest_residual_risk_score", 12, "<=", 9, "Likelihood multiplied by impact must remain within the agreed risk appetite after mitigations."),
            new Rule("threat_model_scope_coverage_pct", 96, ">=", 90, "Critical assets, entry points, data flows, and trust boundaries should be represented in the model."),
            new Rule("days_since_threat_model_review", 45, "<=", 30, "A material architecture or threat change should trigger a timely model review.")
            );
            List<Control> controls = List.of(
            new Control("critical_assets_classified", true, "Identify sensitive data, privileged actions, and business-critical services."),
            new Control("trust_boundaries_documented", true, "Document where identity, privilege, network, or data ownership changes."),
            new Control("mitigation_owner_assigned", false, "Every high-risk threat needs an accountable owner, due date, and verification evidence."),
            new Control("abuse_cases_tested", true, "Test misuse and attacker-oriented scenarios, not only normal user journeys.")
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
