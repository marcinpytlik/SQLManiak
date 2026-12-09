# Phase 04.5G — MonitoringGap Integration
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit 4196dcc. Migration 0010 adds XeStreamGap and RecordMissingXeCheckpoint, alters writer and transition. Existing migrations immutable.

Synthetic evidence only, not filesystem detection. Record requires exact expected checkpoint and active generation under source transaction applock. XEL_LOST gap StartedUTC equals DetectedUTC as detection marker, not actual start of lost history; extent unknown. Link to old block and captured rowversion; one open link per generation, repeated detection returns same gap, retains original detail. Writer blocks new import and replay under same lock. Explicit transition requires matching gap ID when open; existing no-gap synthetic lifecycle remains supported. Close gap and create new generation atomically, recording recovery login and generation. EndedUTC marks operator transition, not proven continuity or actual resumption; historical gap retained. No same-generation restoration procedure yet, no alert/outbox or real filesystem integration, no actual source writes. No permission grants; direct DML outside procedures not protected. Distinct path strings do not prove disjoint physical files. No forced rollback/concurrent test in this phase.

Run from module root:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5G/Invoke-GapTests.ps1
```
Expect MIGRATION_REPLAY PASS, MG01–09 PASS, SYNTHETIC_FIXTURE_REMOVED PASS, PHASE 04.5G PASS. Installer default 10; previous runners require historical versions. No native SQL or PowerShell execution by authoring assistant. Test fixture retained on failure. No mail sent.

## Acceptance
Migration 10 applied 2026-12-09 22:57:33.6011146 UTC, replay unchanged. 22 parser checks, MG01–09 and cleanup PASS. GapId 3; recovery generation BEC0D493-D6FE-419A-895E-0CC16D519188. No real filesystem integration or concurrent recovery test.
