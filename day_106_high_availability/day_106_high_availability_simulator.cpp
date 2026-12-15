#include <algorithm>
#include <iostream>
#include <map>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

struct Zone {
    string name;
    int priority;
    bool healthy;
};

class HighAvailabilityController {
private:
    map<string, Zone> zones;
    optional<string> activeZone;
    vector<string> events;

public:
    HighAvailabilityController() {
        zones.emplace("zone-a", Zone{"zone-a", 1, true});
        zones.emplace("zone-b", Zone{"zone-b", 2, true});
        zones.emplace("zone-c", Zone{"zone-c", 3, true});

        activeZone = "zone-a";
    }

    optional<string> selectZone() const {
        vector<Zone> candidates;

        for (const auto& entry : zones) {
            if (entry.second.healthy) {
                candidates.push_back(entry.second);
            }
        }

        if (candidates.empty()) {
            return nullopt;
        }

        sort(
            candidates.begin(),
            candidates.end(),
            [](const Zone& a, const Zone& b) {
                return a.priority < b.priority;
            }
        );

        return candidates.front().name;
    }

    void updateHealth(
        const string& zoneName,
        string status
    ) {
        auto it = zones.find(zoneName);

        if (it == zones.end()) {
            throw invalid_argument("Unknown zone: " + zoneName);
        }

        transform(
            status.begin(),
            status.end(),
            status.begin(),
            [](unsigned char c) {
                return static_cast<char>(toupper(c));
            }
        );

        if (status != "UP" && status != "DOWN") {
            throw invalid_argument("Status must be UP or DOWN");
        }

        it->second.healthy = (status == "UP");

        optional<string> previousZone = activeZone;

        if (
            !activeZone.has_value() ||
            !zones.at(*activeZone).healthy
        ) {
            activeZone = selectZone();
        }

        if (previousZone != activeZone) {
            string message;

            if (activeZone.has_value()) {
                message =
                    "FAILOVER: " +
                    previousZone.value_or("None") +
                    " -> " + *activeZone;
            } else {
                message =
                    "SERVICE UNAVAILABLE: No healthy zones.";
            }

            events.push_back(message);
            cout << message << '\n';
        }

        cout << "Zone " << zoneName
             << ": " << status
             << " | Active zone: "
             << activeZone.value_or("NONE")
             << '\n';
    }

    void displayStatus() const {
        cout << "\n--- HIGH AVAILABILITY STATUS ---\n";

        for (const auto& entry : zones) {
            const Zone& zone = entry.second;

            cout << zone.name << ": "
                 << (zone.healthy ? "HEALTHY" : "DOWN");

            if (
                activeZone.has_value() &&
                *activeZone == zone.name
            ) {
                cout << " [ACTIVE]";
            }

            cout << '\n';
        }

        cout << "Service availability: "
             << (activeZone.has_value()
                 ? "AVAILABLE"
                 : "UNAVAILABLE")
             << '\n';
    }
};

int main() {
    HighAvailabilityController controller;

    cout << "HIGH AVAILABILITY SIMULATOR\n";
    cout << "Zones: zone-a, zone-b, zone-c\n";
    cout << "Enter events: zone-a DOWN\n";
    cout << "Enter EXIT to stop.\n\n";

    controller.displayStatus();

    string line;

    while (getline(cin, line)) {
        if (line == "EXIT" || line == "exit") {
            break;
        }

        if (line.empty()) {
            continue;
        }

        istringstream input(line);

        string zoneName;
        string status;
        string extra;

        if (
            !(input >> zoneName >> status) ||
            (input >> extra)
        ) {
            cerr << "ERROR: Expected format: ZONE STATUS\n";
            continue;
        }

        try {
            controller.updateHealth(zoneName, status);
        } catch (const exception& error) {
            cerr << "ERROR: " << error.what() << '\n';
        }
    }

    controller.displayStatus();

    return 0;
}
