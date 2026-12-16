#!/usr/bin/env python3
"""
Disaster Recovery Planning and Readiness Evaluator.

Evaluates backup schedules, Recovery Point Objectives (RPO),
Recovery Time Objectives (RTO), retention policies, and recovery strategies.

Usage:
python disaster_recovery.py
"""

from dataclasses import dataclass
from enum import Enum
import json
import sys


class RecoveryStrategy(Enum):
    BACKUP_RESTORE = "backup-restore"
    WARM_STANDBY = "warm-standby"
    HOT_STANDBY = "hot-standby"


@dataclass
class DisasterRecoveryPlan:
    workload: str
    target_rpo: float
    target_rto: float
    backup_interval: float
    replication_lag: float
    restore_time: float
    failover_time: float
    strategy: RecoveryStrategy
    retention_days: int

    def validate(self):
        if not self.workload or len(self.workload) > 100:
            raise ValueError("Workload name must contain 1-100 characters.")

        if any(c in self.workload for c in ("\n", "\r", "\x00")):
            raise ValueError("Invalid workload name.")

        numeric_values = {
            "target_rpo": self.target_rpo,
            "target_rto": self.target_rto,
            "backup_interval": self.backup_interval,
            "replication_lag": self.replication_lag,
            "restore_time": self.restore_time,
            "failover_time": self.failover_time,
        }

        for name, value in numeric_values.items():
            if not isinstance(value, (int, float)) or isinstance(value, bool):
                raise ValueError(f"{name} must be numeric.")

            if value < 0 or value > 525600:
                raise ValueError(f"{name} must be between 0 and 525600 minutes.")

        if self.target_rpo <= 0 or self.target_rto <= 0:
            raise ValueError("Target RPO and RTO must be greater than zero.")

        if self.backup_interval <= 0:
            raise ValueError("Backup interval must be greater than zero.")

        if self.retention_days < 1 or self.retention_days > 3650:
            raise ValueError("Retention must be between 1 and 3650 days.")

        if not isinstance(self.strategy, RecoveryStrategy):
            raise ValueError("Unsupported recovery strategy.")

        if self.strategy != RecoveryStrategy.BACKUP_RESTORE:
            if self.replication_lag <= 0:
                raise ValueError("Standby strategies require positive replication lag.")

    def evaluate(self):
        self.validate()

        if self.strategy == RecoveryStrategy.BACKUP_RESTORE:
            achieved_rpo = self.backup_interval
            achieved_rto = self.restore_time + self.failover_time

        elif self.strategy == RecoveryStrategy.WARM_STANDBY:
            achieved_rpo = self.replication_lag
            achieved_rto = (self.restore_time * 0.25) + self.failover_time

        else:
            achieved_rpo = self.replication_lag
            achieved_rto = self.failover_time

        rpo_pass = achieved_rpo <= self.target_rpo
        rto_pass = achieved_rto <= self.target_rto

        return {
            "workload": self.workload,
            "strategy": self.strategy.value,
            "targets": {
                "rpo_minutes": self.target_rpo,
                "rto_minutes": self.target_rto
            },
            "achieved": {
                "rpo_minutes": round(achieved_rpo, 2),
                "rto_minutes": round(achieved_rto, 2)
            },
            "backup": {
                "interval_minutes": self.backup_interval,
                "retention_days": self.retention_days
            },
            "compliance": {
                "rpo": rpo_pass,
                "rto": rto_pass,
                "overall": rpo_pass and rto_pass
            },
            "recommendations": self.recommendations(
                rpo_pass, rto_pass
            )
        }

    def recommendations(self, rpo_pass, rto_pass):
        suggestions = []

        if not rpo_pass:
            suggestions.append(
                "Reduce backup interval or replication lag."
            )

        if not rto_pass:
            suggestions.append(
                "Reduce restoration or failover duration."
            )

        if self.retention_days < 30:
            suggestions.append(
                "Consider extending backup retention to at least 30 days."
            )

        if self.strategy == RecoveryStrategy.BACKUP_RESTORE:
            suggestions.append(
                "Consider warm or hot standby for faster recovery."
            )

        suggestions.append(
            "Perform periodic backup restoration and disaster recovery tests."
        )

        return suggestions


def main():
    try:
        plan = DisasterRecoveryPlan(
            workload="Production Database",
            target_rpo=15,
            target_rto=60,
            backup_interval=10,
            replication_lag=2,
            restore_time=120,
            failover_time=5,
            strategy=RecoveryStrategy.WARM_STANDBY,
            retention_days=30
        )

        print(json.dumps(plan.evaluate(), indent=4))

    except (ValueError, TypeError) as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
