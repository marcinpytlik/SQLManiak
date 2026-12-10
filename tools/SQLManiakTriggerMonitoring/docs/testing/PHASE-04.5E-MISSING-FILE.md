# Phase 04.5E — Missing Checkpoint File Detection
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit 388134a. Repository version 0008 unchanged.

## Research contract
Use the exact three retained files from accepted Phase 04.5D run 11D02B6F43C3435EA7F1D54BFFE80770. Copy to a unique MissingFileProbe_<GUID> subdirectory under log; compare SHA256 originals and copies before/after. No main files or originals moved/deleted. Requires GNU cp/mv/find/sha256sum and writable directory in Linux container. No new XE session, no workload. Retain all copies and directory on success/failure for evidence. A failed restoration requires manual inspection of printed directory and held subdirectory, not blind deletion.

Baseline resume at first file offset 1830912 must return 264 events: 240 and 24 from subsequent two copied files. Move only first copy to held/ (outside nonrecursive wildcard), confirm exact remaining membership, then invoke reader in research-only bypass to observe error/empty/returned rows. All are valid observations; unexpected SQL batch failure aborts. Do not equate any reader error with missing file without independent inventory. Restore copy in finally, repeat baseline and verify hashes. Baseline verifies membership and counts, not full cross-file multiset equivalence (already researched in 04.5D). SQLCMD variables originate solely from internally generated directory and fixed scenario strings.

Fail-closed policy prototype in PowerShell compares exact case-sensitive checkpoint basename with verified inventory of this one directory. Missing file means BLOCKED_MISSING_CHECKPOINT_FILE, no call to reader/writer in guarded branch, no automatic reset or new generation. PRESENT_OBSERVED is not authorization to import: file existence may change after sample; permissions, file replacement, offset validity, other missing files and inventory failures require later handling. This is a LAB policy demonstration, not production importer integration. Raw reader probe intentionally bypasses guard for research. Repository counts and main cursor checked in each SQL invocation, no persistent changes. No real MonitoringGap insertion or new migration; lifecycle and gap integration in 04.5F/G. No proof of event loss or its extent from missing checkpoint alone.

## Run
From module root:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5E/Invoke-MissingFileTests.ps1
```
Expect MF01–08 PASS and PHASE 04.5E PASS. Preserve MF_COPY_DIRECTORY, MF_READER_RESULT, MF_RAW_MISSING_RESULT, MF_GUARD_DECISION and MF_EVIDENCE_RETAINED. No native parser or SQL execution by authoring assistant.

## Acceptance 2026-12-09
20 parser checks PASS; MF01–08 PASS. Baseline/restored 264 events from two files (240/24); missing first copy returned SQL 25717, OS error 2, zero staged rows. Guard BLOCKED_MISSING_CHECKPOINT_FILE; hashes unchanged; main repository read-only. Evidence directory /var/opt/mssql/log/MissingFileProbe_829426677b454c32979022ac3faf0061. No durable gap or actual import.
