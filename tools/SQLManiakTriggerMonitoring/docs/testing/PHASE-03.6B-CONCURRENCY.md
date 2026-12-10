# Phase 03.6B — Concurrency
Status: PASS on SQL Server 2022 CU28 LAB, commit 5a5a666. Phase 03.6A passed on existing and clean SQL Server 2022 CU28 LAB; 16 tables, 3 procedures, 32 trusted FK, 40 trusted CHECK, five migrations and historical regression passed.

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

## Correction 03.6B.1
First run installed 0001–0004 but timed out waiting for the DMV WAITFOR/open_transaction_count readiness predicate. Root cause not established. Replace readiness sampling with explicit READY insert after lock/write in A's transaction; observer reads only test signal with READUNCOMMITTED. RELEASE uses independent tempdb table to avoid conflicting with A's uncommitted READY. Still require real B blocked by A in DMV before release. Increase readiness polling budget and A deadline; print worker output and session diagnostics on timeout. Retest in new isolated project; previous failed project retained. No changes to migrations or application tables.

## Correction 03.6B.2
Second run reached READY but migration B returned 51603 before observer detected blocking. Exact negative applock return code unknown. A now publishes @@SPID in READY; observer uses actual blocking_session_id instead of CONTEXT_INFO filters. On the dedicated isolated instance there is only one competing writer per scenario. For migration only, matching granted X and waiting APPLICATION lock rows on the same resource in sys.dm_tran_locks provide alternative evidence. Keep real blocking requirement and original 10s migration timeout unchanged. Capture diagnostics also on early worker failure. Existing failed projects retained; runtime retest pending.

## Correction 03.6B.3
The 03.6B.2 runner was malformed during source generation: JavaScript string replacement interpreted the regex end anchor followed by a single quote as the special suffix substitution sequence, duplicating the remaining script and truncating the PowerShell string at line 52. This caused a parser error at line 55 before Docker startup. Restore the complete readiness condition and remove the duplicated suffix; preserve the SPID-based observer and original acceptance requirements. Run the PowerShell AST parser preflight before executing. No migration or database changes. Runtime acceptance pending.

## Final acceptance 2026-12-09
PARSER_VALIDATION PASS. INT11: 56 blocked by 59, APPLICATION WAIT, migration 0005 committed, both installer replays PASS. INT09: 56 blocked by 55 LCK_M_X KEY 6:72057594047234048, duplicate 2601. INT10: 56 blocked by 55 LCK_M_X KEY 6:72057594048348160, duplicate 2601, final counts PASS. 32 FK/40 CHECK, final audit PASS. Temporary project removed; prior failed projects also removed by operator. Phase 03 accepted in defined LAB scope (15/15). Concurrent whole-installer upgrades and production permissions remain deferred.
