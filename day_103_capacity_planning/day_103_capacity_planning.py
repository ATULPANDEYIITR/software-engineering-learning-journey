#!/usr/bin/env python3
"""Capacity Planning Calculator: traffic, storage, and bandwidth."""

import math
import sys


def validate_inputs(values):
    if len(values) != 8:
        raise ValueError("Exactly 8 input values are required.")

    daily_requests, peak_multiplier, request_kb, response_kb, storage_kb, retention_days, replication_factor, utilization_percent = values

    numeric_values = values[:6] + [utilization_percent]

    if not all(math.isfinite(v) for v in numeric_values):
        raise ValueError("All numeric inputs must be finite.")

    if daily_requests <= 0 or not daily_requests.is_integer():
        raise ValueError("Daily requests must be a positive integer.")

    if peak_multiplier < 1:
        raise ValueError("Peak multiplier must be at least 1.")

    if request_kb <= 0 or response_kb <= 0 or storage_kb <= 0:
        raise ValueError("Data sizes must be positive.")

    if retention_days <= 0:
        raise ValueError("Retention days must be positive.")

    if not replication_factor.is_integer() or replication_factor < 1:
        raise ValueError("Replication factor must be a positive integer.")

    if not 0 < utilization_percent <= 100:
        raise ValueError("Utilization must be between 0 and 100.")

    return (
        daily_requests,
        peak_multiplier,
        request_kb,
        response_kb,
        storage_kb,
        retention_days,
        int(replication_factor),
        utilization_percent / 100.0,
    )


def calculate_capacity(values):
    (
        daily_requests,
        peak_multiplier,
        request_kb,
        response_kb,
        storage_kb,
        retention_days,
        replication_factor,
        utilization,
    ) = validate_inputs(values)

    seconds_per_day = 86400
    bytes_per_kb = 1024
    bytes_per_gb = 1_000_000_000
    bits_per_mbps = 1_000_000

    average_rps = daily_requests / seconds_per_day
    peak_rps = average_rps * peak_multiplier

    ingress_mbps = (
        peak_rps * request_kb * bytes_per_kb * 8
        / bits_per_mbps
    )

    egress_mbps = (
        peak_rps * response_kb * bytes_per_kb * 8
        / bits_per_mbps
    )

    total_bandwidth_mbps = ingress_mbps + egress_mbps

    daily_storage_gb = (
        daily_requests * storage_kb * bytes_per_kb
        / bytes_per_gb
    )

    retained_storage_gb = daily_storage_gb * retention_days

    replicated_storage_gb = (
        retained_storage_gb * replication_factor
    )

    provisioned_storage_gb = replicated_storage_gb / utilization

    return {
        "Daily requests": daily_requests,
        "Average requests/second": average_rps,
        "Peak requests/second": peak_rps,
        "Peak ingress bandwidth (Mbps)": ingress_mbps,
        "Peak egress bandwidth (Mbps)": egress_mbps,
        "Total peak bandwidth (Mbps)": total_bandwidth_mbps,
        "Daily storage (GB)": daily_storage_gb,
        "Logical retained storage (GB)": retained_storage_gb,
        "Storage after replication (GB)": replicated_storage_gb,
        "Required provisioned storage (GB)": provisioned_storage_gb,
    }


def main():
    print("CAPACITY PLANNING CALCULATOR")
    print("-" * 35)
    print("Enter 8 space-separated values:")
    print("1. Daily requests")
    print("2. Peak traffic multiplier")
    print("3. Average request size (KB)")
    print("4. Average response size (KB)")
    print("5. Storage per request (KB)")
    print("6. Retention period (days)")
    print("7. Replication factor")
    print("8. Target storage utilization (%)")

    try:
        values = [float(x) for x in input("\nInputs: ").split()]
        results = calculate_capacity(values)

        print("\nCAPACITY ESTIMATION")
        print("=" * 55)

        for metric, value in results.items():
            print(f"{metric:<43} {value:,.4f}")

        print("=" * 55)
        print("Bandwidth units: decimal Mbps")
        print("Storage units: decimal GB")

    except (ValueError, OverflowError) as error:
        print(f"Input error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
