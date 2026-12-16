"use strict";

/*
 * Disaster Recovery Planning and Readiness Evaluator.
 * Compatible with Node.js.
 */

const RecoveryStrategy = Object.freeze({
    BACKUP_RESTORE: "backup-restore",
    WARM_STANDBY: "warm-standby",
    HOT_STANDBY: "hot-standby"
});

class DisasterRecoveryPlan {
    constructor({
        workload,
        targetRPO,
        targetRTO,
        backupInterval,
        replicationLag,
        restoreTime,
        failoverTime,
        strategy,
        retentionDays
    }) {
        this.workload = workload;
        this.targetRPO = targetRPO;
        this.targetRTO = targetRTO;
        this.backupInterval = backupInterval;
        this.replicationLag = replicationLag;
        this.restoreTime = restoreTime;
        this.failoverTime = failoverTime;
        this.strategy = strategy;
        this.retentionDays = retentionDays;
    }

    validate() {
        if (
            typeof this.workload !== "string" ||
            this.workload.trim().length === 0 ||
            this.workload.length > 100 ||
            /[\x00-\x1F\x7F]/.test(this.workload)
        ) {
            throw new Error("Invalid workload name.");
        }

        const values = {
            targetRPO: this.targetRPO,
            targetRTO: this.targetRTO,
            backupInterval: this.backupInterval,
            replicationLag: this.replicationLag,
            restoreTime: this.restoreTime,
            failoverTime: this.failoverTime
        };

        for (const [name, value] of Object.entries(values)) {
            if (
                typeof value !== "number" ||
                !Number.isFinite(value) ||
                value < 0 ||
                value > 525600
            ) {
                throw new Error(`Invalid ${name}.`);
            }
        }

        if (this.targetRPO <= 0 || this.targetRTO <= 0) {
            throw new Error("RPO and RTO targets must be positive.");
        }

        if (this.backupInterval <= 0) {
            throw new Error("Backup interval must be positive.");
        }

        if (
            !Number.isInteger(this.retentionDays) ||
            this.retentionDays < 1 ||
            this.retentionDays > 3650
        ) {
            throw new Error("Retention must be between 1 and 3650 days.");
        }

        if (!Object.values(RecoveryStrategy).includes(this.strategy)) {
            throw new Error("Unsupported recovery strategy.");
        }

        if (
            this.strategy !== RecoveryStrategy.BACKUP_RESTORE &&
            this.replicationLag <= 0
        ) {
            throw new Error("Standby strategies require positive replication lag.");
        }
    }

    evaluate() {
        this.validate();

        let achievedRPO;
        let achievedRTO;

        switch (this.strategy) {
            case RecoveryStrategy.BACKUP_RESTORE:
                achievedRPO = this.backupInterval;
                achievedRTO = this.restoreTime + this.failoverTime;
                break;

            case RecoveryStrategy.WARM_STANDBY:
                achievedRPO = this.replicationLag;
                achievedRTO = (this.restoreTime * 0.25) + this.failoverTime;
                break;

            case RecoveryStrategy.HOT_STANDBY:
                achievedRPO = this.replicationLag;
                achievedRTO = this.failoverTime;
                break;
        }

        const rpoPass = achievedRPO <= this.targetRPO;
        const rtoPass = achievedRTO <= this.targetRTO;

        const recommendations = [];

        if (!rpoPass) {
            recommendations.push(
                "Reduce backup interval or replication lag."
            );
        }

        if (!rtoPass) {
            recommendations.push(
                "Reduce restoration or failover duration."
            );
        }

        if (this.retentionDays < 30) {
            recommendations.push(
                "Consider extending backup retention to at least 30 days."
            );
        }

        if (this.strategy === RecoveryStrategy.BACKUP_RESTORE) {
            recommendations.push(
                "Consider warm or hot standby for faster recovery."
            );
        }

        recommendations.push(
            "Perform periodic backup restoration and disaster recovery tests."
        );

        return {
            workload: this.workload,
            strategy: this.strategy,
            targets: {
                rpo_minutes: this.targetRPO,
                rto_minutes: this.targetRTO
            },
            achieved: {
                rpo_minutes: achievedRPO,
                rto_minutes: achievedRTO
            },
            backup: {
                interval_minutes: this.backupInterval,
                retention_days: this.retentionDays
            },
            compliance: {
                rpo: rpoPass,
                rto: rtoPass,
                overall: rpoPass && rtoPass
            },
            recommendations
        };
    }
}

function main() {
    try {
        const plan = new DisasterRecoveryPlan({
            workload: "Production Database",
            targetRPO: 15,
            targetRTO: 60,
            backupInterval: 10,
            replicationLag: 2,
            restoreTime: 120,
            failoverTime: 5,
            strategy: RecoveryStrategy.WARM_STANDBY,
            retentionDays: 30
        });

        console.log(JSON.stringify(plan.evaluate(), null, 4));

    } catch (error) {
        console.error("Error:", error.message);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = {
    DisasterRecoveryPlan,
    RecoveryStrategy
};
