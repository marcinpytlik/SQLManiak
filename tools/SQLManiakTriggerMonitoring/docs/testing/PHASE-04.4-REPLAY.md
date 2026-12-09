# Phase 04.4 — Idempotency & Replay
Status: PASS on SQL Server 2022 CU28 LAB, commit 2b961fb. Migration 0008 alters writer, preserves migrations 0001–0007. Default installer target 8. No new tables.
 
## Contract
Same synthetic-only scope and source transaction lock as Phase 04.3. Existing block lookup by source/generation/file/offset precedes CAS for new writes. Replay requires current checkpoint covering existing block (same file, offset >= replay offset), matching expected count, stored count and raw count, and exact multiset equality (timestamp, binary event name and length, binary full payload and length, multiplicity). Two-way EXCEPT over grouped rows, no hash-only equality. No persistent DML on exact replay. Changed count 52211, changed content 52212, existing block not covered 52210. New blocks retain original CAS, same-file forward guard and atomic write. No automatic repair. Output parameters after error unusable. Optional new outputs preserve old positional signature: ImportDisposition IMPORTED/ALREADY_IMPORTED, CurrentCheckpointBlockId. NewBlockId identifies requested block, NewCheckpointVersion identifies current checkpoint, not necessarily requested block after historical replay; use CurrentCheckpointBlockId with it. Caller must not assume historical block is current cursor. Existing callers not requesting new outputs must not use returned block ID as cursor after a replay. Full binary grouping of large payloads potentially expensive; performance deferred.
 
## Tests
Main LAB, no concurrent writers. 111 events (110 identical >48KB, one distinct), replay original bootstrap, reorder, same total/different multiplicity, payload change beyond 4000 chars, count difference, 100ns timestamp change, case-only event name change. Advance second block, replay old block, verify current cursor unchanged, new stale block rejects, 2 blocks/112 raw events, cleanup scoped fixture. RP09 simulates retry after commit by discarding acknowledgement logically, does not disconnect network. No production stream writes. Failure retains fixture; inspect before retry. Actual ambiguous commit/network, concurrency, file loss and performance pending. SQL and native parser not run by authoring assistant.
```powershell
pwsh -NoProfile -File ./tests/phase-04.4/Invoke-ReplayTests.ps1
```
Expected RP01–RP10, equal-count multiplicity conflict, NEW_BLOCK_CAS_UNCHANGED, MIGRATION_REPLAY, SYNTHETIC_FIXTURE_REMOVED, PHASE 04.4 PASS.

## Acceptance 2026-12-09
RP01–RP10 and all supplementary markers PASS; 12 PowerShell scripts parsed. Migration 0008 applied 21:39:00.7562342 UTC; replay unchanged. Synthetic source 14, replayed block 16, current checkpoint block 17; 2 blocks/112 events before fixture removal. Exact multiset, equal-count changed multiplicity, payload, timestamp and name conflicts rejected. New-block CAS and real cursor protection PASS. RP09 logical retry only, no network disconnect.
