#!/usr/bin/env python3
"""
High Availability Simulator
Demonstrates redundancy, automatic failover, and multi-zone architecture.
"""

from dataclasses import dataclass
from typing import Dict, List, Optional
import sys


@dataclass
class Zone:
    name: str
    priority: int
    healthy: bool = True


class HighAvailabilityController:
    def __init__(self):
        self.zones: Dict[str, Zone] = {
            "zone-a": Zone("zone-a", 1),
            "zone-b": Zone("zone-b", 2),
            "zone-c": Zone("zone-c", 3),
        }
        self.active_zone: Optional[str] = "zone-a"
        self.events: List[str] = []

    def select_zone(self) -> Optional[str]:
        healthy_zones = [
            zone for zone in self.zones.values()
            if zone.healthy
        ]

        if not healthy_zones:
            return None

        healthy_zones.sort(key=lambda zone: zone.priority)
        return healthy_zones[0].name

    def update_health(self, zone_name: str, status: str) -> None:
        if zone_name not in self.zones:
            raise ValueError(f"Unknown zone: {zone_name}")

        status = status.upper()

        if status not in {"UP", "DOWN"}:
            raise ValueError("Status must be UP or DOWN")

        zone = self.zones[zone_name]
        zone.healthy = status == "UP"

        previous_zone = self.active_zone

        if self.active_zone is None or not self.zones[
            self.active_zone
        ].healthy:
            self.active_zone = self.select_zone()

        if previous_zone != self.active_zone:
            if self.active_zone is None:
                message = "SERVICE UNAVAILABLE: No healthy zones."
            else:
                message = (
                    f"FAILOVER: {previous_zone or 'None'} "
                    f"-> {self.active_zone}"
                )

            self.events.append(message)
            print(message)

        print(
            f"Zone {zone_name}: {status} | "
            f"Active zone: {self.active_zone or 'NONE'}"
        )

    def display_status(self) -> None:
        print("\n--- HIGH AVAILABILITY STATUS ---")

        for zone in sorted(
            self.zones.values(),
            key=lambda item: item.priority
        ):
            state = "HEALTHY" if zone.healthy else "DOWN"
            active = " [ACTIVE]" if zone.name == self.active_zone else ""
            print(f"{zone.name}: {state}{active}")

        print(
            f"Service availability: "
            f"{'AVAILABLE' if self.active_zone else 'UNAVAILABLE'}"
        )


def main():
    controller = HighAvailabilityController()

    print("HIGH AVAILABILITY SIMULATOR")
    print("Zones: zone-a, zone-b, zone-c")
    print("Enter events: zone-a DOWN")
    print("Enter EXIT to stop.\n")

    controller.display_status()

    try:
        for line in sys.stdin:
            line = line.strip()

            if line.upper() == "EXIT":
                break

            if not line:
                continue

            parts = line.split()

            if len(parts) != 2:
                print("ERROR: Expected format: ZONE STATUS")
                continue

            try:
                controller.update_health(parts[0], parts[1])
            except ValueError as error:
                print(f"ERROR: {error}")

        controller.display_status()

    except KeyboardInterrupt:
        print("\nSimulation interrupted.")


if __name__ == "__main__":
    main()
