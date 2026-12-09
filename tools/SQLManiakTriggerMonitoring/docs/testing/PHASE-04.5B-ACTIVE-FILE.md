# Phase 04.5B — Active File Identification
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit 404a831. Repository version 0008 unchanged.

## Research contract
Observe the running event_file target through sys.dm_xe_session_targets, joined to sys.dm_xe_sessions by address. Three samples one second apart; materialize each target read exactly once, capture raw target XML and execution_count. Require one target and one /EventFileTarget/File/@name attribute; unknown shape fails with raw XML evidence, not a guessed filename. XML shape is a hypothesis to validate on this LAB. Compare path ordinally with independent Linux filesystem snapshots before/after and materialized XEL inventory. Stable path and membership required for this experiment; changed paths are retained as evidence, not automatically treated as corruption. An observed path with no returned events is inconclusive, not proof of missing file. No use of filename order or mtime to select active file.

Reading target DMV can flush buffers. Capture runtime counters immediately before/after each read and file sizes/mtime before/after whole experiment; differences are observations, not causal proof. No deliberate event injection, no target stop/start, no forced rollover. No assertion that a flush must occur. AF07 means evidence collection, not proof of a side effect. Diagnostic create_time only, as demonstrated in 04.5A.2. Address/engine start stable and nondecreasing ticks/loss counters required; runtime continuity always UNCERTAIN. SQL inventory follows target samples; no atomic observation across OS and SQL, no guarantee active path stays current. Repository count comparison and cursor resolution guard actual stream; no writes to persistent repository. Queries can themselves generate captured events. No raw event payload printed, only target XML metadata. No migrations or writer changes. Windows and FCI behavior pending.

## Run
```powershell
pwsh -NoProfile -File ./tests/phase-04.5B/Invoke-ActiveFileTests.ps1
```
Expect AF01–AF08 PASS (AF07_SIDE_EFFECT_EVIDENCE_COLLECTED), AF_RUNTIME_CONTINUITY UNCERTAIN and PHASE 04.5B PASS. Preserve full output including AF_TARGET_XML, AF_ACTIVE, AF_RUNTIME, AF_TARGET_COUNTER, AF_SQL_FILE and filesystem JSON. No native parser or SQL execution by authoring assistant. Active block completeness belongs to Phase 04.5C.

## Acceptance 2026-12-09
AF01–AF08 PASS, 16 PowerShell files parsed. Three target XML samples identified TriggerMonitoringLabXE_0_134413184886840000.xel; truncated=0, Buffers logged=49/50/52, dropped=0; execution_count=49/50/52. Address and engine start stable; create_time varied .677/.680. Active file 6115328 -> 6328320 bytes (+212992, 208 KiB); historical files unchanged. SQL returned 52 blocks/642 events from active file, total 152 blocks/963 events across three files. Growth observed during experiment, causation not isolated. Runtime continuity UNCERTAIN; no durable import.
