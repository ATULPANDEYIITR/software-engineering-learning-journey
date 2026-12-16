#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

enum class RecoveryStrategy {
    BACKUP_RESTORE,
    WARM_STANDBY,
    HOT_STANDBY
};

struct DisasterRecoveryPlan {
    string workload;

    double targetRPO;
    double targetRTO;

    double backupInterval;
    double replicationLag;
    double restoreTime;
    double failoverTime;

    RecoveryStrategy strategy;
    int retentionDays;
};

struct RecoveryResult {
    double achievedRPO;
    double achievedRTO;

    bool rpoPass;
    bool rtoPass;
    bool overallPass;

    vector<string> recommendations;
};

string strategyName(RecoveryStrategy strategy) {
    switch (strategy) {
        case RecoveryStrategy::BACKUP_RESTORE:
            return "backup-restore";

        case RecoveryStrategy::WARM_STANDBY:
            return "warm-standby";

        case RecoveryStrategy::HOT_STANDBY:
            return "hot-standby";
    }

    throw invalid_argument("Unsupported recovery strategy.");
}

void validate(const DisasterRecoveryPlan& plan) {
    if (plan.workload.empty() || plan.workload.size() > 100) {
        throw invalid_argument("Invalid workload name.");
    }

    if (plan.workload.find_first_of("\n\r\t") != string::npos ||
        plan.workload.find('\0') != string::npos) {
        throw invalid_argument("Invalid workload characters.");
    }

    vector<double> values = {
        plan.targetRPO,
        plan.targetRTO,
        plan.backupInterval,
        plan.replicationLag,
        plan.restoreTime,
        plan.failoverTime
    };

    for (double value : values) {
        if (!isfinite(value) || value < 0 || value > 525600) {
            throw invalid_argument("Invalid time value.");
        }
    }

    if (plan.targetRPO <= 0 || plan.targetRTO <= 0) {
        throw invalid_argument("RPO and RTO targets must be positive.");
    }

    if (plan.backupInterval <= 0) {
        throw invalid_argument("Backup interval must be positive.");
    }

    if (plan.retentionDays < 1 || plan.retentionDays > 3650) {
        throw invalid_argument("Retention must be between 1 and 3650 days.");
    }

    if (
        plan.strategy != RecoveryStrategy::BACKUP_RESTORE &&
        plan.strategy != RecoveryStrategy::WARM_STANDBY &&
        plan.strategy != RecoveryStrategy::HOT_STANDBY
    ) {
        throw invalid_argument("Unsupported recovery strategy.");
    }

    if (
        plan.strategy != RecoveryStrategy::BACKUP_RESTORE &&
        plan.replicationLag <= 0
    ) {
        throw invalid_argument("Standby strategies require positive replication lag.");
    }
}

RecoveryResult evaluate(const DisasterRecoveryPlan& plan) {
    validate(plan);

    RecoveryResult result{};

    switch (plan.strategy) {
        case RecoveryStrategy::BACKUP_RESTORE:
            result.achievedRPO = plan.backupInterval;
            result.achievedRTO = plan.restoreTime + plan.failoverTime;
            break;

        case RecoveryStrategy::WARM_STANDBY:
            result.achievedRPO = plan.replicationLag;
            result.achievedRTO = plan.restoreTime * 0.25 + plan.failoverTime;
            break;

        case RecoveryStrategy::HOT_STANDBY:
            result.achievedRPO = plan.replicationLag;
            result.achievedRTO = plan.failoverTime;
            break;
    }

    result.rpoPass = result.achievedRPO <= plan.targetRPO;
    result.rtoPass = result.achievedRTO <= plan.targetRTO;
    result.overallPass = result.rpoPass && result.rtoPass;

    if (!result.rpoPass) {
        result.recommendations.push_back(
            "Reduce backup interval or replication lag."
        );
    }

    if (!result.rtoPass) {
        result.recommendations.push_back(
            "Reduce restoration or failover duration."
        );
    }

    if (plan.retentionDays < 30) {
        result.recommendations.push_back(
            "Consider extending backup retention to at least 30 days."
        );
    }

    if (plan.strategy == RecoveryStrategy::BACKUP_RESTORE) {
        result.recommendations.push_back(
            "Consider warm or hot standby for faster recovery."
        );
    }

    result.recommendations.push_back(
        "Perform periodic backup restoration and disaster recovery tests."
    );

    return result;
}

void printResult(
    const DisasterRecoveryPlan& plan,
    const RecoveryResult& result
) {
    cout << fixed << setprecision(2);

    cout << "{\n";
    cout << "  \"workload\": \"" << plan.workload << "\",\n";
    cout << "  \"strategy\": \"" << strategyName(plan.strategy) << "\",\n";

    cout << "  \"targets\": {\n";
    cout << "    \"rpo_minutes\": " << plan.targetRPO << ",\n";
    cout << "    \"rto_minutes\": " << plan.targetRTO << "\n";
    cout << "  },\n";

    cout << "  \"achieved\": {\n";
    cout << "    \"rpo_minutes\": " << result.achievedRPO << ",\n";
    cout << "    \"rto_minutes\": " << result.achievedRTO << "\n";
    cout << "  },\n";

    cout << "  \"backup\": {\n";
    cout << "    \"interval_minutes\": " << plan.backupInterval << ",\n";
    cout << "    \"retention_days\": " << plan.retentionDays << "\n";
    cout << "  },\n";

    cout << "  \"compliance\": {\n";
    cout << "    \"rpo\": " << (result.rpoPass ? "true" : "false") << ",\n";
    cout << "    \"rto\": " << (result.rtoPass ? "true" : "false") << ",\n";
    cout << "    \"overall\": " << (result.overallPass ? "true" : "false") << "\n";
    cout << "  },\n";

    cout << "  \"recommendations\": [\n";

    for (size_t i = 0; i < result.recommendations.size(); ++i) {
        cout << "    \"" << result.recommendations[i] << "\"";

        if (i + 1 < result.recommendations.size()) {
            cout << ",";
        }

        cout << "\n";
    }

    cout << "  ]\n";
    cout << "}\n";
}

int main() {
    try {
        DisasterRecoveryPlan plan{
            "Production Database",
            15,
            60,
            10,
            2,
            120,
            5,
            RecoveryStrategy::WARM_STANDBY,
            30
        };

        RecoveryResult result = evaluate(plan);

        printResult(plan, result);

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
