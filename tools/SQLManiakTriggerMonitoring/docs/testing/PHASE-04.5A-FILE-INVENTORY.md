# Phase 04.5A — XEL File Inventory & Naming
Status: implemented, runtime acceptance pending. Repository version remains 0008. Research only; no migration, no actual importer writes, no session stop/start, no file deletion or rollover forcing.

## Experiment
Compare independent filesystem observations (GNU find inside existing Linux container: full path, bytes, mtime epoch) before and after a materialized SQL TVF read. SQL reports configured stream, XE session startup flag/runtime create_time, event_file target fields, and per-file blocks/events/min-max offset/min-max event UTC/payload bytes. Payload bytes are decoded nvarchar bytes, not on-disk XEL size. No raw event payload output. No persistent writes. Repository row counts and same XE runtime create_time checked, not proof of no other changes. Existing registered Phase03Lab and no checkpoint required.

Name parser recognizes only observed LAB convention TriggerMonitoringLabXE_<decimal>_<decimal>.xel. Converts second numeric token with DateTime.FromFileTimeUtc as a candidate UTC, not verified creation time or guaranteed sequence. First numeric token is retained without claiming rollover semantics. Reject unrecognized format rather than guess. Do not infer file ordering, active file, continuity, gaps or completeness from filename, mtime, event times or sizes. Sort report by candidate value for inspection only. No path normalization/case folding; ordinal comparison for Linux. Windows/FCI inventory needs separate validation.

Membership differences across snapshots are inconclusive; runner prints evidence then fails acceptance (retry without deleting files). Growth/mtime change is permitted and reported. Files physically present but without returned events are reported explicitly; may be empty/header-only or other conditions, not automatically corrupt. PASS means inventory reconciled in observed stable sample, not proof that all physical events were read or that no rollover occurred between samples. INV07 is informational. Actual active target identification is Phase 04.5B.

## Run
From module directory, existing main container running, no other importer or maintenance activity:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5A/Invoke-FileInventoryTests.ps1
```
Check syntax of .ps1 and .psm1 before execution. Expected INV01–06 PASS, INV_SQL_READ_ONLY PASS, INV07 count and PHASE 04.5A PASS. Preserve output including INV_CONFIG, INV_SESSION, INV_TARGET_FIELD, INV_FILE, INV_TOTAL and JSON reconciliation report. No files written on host. No SQL or native PowerShell parser executed by authoring assistant.

## Correction 04.5A.1
First run: 3 physical files, 142 blocks, 891 events, 8377960 decoded payload bytes. SQL read completed but 52306 failed before filesystem AFTER sample. Original create_time was copied to datetime; a precision mismatch is suspected, not established. Capture native DMV name/address/create_time in two SELECT INTO snapshots, compare exact native values in both directions and require one row each. Print actual type/scale/precision and legacy datetime conversion equality, plus both runtime samples. If identity differs, still fail. No changes to session, migrations, files or PowerShell. Equal snapshots are evidence of observed identity only, not proof of uninterrupted operation between samples. Retest pending.

## Diagnostic 04.5A.2
Retest at 8f32496: native datetime, scale 3, precision 23; legacy conversion ExactMatch=1. Same runtime address 0x0000001011358041, reported create_time .673 before and .677 after. 143 blocks/897 events/8451588 decoded bytes. Conversion hypothesis not supported. Strict inventory test remains unchanged and blocked. Added 02-runtime-probe.sql: 40 independent samples at 250 ms intervals of session address, native create_time, engine start, monotonic ms_ticks and counters. No session changes. Collect complete output; RUNTIME_PROBE_COLLECTED indicates sample collection only, not phase acceptance. Do not introduce tolerance or infer restart/continuity without further evidence. Address can be reused. Future inventory acceptance may separate inventory consistency from runtime confidence explicitly.
