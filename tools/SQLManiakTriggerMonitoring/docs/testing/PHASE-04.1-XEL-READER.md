# Phase 04.1 — XEL Reader & Staging
Status: PASS on SQL Server 2022 CU28 LAB, commit 88f0cbc. Phase 03 accepted in LAB. No migration 0006, persistent DDL, importer writes, checkpoint changes, session stop/start or trigger changes.

## Contract
Caller-owned #XeStage, local StageId (not event identity or order), full nvarchar(max) payload, datetime2(7) UTC, binary-collated file name and bigint offset. Reader accepts path and optional paired initial file/offset, rejects nonempty staging. One INSERT SELECT from TVF without predicates, TOP or DISTINCT. Block summary groups by file/offset. Materialized output may be filtered for diagnostics, not used as time cursor. File name limited to repository's 260 characters; fail rather than intentionally truncate (ANSI_WARNINGS ON required). No implicit XML conversion or hash dedup. No guarantee that last returned block of active file is complete; no checkpoint advancement. SQLCMD includes are expanded by runner on host. No permanent procedure at this stage; shared SQL fragments will be incorporated into importer later. SQL Server service account must access XEL.

## LAB
Existing running XE session TriggerMonitoringLabXE and file glob /var/opt/mssql/log/TriggerMonitoringLabXE*.xel required. Reader does not start/stop XE, nor generate events. No raw event text printed. Tests compare counts in one materialization, not two readings of moving active file. Repository row count check is a smoke check, not full concurrency-safe proof of no mutation. Run without other importer activity.
```powershell
$tokens=$null; $errors=$null
$null=[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path './tests/phase-04.1/Invoke-XelReaderTests.ps1').Path,[ref]$tokens,[ref]$errors)
if($errors.Count){$errors;throw 'PARSER_VALIDATION FAIL'}
'PARSER_VALIDATION PASS'
pwsh -NoProfile -File ./tests/phase-04.1/Invoke-XelReaderTests.ps1
```
Live: row count, block count and bytes, XML parseability, time predicate after staging, existing XE still running, unchanged repository counts. Synthetic: 61 identical payloads >24 KB in one block, 2 additional rows in other blocks including same offset in other file; byte equality and whole-block selection. Negative: invalid cursor pair and null path rejected. Synthetic test bypasses TVF and does not prove TVF multiplicity itself; live counts describe returned rows. Actual resume cursor, stream generation, missing files, active block completeness and file ordering deferred. No PowerShell parser or SQL execution available to authoring assistant.

Expected: LIVE_XEL_STAGE, BLOCK_AGGREGATION, RAW_XML_PRESERVED, POST_STAGE_FILTER, LIVE_SESSION_UNCHANGED, REPOSITORY_UNCHANGED, MULTIPLICITY_AND_LONG_PAYLOAD, FILE_OFFSET_NAMESPACE, WHOLE_BLOCK_SELECTION, INVALID_CURSOR_REJECTED, INVALID_PATH_REJECTED and PHASE 04.1 — PASS.

## Acceptance 2026-12-09
All 13 markers PASS. Live 790 events, 133 blocks, 73 multi-event blocks, max 110 events/block (offset 1212416, 829114 bytes), largest payload 44346 bytes. Synthetic 63 events/3 blocks, payload 24090 bytes, whole-block selection PASS. Session and repository counts unchanged. Invalid cursor 51902, null path 51901. Hypothetical one-event-per-block loss 657/790 (83.16%).
