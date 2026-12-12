"use strict";

/**
 * Capacity Planning Calculator.
 * Calculates traffic, bandwidth, and storage requirements.
 * Runtime: Node.js 18+
 */

const readline = require("node:readline");

const SECONDS_PER_DAY = 86400;
const BYTES_PER_KB = 1024;
const BYTES_PER_GB = 1_000_000_000;
const BITS_PER_MBPS = 1_000_000;

function validateInputs(values) {
    if (values.length !== 8) {
        throw new Error("Exactly 8 input values are required.");
    }

    const [
        dailyRequests,
        peakMultiplier,
        requestKB,
        responseKB,
        storageKB,
        retentionDays,
        replicationFactor,
        utilizationPercent
    ] = values;

    if (!values.every(Number.isFinite)) {
        throw new Error("All inputs must be finite numbers.");
    }

    if (!Number.isSafeInteger(dailyRequests) || dailyRequests <= 0) {
        throw new Error("Daily requests must be a positive safe integer.");
    }

    if (peakMultiplier < 1) {
        throw new Error("Peak multiplier must be at least 1.");
    }

    if (requestKB <= 0 || responseKB <= 0 || storageKB <= 0) {
        throw new Error("Data sizes must be positive.");
    }

    if (retentionDays <= 0) {
        throw new Error("Retention days must be positive.");
    }

    if (!Number.isSafeInteger(replicationFactor) || replicationFactor < 1) {
        throw new Error("Replication factor must be a positive integer.");
    }

    if (utilizationPercent <= 0 || utilizationPercent > 100) {
        throw new Error("Utilization must be between 0 and 100.");
    }

    return {
        dailyRequests,
        peakMultiplier,
        requestKB,
        responseKB,
        storageKB,
        retentionDays,
        replicationFactor,
        utilization: utilizationPercent / 100
    };
}

function calculateCapacity(values) {
    const input = validateInputs(values);

    const averageRPS = input.dailyRequests / SECONDS_PER_DAY;
    const peakRPS = averageRPS * input.peakMultiplier;

    const ingressMbps =
        peakRPS * input.requestKB * BYTES_PER_KB * 8 / BITS_PER_MBPS;

    const egressMbps =
        peakRPS * input.responseKB * BYTES_PER_KB * 8 / BITS_PER_MBPS;

    const dailyStorageGB =
        input.dailyRequests * input.storageKB * BYTES_PER_KB / BYTES_PER_GB;

    const retainedStorageGB =
        dailyStorageGB * input.retentionDays;

    const replicatedStorageGB =
        retainedStorageGB * input.replicationFactor;

    const provisionedStorageGB =
        replicatedStorageGB / input.utilization;

    const results = {
        "Daily requests": input.dailyRequests,
        "Average requests/second": averageRPS,
        "Peak requests/second": peakRPS,
        "Peak ingress bandwidth (Mbps)": ingressMbps,
        "Peak egress bandwidth (Mbps)": egressMbps,
        "Total peak bandwidth (Mbps)": ingressMbps + egressMbps,
        "Daily storage (GB)": dailyStorageGB,
        "Logical retained storage (GB)": retainedStorageGB,
        "Storage after replication (GB)": replicatedStorageGB,
        "Required provisioned storage (GB)": provisionedStorageGB
    };

    for (const [name, value] of Object.entries(results)) {
        if (!Number.isFinite(value)) {
            throw new Error(`Calculation overflow: ${name}`);
        }
    }

    return results;
}

function main() {
    console.log("CAPACITY PLANNING CALCULATOR");
    console.log("-----------------------------------");
    console.log("Enter 8 space-separated values:");
    console.log("1. Daily requests");
    console.log("2. Peak traffic multiplier");
    console.log("3. Average request size (KB)");
    console.log("4. Average response size (KB)");
    console.log("5. Storage per request (KB)");
    console.log("6. Retention period (days)");
    console.log("7. Replication factor");
    console.log("8. Target storage utilization (%)");

    const rl = readline.createInterface({
        input: process.stdin,
        output: process.stdout
    });

    rl.question("\nInputs: ", (answer) => {
        try {
            const values = answer.trim().split(/\s+/).map(Number);
            const results = calculateCapacity(values);

            console.log("\nCAPACITY ESTIMATION");
            console.log("=".repeat(65));

            for (const [metric, value] of Object.entries(results)) {
                console.log(
                    `${metric.padEnd(43)} ${value.toLocaleString("en-US", {
                        maximumFractionDigits: 4
                    })}`
                );
            }

            console.log("=".repeat(65));
            console.log("Bandwidth units: decimal Mbps");
            console.log("Storage units: decimal GB");
        } catch (error) {
            console.error(`Input error: ${error.message}`);
            process.exitCode = 1;
        } finally {
            rl.close();
        }
    });
}

if (require.main === module) {
    main();
}

module.exports = { calculateCapacity };
