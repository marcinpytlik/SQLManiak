# Phase 03.6B — Concurrency
Status: implemented, runtime acceptance pending. Phase 03.6A passed on existing and clean SQL Server 2022 CU28 LAB; 16 tables, 3 procedures, 32 trusted FK, 40 trusted CHECK, five migrations and historical regression passed.

Run from module directory:
```powershell
pwsh -NoProfile -File ./tests/phase-03.6B/Invoke-ConcurrencyTests.ps1
```

The runner creates a new GUID-suffixed Compose project using the already tested clean compose definition. No host port, no shared main volume. Requires TRIGGER_LAB_PASSWORD, sufficient RAM/disk. No mail or real trigger changes on existing LAB. On success removes only its own project; failure retains it for diagnostics.

## Scenarios
- INT11: install through version 4, session A takes the same transaction-owned migration applock, B runs the actual pending migration 0005. Observer must see B blocked by A (DMV session IDs, wait type and resource) before release. Validate ledger 1–5, replay 0005, run two common installer jobs at version 5, verify ledger unchanged. This tests actual DDL under competing applock, not two whole installers upgrading simultaneously; whole-installer upgrade races and timeout/retry remain future coverage.
- INT09: A inserts open incident but holds transaction, B attempts duplicate. Observer verifies blocking, then allows A commit; B must return 2601 or 2627, exactly one incident.
- INT10: A inserts alert and outbox atomically, B attempts same logical decision. Same barrier; verify one alert and one pending outbox.
- Final schema audit and consistency checks, history preserved. Synthetic committed rows are confined to disposable database. Read-uncommitted hint applies solely to the test coordination signal in tempdb, not monitoring observations.
- Bounded waits, worker exit codes and explicit PASS markers required. No fixed sleep used as proof of concurrency. No production writer, mail, state machine or importer is tested. Test code has not been executed by authoring assistant.

Expected order: INT11_MIGRATION_CONCURRENCY PASS, INT09_CONCURRENT_INCIDENT PASS, INT10_CONCURRENT_ALERT PASS, CONCURRENCY_PROJECT_REMOVED PASS, PHASE 03.6B PASS. All three require actual BLOCKING_EVIDENCE.
