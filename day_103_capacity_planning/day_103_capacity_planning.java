import java.util.Locale;
import java.util.Scanner;

/**
 * Capacity Planning Calculator.
 * Java 17 compatible.
 */
public class CapacityPlanning {

    private static final double SECONDS_PER_DAY = 86400.0;
    private static final double BYTES_PER_KB = 1024.0;
    private static final double BYTES_PER_GB = 1_000_000_000.0;
    private static final double BITS_PER_MBPS = 1_000_000.0;

    static class Input {
        final long dailyRequests;
        final double peakMultiplier;
        final double requestKB;
        final double responseKB;
        final double storageKB;
        final double retentionDays;
        final int replicationFactor;
        final double utilizationPercent;

        Input(long dailyRequests, double peakMultiplier,
              double requestKB, double responseKB,
              double storageKB, double retentionDays,
              int replicationFactor, double utilizationPercent) {

            this.dailyRequests = dailyRequests;
            this.peakMultiplier = peakMultiplier;
            this.requestKB = requestKB;
            this.responseKB = responseKB;
            this.storageKB = storageKB;
            this.retentionDays = retentionDays;
            this.replicationFactor = replicationFactor;
            this.utilizationPercent = utilizationPercent;
        }
    }

    static class Result {
        final double averageRPS;
        final double peakRPS;
        final double ingressMbps;
        final double egressMbps;
        final double totalBandwidthMbps;
        final double dailyStorageGB;
        final double retainedStorageGB;
        final double replicatedStorageGB;
        final double provisionedStorageGB;

        Result(Input input) {
            averageRPS = input.dailyRequests / SECONDS_PER_DAY;

            peakRPS = averageRPS * input.peakMultiplier;

            ingressMbps =
                peakRPS * input.requestKB * BYTES_PER_KB *
                8.0 / BITS_PER_MBPS;

            egressMbps =
                peakRPS * input.responseKB * BYTES_PER_KB *
                8.0 / BITS_PER_MBPS;

            totalBandwidthMbps = ingressMbps + egressMbps;

            dailyStorageGB =
                input.dailyRequests * input.storageKB *
                BYTES_PER_KB / BYTES_PER_GB;

            retainedStorageGB = dailyStorageGB * input.retentionDays;

            replicatedStorageGB =
                retainedStorageGB * input.replicationFactor;

            provisionedStorageGB =
                replicatedStorageGB / (input.utilizationPercent / 100.0);

            double[] calculatedValues = {
                averageRPS, peakRPS, ingressMbps, egressMbps,
                totalBandwidthMbps, dailyStorageGB,
                retainedStorageGB, replicatedStorageGB,
                provisionedStorageGB
            };

            for (double value : calculatedValues) {
                if (!Double.isFinite(value)) {
                    throw new ArithmeticException(
                        "Calculation produced a non-finite result."
                    );
                }
            }
        }
    }

    private static void validate(Input input) {
        if (input.dailyRequests <= 0) {
            throw new IllegalArgumentException(
                "Daily requests must be positive."
            );
        }

        if (!Double.isFinite(input.peakMultiplier) ||
            input.peakMultiplier < 1.0) {
            throw new IllegalArgumentException(
                "Peak multiplier must be finite and at least 1."
            );
        }

        if (!Double.isFinite(input.requestKB) || input.requestKB <= 0 ||
            !Double.isFinite(input.responseKB) || input.responseKB <= 0 ||
            !Double.isFinite(input.storageKB) || input.storageKB <= 0) {
            throw new IllegalArgumentException(
                "Data sizes must be finite and positive."
            );
        }

        if (!Double.isFinite(input.retentionDays) ||
            input.retentionDays <= 0) {
            throw new IllegalArgumentException(
                "Retention days must be finite and positive."
            );
        }

        if (input.replicationFactor < 1) {
            throw new IllegalArgumentException(
                "Replication factor must be positive."
            );
        }

        if (!Double.isFinite(input.utilizationPercent) ||
            input.utilizationPercent <= 0 ||
            input.utilizationPercent > 100) {
            throw new IllegalArgumentException(
                "Utilization must be between 0 and 100."
            );
        }
    }

    private static void display(Result result) {
        System.out.println("\nCAPACITY ESTIMATION");
        System.out.println("=".repeat(65));

        print("Average requests/second", result.averageRPS);
        print("Peak requests/second", result.peakRPS);
        print("Peak ingress bandwidth (Mbps)", result.ingressMbps);
        print("Peak egress bandwidth (Mbps)", result.egressMbps);
        print("Total peak bandwidth (Mbps)", result.totalBandwidthMbps);
        print("Daily storage (GB)", result.dailyStorageGB);
        print("Logical retained storage (GB)", result.retainedStorageGB);
        print("Storage after replication (GB)", result.replicatedStorageGB);
        print("Required provisioned storage (GB)",
              result.provisionedStorageGB);

        System.out.println("=".repeat(65));
        System.out.println("Bandwidth units: decimal Mbps");
        System.out.println("Storage units: decimal GB");
    }

    private static void print(String label, double value) {
        System.out.printf(
            Locale.US,
            "%-43s %,.4f%n",
            label,
            value
        );
    }

    public static void main(String[] args) {
        System.out.println("CAPACITY PLANNING CALCULATOR");
        System.out.println("-----------------------------------");
        System.out.println("Enter 8 space-separated values:");
        System.out.println("1. Daily requests");
        System.out.println("2. Peak traffic multiplier");
        System.out.println("3. Average request size (KB)");
        System.out.println("4. Average response size (KB)");
        System.out.println("5. Storage per request (KB)");
        System.out.println("6. Retention period (days)");
        System.out.println("7. Replication factor");
        System.out.println("8. Target storage utilization (%)");
        System.out.print("\nInputs: ");

        try (Scanner scanner = new Scanner(System.in)) {
            if (!scanner.hasNextLine()) {
                throw new IllegalArgumentException("Input is required.");
            }

            String line = scanner.nextLine().trim();
            String[] tokens = line.split("\\s+");

            if (tokens.length != 8) {
                throw new IllegalArgumentException(
                    "Exactly 8 input values are required."
                );
            }

            long dailyRequests = Long.parseLong(tokens[0]);
            double peakMultiplier = Double.parseDouble(tokens[1]);
            double requestKB = Double.parseDouble(tokens[2]);
            double responseKB = Double.parseDouble(tokens[3]);
            double storageKB = Double.parseDouble(tokens[4]);
            double retentionDays = Double.parseDouble(tokens[5]);
            int replicationFactor = Integer.parseInt(tokens[6]);
            double utilizationPercent = Double.parseDouble(tokens[7]);

            Input input = new Input(
                dailyRequests,
                peakMultiplier,
                requestKB,
                responseKB,
                storageKB,
                retentionDays,
                replicationFactor,
                utilizationPercent
            );

            validate(input);
            Result result = new Result(input);
            display(result);

        } catch (NumberFormatException error) {
            System.err.println("Input error: Invalid numeric value.");
            System.exit(1);
        } catch (IllegalArgumentException | ArithmeticException error) {
            System.err.println("Calculation error: " + error.getMessage());
            System.exit(1);
        }
    }
}
