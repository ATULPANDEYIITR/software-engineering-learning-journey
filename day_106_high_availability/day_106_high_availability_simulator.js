"use strict";

/**
 * High Availability Simulator
 * Demonstrates redundancy, automatic failover, and multi-zone architecture.
 */

class HighAvailabilityController {
    constructor() {
        this.zones = new Map([
            ["zone-a", { priority: 1, healthy: true }],
            ["zone-b", { priority: 2, healthy: true }],
            ["zone-c", { priority: 3, healthy: true }]
        ]);

        this.activeZone = "zone-a";
        this.events = [];
    }

    selectZone() {
        const candidates = [...this.zones.entries()]
            .filter(([, zone]) => zone.healthy)
            .sort((a, b) => a[1].priority - b[1].priority);

        return candidates.length > 0 ? candidates[0][0] : null;
    }

    updateHealth(zoneName, status) {
        if (!this.zones.has(zoneName)) {
            throw new Error(`Unknown zone: ${zoneName}`);
        }

        status = status.toUpperCase();

        if (!["UP", "DOWN"].includes(status)) {
            throw new Error("Status must be UP or DOWN");
        }

        const zone = this.zones.get(zoneName);
        zone.healthy = status === "UP";

        const previousZone = this.activeZone;

        if (
            this.activeZone === null ||
            !this.zones.get(this.activeZone).healthy
        ) {
            this.activeZone = this.selectZone();
        }

        if (previousZone !== this.activeZone) {
            const message = this.activeZone
                ? `FAILOVER: ${previousZone || "None"} -> ${this.activeZone}`
                : "SERVICE UNAVAILABLE: No healthy zones.";

            this.events.push(message);
            console.log(message);
        }

        console.log(
            `Zone ${zoneName}: ${status} | ` +
            `Active zone: ${this.activeZone || "NONE"}`
        );
    }

    displayStatus() {
        console.log("\n--- HIGH AVAILABILITY STATUS ---");

        for (const [name, zone] of this.zones) {
            const state = zone.healthy ? "HEALTHY" : "DOWN";
            const active = name === this.activeZone ? " [ACTIVE]" : "";

            console.log(`${name}: ${state}${active}`);
        }

        console.log(
            `Service availability: ${
                this.activeZone ? "AVAILABLE" : "UNAVAILABLE"
            }`
        );
    }
}

function main() {
    const readline = require("readline");

    const controller = new HighAvailabilityController();

    console.log("HIGH AVAILABILITY SIMULATOR");
    console.log("Zones: zone-a, zone-b, zone-c");
    console.log("Enter events: zone-a DOWN");
    console.log("Enter EXIT to stop.\n");

    controller.displayStatus();

    const rl = readline.createInterface({
        input: process.stdin,
        output: process.stdout,
        terminal: false
    });

    rl.on("line", (input) => {
        const line = input.trim();

        if (line.toUpperCase() === "EXIT") {
            rl.close();
            return;
        }

        if (!line) return;

        const parts = line.split(/\s+/);

        if (parts.length !== 2) {
            console.log("ERROR: Expected format: ZONE STATUS");
            return;
        }

        try {
            controller.updateHealth(parts[0], parts[1]);
        } catch (error) {
            console.log(`ERROR: ${error.message}`);
        }
    });

    rl.on("close", () => {
        controller.displayStatus();
    });
}

main();
