# Phase 04.5G — MonitoringGap Integration
Status: implemented, runtime acceptance pending. Migration 0010 adds XeStreamGap and RecordMissingXeCheckpoint, alters writer and transition. Existing migrations immutable.

Synthetic evidence only, not filesystem detection. Record requires exact expected checkpoint and active generation under source transaction applock. XEL_LOST gap StartedUTC equals DetectedUTC as detection marker, not actual start of lost history; extent unknown. Link to old block and captured rowversion; one open link per generation, repeated detection returns same gap, retains original detail. Writer blocks new import and replay under same lock. Explicit transition requires matching gap ID when open; existing no-gap synthetic lifecycle remains supported. Close gap and create new generation atomically, recording recovery login and generation. EndedUTC marks operator transition, not proven continuity or actual resumption; historical gap retained. No same-generation restoration procedure yet, no alert/outbox or real filesystem integration, no actual source writes. No permission grants; direct DML outside procedures not protected. Distinct path strings do not prove disjoint physical files. No forced rollback/concurrent test in this phase.

Run from module root:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5G/Invoke-GapTests.ps1
```
Expect MIGRATION_REPLAY PASS, MG01–09 PASS, SYNTHETIC_FIXTURE_REMOVED PASS, PHASE 04.5G PASS. Installer default 10; previous runners require historical versions. No native SQL or PowerShell execution by authoring assistant. Test fixture retained on failure. No mail sent.
