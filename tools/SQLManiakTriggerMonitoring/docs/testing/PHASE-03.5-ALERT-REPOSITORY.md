# Phase 03.5 — Alert Outbox & Monitoring Health
Status: implementation pending LAB acceptance. Prerequisite migration 0004 accepted 2026-12-09 20:33:07.3431925 UTC, all ten result markers PASS.

## Model
- MonitoringRun: per source and component, heartbeat, lifecycle and counters. RUNNING has no end; terminal status requires end. Started and heartbeat defaults intended for normal use; writer should supply same captured UTC for both. Counters reflect actual committed work, not attempted work.
- MonitoringGap: source/optional trigger and detecting run, interval, cause. End may precede detection for retrospectively discovered gaps. Unknown actual start must be conservatively estimated and described. No automatic gap merging/closing in DDL.
- MonitoringError: source/optional run/trigger, stage, number, message. Error logging after rollback in separate transaction; unavailable repository requires external telemetry.
- AlertHistory: immutable-by-contract logical decision and message snapshot. Three mutually exclusive target types (incident, gap, error), composite FKs for source ownership. Unique incident/type, gap/type, error/type. Health alert types are separate from trigger alerts. No threshold evaluation here.
- AlertOutbox: one row per alert, status/attempt count/due time/lease token/lease expiry/mail item/enqueue time/error/rowversion. Dispatch status lives here rather than duplicated in history. Recipient/profile resolution and snapshot policy deferred to Phase 06; no credentials here.

## Dispatch lifecycle (future writer)
PENDING -> LEASED -> ENQUEUED -> MAIL_SENT or MAIL_FAILED. RETRY only when non-enqueue is established; ambiguous result must be reconciled, not automatically resent. Expired LEASED is not proof of non-enqueue. DEAD_LETTER requires operator attention. MAIL_SENT means Database Mail reports sent, not recipient delivery. MailItemId is nullable and local to msdb; restore/instance identity reconciliation remains required. DDL validates row shape, not allowed transitions, lease ownership, monotonic attempts or retry limits. Claim via atomic compare-and-swap/locking, check token/rowversion on completion. Decision + outbox must be committed together; FK alone cannot require child existence. Future writer must validate threshold and continuity/incident closure, and coalesce/throttle repeated health errors. No mail dispatch, Agent job or watchdog in this migration.

## LAB
Run existing dedicated container, TRIGGER_LAB_PASSWORD set:
```powershell
pwsh -NoProfile -File ./tests/phase-03.5/Invoke-AlertRepositoryTests.ps1
```
Runner applies and replays 0005 and compares prior ledger. Synthetic tests exercise run/gap/error integrity, deduplication, source ownership, outbox shape, simulated retry/enqueue/mail-sent and ambiguous results, savepoint rollback and cleanup. No real mail item or SMTP call. Tests do not establish true exactly-once delivery, concurrent claim behavior, real retry or health detection. All test rows rolled back; identity/rowversion gaps expected. Do not rerun previous phase installers after 0005. No runtime execution by authoring assistant. Phase 03.6 verifies integrated repository; Phase 05/06 implement decisions and dispatch.
