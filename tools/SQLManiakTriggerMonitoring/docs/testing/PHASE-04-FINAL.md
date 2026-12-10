# Phase 04.6–04.9 — Importer Finalization & Acceptance
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit c4121b5. Schema 0011 unchanged. Scope reduced by agreement to one runner and one acceptance gate; Phase 04.5 evidence retained, no repeat clean install or real XEL test.

Two independent sqlcmd workers rendezvous on a dedicated tempdb table and submit the same bootstrap block; require distinct SPIDs, one IMPORTED, one ALREADY_IMPORTED, same block and rowversion, one stored event. This demonstrates concurrent invocation outcome, not observed lock wait or all possible races. Inject NULL raw payload in next planned block (100 events, second file); expect error 515, old cursor unchanged and no partial block. Repair local stage, import ten blocks of 100 synthetic events, report writer-only elapsed microseconds, events/sec and payload size. No performance threshold or production sizing inference. Final 11 blocks/1001 events, checkpoint at last planned block, main cursor unchanged, scoped cleanup and consistency/ledger audit. No SQL or native parser execution by authoring assistant.

Run from module root:
```powershell
pwsh -NoProfile -File ./tests/phase-04-final/Invoke-ImporterFinalTests.ps1
```
Expect FINAL_CONCURRENCY, FINAL_ROLLBACK, FINAL_RESUME, FINAL_BENCHMARK, FINAL_INTEGRITY, FINAL_FIXTURE_REMOVED and PHASE 04.6-04.9 PASS. On failure retain fixture/barrier for inspection. No new container, no actual file modification, no main stream import.

Acceptance is for repository writer and frozen fixture LAB only; live ingestion orchestration, safe dynamic plan extension, active-file completeness, filesystem gap integration, broader race/timeout tests, crash/restart injection, Windows/FCI and representative load are deferred production readiness items, not silently passed. Phase 05 may proceed with conservative metadata observation and uncertainty; actual live XE ingestion is not yet enabled. No mail.

## Acceptance
Source 19, generation F995BA70-6CFD-4740-ABA6-550F40A25224. Workers 54 ALREADY_IMPORTED and 56 IMPORTED, block 65, rowversion 0x000000000000088B. Rollback, resume, integrity, cleanup PASS. 1000 events/10 blocks, 2078 bytes/event, 185564 microseconds, 5388.98 events/sec (writer only). Phase 04 limited LAB accepted; live ingestion remains deferred.
