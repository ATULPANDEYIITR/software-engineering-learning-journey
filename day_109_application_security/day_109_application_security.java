// Secure API and Application Control Evaluator
// Topic: Application Security
// Compile: javac day_109_application_security.java
// Run: java Day109ApplicationSecurity
//
// Java 17 implementation of an evidence-based assessment. A PASS describes
// the supplied checks only and is not a guarantee about every real-world risk.

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

class Day109ApplicationSecurity {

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
            String topic = "Application Security";
            String subject = "Production platform review";

            List<Rule> rules = List.of(
            new Rule("unauthenticated_sensitive_requests_accepted", 1, "==", 0, "Sensitive endpoints must reject requests without a valid authenticated identity."),
            new Rule("validated_input_coverage_pct", 92, ">=", 95, "Validation should cover every externally controlled field, including path, query, header, and body values."),
            new Rule("rate_limit_policy_coverage_pct", 100, ">=", 100, "Abuse-prone endpoints should have documented and tested request limits.")
            );
            List<Control> controls = List.of(
            new Control("authentication_enforced", true, "Use a well-defined identity flow and reject invalid or expired credentials."),
            new Control("object_level_authorization_enforced", false, "Verify that each caller can access only the specific object and action they are permitted to use."),
            new Control("parameterized_database_queries", true, "Bind query values rather than concatenating untrusted input into SQL statements."),
            new Control("tls_required_for_sensitive_traffic", true, "Protect credentials and sensitive application data in transit."),
            new Control("security_headers_and_safe_errors_configured", true, "Avoid verbose error leakage and configure appropriate browser-facing security headers.")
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
