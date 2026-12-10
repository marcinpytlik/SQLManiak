# Phase 05 — Trigger State Machine
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit 3614683. Migration 0012 adds monitoring.PollTrigger; no new tables. Local dedicated SQL 2022 LAB, target database TriggerMonitoringLab only.

PollTrigger uses existing ValidateTrigger, independent READ COMMITTED metadata read, shared registration session applock (global serialization in LAB), then atomic observation, incident, state and alert/outbox write. Known observation metadata comes from matching registered generation. No XE continuity claim: every disabled incident is UNCERTAIN. Threshold default 60 minutes from first observed disabled; warning CONTINUITY_UNCERTAIN says currently disabled and elapsed between observations, not continuously disabled. One threshold alert per incident. Unknown retains same-generation incident; missing closes as REMOVED (not enabled), explicit re-registration closes old generation as REPLACED if still open. Enabled closes incident and queues recovery only if threshold alert existed and recovery enabled. Technical MONITORING_GAP once per unresolved unknown/missing episode, closes on known state; actual gap start unknown. Clock reversal rejects poll. No mail dispatch, no live XE classification, no heartbeat/scheduler gap detection, no production permission grants. Direct DML bypasses cooperative lock; dedicated LAB only. Failure after metadata read does not persist partial transaction. Observation is a snapshot, not claim of state at commit.

Single functional runner: real dedicated trigger enable/disable/drop/recreate; age only test opening observation/incident to 59 and 61 minutes (not exact 60-second boundary, no clock manipulation); dedup, recovery, new incident, missing and changed identity, outbox. Test fixture removed on success, retained on failure. No mail. Historical runner versions remain fixed.
```powershell
pwsh -NoProfile -File ./tests/phase-05/Invoke-StateMachineTests.ps1
```
Expect MIGRATION_REPLAY PASS, SM01–08 PASS, PHASE05_FIXTURE_REMOVED PASS, PHASE 05 PASS. No native execution by authoring assistant. Next Phase 06 schedules polling and dispatch; production readiness remains separate.

## Acceptance
Migration 12 applied 2026-12-09 23:22:51.3605697 UTC; replay unchanged. SM01–08 PASS, trigger 8, incident 6 and 7, observations 10–22, one threshold warning, one recovery, one technical alert, cleanup PASS. Continuity remains uncertain.
