# Phase 04.3 — Transactional block writer
Status: PASS on SQL Server 2022 CU28 LAB, commit bd43811. Migration 0007 adds monitoring.ImportXeBlock; no previous migration modified. Default installer target 7. Historical tests version-specific.

## Contract
Caller-owned #XeStage (Phase 04.1), explicit file/offset and expected count, source/generation, expected previous block ID and binary(8) rowversion (both NULL for bootstrap). Procedure owns independent transaction, takes same transaction-owned source applock as registration, resolves cursor, validates CAS and same-file forward offset, inserts block, raw rows, checkpoint in one transaction. Duplicate event payloads retained. Error rolls back and caller must discard outputs. No arbitrary outer transaction. Synthetic-only guard (SourceName BlockWriterLab-* and InstanceName SyntheticOnly) deliberately prevents real stream import. Expected count is caller supplied, not proof of file completeness. Same-file increasing offset is not proof of adjacency. Cross-file advance, physical stream verification, complete-block selection, replay and full importer serialization remain deferred. No mail. No changes to actual stream checkpoint.

## Tests
Run on existing main LAB, no other writer activity. Fixture commits on purpose so real procedure owns transaction. Unique synthetic source, 110 identical events of >48KB, second block, stale ID and stale rowversion, bad count. TX08 deliberately relaxes only local temp table schema to inject NULL payload; real NOT NULL failure 515 occurs after block INSERT; assert no block and unchanged checkpoint. TX09 wrong generation and real-source guard. Verify 2 blocks/111 rows, actual checkpoint absent; remove only identified synthetic fixture on success. Failure leaves fixture for diagnosis; do not rerun blindly if fixture exists. No persistent fault trigger. No actual XEL writer test until safe completeness policy. Tests do not yet cover failure after checkpoint write, concurrent writers, replay, or fresh install v7. SQL/PowerShell execution pending in user LAB.
Run:
```powershell
pwsh -NoProfile -File ./tests/phase-04.3/Invoke-BlockWriterTests.ps1
```
Expected MIGRATION_REPLAY, TX01–TX10, SYNTHETIC_FIXTURE_REMOVED, PHASE 04.3 PASS.

## Acceptance 2026-12-09
TX01–TX10 PASS, 11 PowerShell parsers PASS, migration 0007 applied 21:29:54.9556862 UTC, replay unchanged. Synthetic source 13, block IDs 13/14, 110 identical events each 48030 bytes, second block one event. Error 515 rollback kept checkpoint and two blocks/111 rows. Real stream guard and cleanup PASS. No post-checkpoint failure or concurrency proof.
