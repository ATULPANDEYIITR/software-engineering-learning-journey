import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Scanner;

/**
 * High Availability Simulator
 * Demonstrates redundancy, automatic failover, and multi-zone architecture.
 */
public class HighAvailabilityController {

    static class Zone {
        private final String name;
        private final int priority;
        private boolean healthy;

        Zone(String name, int priority) {
            this.name = name;
            this.priority = priority;
            this.healthy = true;
        }

        public String getName() {
            return name;
        }

        public int getPriority() {
            return priority;
        }

        public boolean isHealthy() {
            return healthy;
        }

        public void setHealthy(boolean healthy) {
            this.healthy = healthy;
        }
    }

    private final Map<String, Zone> zones = new LinkedHashMap<>();
    private final List<String> events = new ArrayList<>();

    private String activeZone = "zone-a";

    public HighAvailabilityController() {
        zones.put("zone-a", new Zone("zone-a", 1));
        zones.put("zone-b", new Zone("zone-b", 2));
        zones.put("zone-c", new Zone("zone-c", 3));
    }

    private Optional<String> selectZone() {
        return zones.values()
                .stream()
                .filter(Zone::isHealthy)
                .min(Comparator.comparingInt(Zone::getPriority))
                .map(Zone::getName);
    }

    public void updateHealth(String zoneName, String status) {
        Zone zone = zones.get(zoneName);

        if (zone == null) {
            throw new IllegalArgumentException(
                    "Unknown zone: " + zoneName
            );
        }

        String normalizedStatus = status.toUpperCase();

        if (!normalizedStatus.equals("UP")
                && !normalizedStatus.equals("DOWN")) {
            throw new IllegalArgumentException(
                    "Status must be UP or DOWN"
            );
        }

        zone.setHealthy(normalizedStatus.equals("UP"));

        String previousZone = activeZone;

        if (activeZone == null
                || !zones.get(activeZone).isHealthy()) {
            activeZone = selectZone().orElse(null);
        }

        if (!java.util.Objects.equals(previousZone, activeZone)) {
            String message;

            if (activeZone == null) {
                message =
                        "SERVICE UNAVAILABLE: No healthy zones.";
            } else {
                message = "FAILOVER: "
                        + (previousZone == null ? "None" : previousZone)
                        + " -> " + activeZone;
            }

            events.add(message);
            System.out.println(message);
        }

        System.out.println(
                "Zone " + zoneName
                        + ": " + normalizedStatus
                        + " | Active zone: "
                        + (activeZone == null ? "NONE" : activeZone)
        );
    }

    public void displayStatus() {
        System.out.println("\n--- HIGH AVAILABILITY STATUS ---");

        for (Zone zone : zones.values()) {
            String state = zone.isHealthy() ? "HEALTHY" : "DOWN";

            String active = zone.getName().equals(activeZone)
                    ? " [ACTIVE]"
                    : "";

            System.out.println(
                    zone.getName() + ": " + state + active
            );
        }

        System.out.println(
                "Service availability: "
                        + (activeZone == null
                        ? "UNAVAILABLE"
                        : "AVAILABLE")
        );
    }

    public static void main(String[] args) {
        HighAvailabilityController controller =
                new HighAvailabilityController();

        System.out.println("HIGH AVAILABILITY SIMULATOR");
        System.out.println("Zones: zone-a, zone-b, zone-c");
        System.out.println("Enter events: zone-a DOWN");
        System.out.println("Enter EXIT to stop.\n");

        controller.displayStatus();

        try (Scanner scanner = new Scanner(System.in)) {
            while (scanner.hasNextLine()) {
                String line = scanner.nextLine().trim();

                if (line.equalsIgnoreCase("EXIT")) {
                    break;
                }

                if (line.isEmpty()) {
                    continue;
                }

                String[] parts = line.split("\\s+");

                if (parts.length != 2) {
                    System.out.println(
                            "ERROR: Expected format: ZONE STATUS"
                    );
                    continue;
                }

                try {
                    controller.updateHealth(parts[0], parts[1]);
                } catch (IllegalArgumentException error) {
                    System.out.println(
                            "ERROR: " + error.getMessage()
                    );
                }
            }
        }

        controller.displayStatus();
    }
}
