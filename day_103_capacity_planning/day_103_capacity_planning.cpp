#include <iostream>
#include <iomanip>
#include <vector>
#include <string>
#include <cmath>
#include <limits>
#include <stdexcept>

using namespace std;

struct CapacityInput {
    long long dailyRequests;
    double peakMultiplier;
    double requestKB;
    double responseKB;
    double storageKB;
    double retentionDays;
    int replicationFactor;
    double utilizationPercent;
};

struct CapacityResult {
    double averageRPS;
    double peakRPS;
    double ingressMbps;
    double egressMbps;
    double totalBandwidthMbps;
    double dailyStorageGB;
    double retainedStorageGB;
    double replicatedStorageGB;
    double provisionedStorageGB;
};

constexpr double SECONDS_PER_DAY = 86400.0;
constexpr double BYTES_PER_KB = 1024.0;
constexpr double BYTES_PER_GB = 1000000000.0;
constexpr double BITS_PER_MBPS = 1000000.0;

bool finite(double value) {
    return std::isfinite(value);
}

void validate(const CapacityInput& input) {
    if (input.dailyRequests <= 0) {
        throw invalid_argument("Daily requests must be positive.");
    }

    if (!finite(input.peakMultiplier) || input.peakMultiplier < 1.0) {
        throw invalid_argument("Peak multiplier must be finite and at least 1.");
    }

    if (!finite(input.requestKB) || input.requestKB <= 0 ||
        !finite(input.responseKB) || input.responseKB <= 0 ||
        !finite(input.storageKB) || input.storageKB <= 0) {
        throw invalid_argument("All data sizes must be finite and positive.");
    }

    if (!finite(input.retentionDays) || input.retentionDays <= 0) {
        throw invalid_argument("Retention days must be finite and positive.");
    }

    if (input.replicationFactor < 1) {
        throw invalid_argument("Replication factor must be at least 1.");
    }

    if (!finite(input.utilizationPercent) ||
        input.utilizationPercent <= 0 ||
        input.utilizationPercent > 100) {
        throw invalid_argument("Utilization must be between 0 and 100.");
    }
}

CapacityResult calculate(const CapacityInput& input) {
    validate(input);

    CapacityResult result{};

    result.averageRPS =
        static_cast<double>(input.dailyRequests) / SECONDS_PER_DAY;

    result.peakRPS = result.averageRPS * input.peakMultiplier;

    result.ingressMbps =
        result.peakRPS * input.requestKB * BYTES_PER_KB *
        8.0 / BITS_PER_MBPS;

    result.egressMbps =
        result.peakRPS * input.responseKB * BYTES_PER_KB *
        8.0 / BITS_PER_MBPS;

    result.totalBandwidthMbps =
        result.ingressMbps + result.egressMbps;

    result.dailyStorageGB =
        static_cast<double>(input.dailyRequests) *
        input.storageKB * BYTES_PER_KB / BYTES_PER_GB;

    result.retainedStorageGB =
        result.dailyStorageGB * input.retentionDays;

    result.replicatedStorageGB =
        result.retainedStorageGB * input.replicationFactor;

    result.provisionedStorageGB =
        result.replicatedStorageGB / (input.utilizationPercent / 100.0);

    const double calculatedValues[] = {
        result.averageRPS,
        result.peakRPS,
        result.ingressMbps,
        result.egressMbps,
        result.totalBandwidthMbps,
        result.dailyStorageGB,
        result.retainedStorageGB,
        result.replicatedStorageGB,
        result.provisionedStorageGB
    };

    for (double value : calculatedValues) {
        if (!finite(value)) {
            throw overflow_error("Calculation produced a non-finite result.");
        }
    }

    return result;
}

void display(const CapacityResult& result) {
    cout << fixed << setprecision(4);
    cout << "\nCAPACITY ESTIMATION\n";
    cout << string(65, '=') << '\n';

    cout << left << setw(43) << "Average requests/second"
         << result.averageRPS << '\n';

    cout << left << setw(43) << "Peak requests/second"
         << result.peakRPS << '\n';

    cout << left << setw(43) << "Peak ingress bandwidth (Mbps)"
         << result.ingressMbps << '\n';

    cout << left << setw(43) << "Peak egress bandwidth (Mbps)"
         << result.egressMbps << '\n';

    cout << left << setw(43) << "Total peak bandwidth (Mbps)"
         << result.totalBandwidthMbps << '\n';

    cout << left << setw(43) << "Daily storage (GB)"
         << result.dailyStorageGB << '\n';

    cout << left << setw(43) << "Logical retained storage (GB)"
         << result.retainedStorageGB << '\n';

    cout << left << setw(43) << "Storage after replication (GB)"
         << result.replicatedStorageGB << '\n';

    cout << left << setw(43) << "Required provisioned storage (GB)"
         << result.provisionedStorageGB << '\n';

    cout << string(65, '=') << '\n';
}

int main() {
    cout << "CAPACITY PLANNING CALCULATOR\n";
    cout << "Enter 8 space-separated values:\n";
    cout << "1. Daily requests\n";
    cout << "2. Peak traffic multiplier\n";
    cout << "3. Average request size (KB)\n";
    cout << "4. Average response size (KB)\n";
    cout << "5. Storage per request (KB)\n";
    cout << "6. Retention period (days)\n";
    cout << "7. Replication factor\n";
    cout << "8. Target storage utilization (%)\n\n";

    CapacityInput input{};

    if (!(cin >> input.dailyRequests
              >> input.peakMultiplier
              >> input.requestKB
              >> input.responseKB
              >> input.storageKB
              >> input.retentionDays
              >> input.replicationFactor
              >> input.utilizationPercent)) {
        cerr << "Input error: Enter exactly 8 valid numeric values.\n";
        return 1;
    }

    string extra;
    if (cin >> extra) {
        cerr << "Input error: Unexpected additional input.\n";
        return 1;
    }

    try {
        CapacityResult result = calculate(input);
        display(result);
    } catch (const exception& error) {
        cerr << "Calculation error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
