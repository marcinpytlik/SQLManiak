# Phase 07 + 08 — Production Readiness
One combined stage; LAB implementation and external deployment gates explicitly separate. Migration 0014 adds CheckHealth, vOperationalHealth and read-only ReadXeEvidence. Stale observation threshold three configured polling intervals; deduplicated gap + outbox alert; closes on fresh observation. Fresh UNKNOWN/MISSING is not healthy metadata (view reports that separately). Gap start is last observed timestamp, not proven failure time. Health check is callable manually, not an external watchdog or scheduled health job. XE evidence reads registered file pattern, materializes before TOP, returns event metadata only; no live checkpoint writes, no classifier, no continuity proof. Full XEL scan can be expensive; manual LAB diagnostics only. No production guards removed; old migrations still require LAB marker. No production installation claimed.

Run from existing accepted Phase06 LAB:
```powershell
pwsh -NoProfile -File ./tests/phase-07-08/Invoke-ReadinessTests.ps1
```
Requires preserved trigger 9/incident 8/alert 13 and MailItemId 1 evidence, disabled jobs and dispatch. Tests rollback ENABLE, simulated stale observation and gap dedup/recovery, actual XEL read and no checkpoint mutation, enables demo trigger and disables only its monitoring registration. Keeps all history, including pending technical/recovery alerts; do NOT enable dispatch until reviewed. CheckHealth may create gaps for other stale enabled LAB triggers. No restart or real FCI executed by this runner. Failure retains evidence; do not blindly rerun after final cleanup. No runtime execution by authoring assistant.

## Required gates before production
- Implement explicit non-LAB installer and runtime scope (not by creating a fake LAB database), stable FCI virtual instance identity, secure job ownership and permissions including target VIEW DEFINITION and msdb mail profile; no blanket sysadmin grants.
- XE ingestion orchestration, bounded reads, rollover/gap detection, conservative event correlation and state integration. Until then warning remains CONTINUITY_UNCERTAIN; cannot guarantee every disable episode or continuous 60-minute duration.
- Deploy external watchdog on independent host for Agent/instance/network outages; SQL-only health view cannot report while instance is unavailable. Schedule health checks separately, test missed schedules and restart.
- Windows FCI pilot: shared persistent repository/msdb/XEL path accessible by SQL service on both nodes, startup XE session, stable virtual server identity; planned failover under approved change window, verify job ownership, polling resumes, queue reconciliation, no duplicate mail, no lost evidence silently accepted. Test unplanned restart only in pilot. No failover claim from Linux Docker.
- Validate least privilege, retention, recovery of repository and msdb together, SMTP TLS/approved recipients, ambiguity handling, representative workload overhead and rollback. Phase09 runbook will describe these open gates, not certify readiness.

## Acceptance — 2026-12-09 UTC
Commit 206d171, schema 0014 applied 23:58:06.8946557, replay PASS. PR01–04 PASS; obs 26 DISABLED/MATCH incident 8 after rollback, 27 DISABLED after health recovery, XE RUNNING with actual XEL metadata, obs 28 ENABLED/MATCH at 23:58:10.3072094 with one recovery alert queued. Demo registration disabled; pending alerts retained. PHASE 07-08 LAB PASS - PRODUCTION GATES OPEN. No additional runtime test or production acceptance.
