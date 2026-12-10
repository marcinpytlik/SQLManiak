# Phase 04.5D — File Ordering & Rollover
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit d37da8f. Repository version 0008 unchanged.

Separate session TriggerMonitoringRolloverLabXE, unique RolloverProbe_<run GUID> filename prefix, max_file_size=2 MB, max_rollover_files=4, latency 1 second, startup OFF. Filter by current sqlcmd session_id and marker, capture statement events. Bounded synthetic comment workload, no trigger or business table changes. Stop once three distinct active paths observed (two transitions), maximum 60 rounds of 12 statements. No manual rollover or main-session stop. If engine skips a file between observations, final membership check rejects. Event size/compression/capture behavior may prevent reaching target; failure is diagnostic, not permission to increase workload without review. No guarantee main XE captures zero diagnostic events. Main repository count/cursor checks and sampled runtime address, nonregressing loss counters; no claim continuity.

Compare first observed closed candidate full binary multiset twice while probe running, then after stopping only probe. Freeze stream for wildcard read and exact cross-file resume from maximum first-file offset; compare full multisets against other two files, no ordering based on TVF output row sequence. Observe actual target transition sequence and decode name tokens via PowerShell. RO05/06/09 indicate collected evidence, not universal naming/order guarantee. Completeness remains UNPROVEN. No durable imports. Successful run drops only probe session definition, retains unique XEL files for future missing-file tests. Failure may leave running probe session; inspect before retry; never delete main files. No persistent repository changes or migration.

Run from module root:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5D/Invoke-RolloverTests.ps1
```
Expect RO01–10 PASS, RO_TEST_SESSION_REMOVED PASS and PHASE 04.5D PASS. Preserve RO_RUN, RO_TARGET, RO_SWITCH, RO_ORDER, RO_FILE, RO_RESUME and JSON output. SQL and native parser not executed by authoring assistant. Windows/FCI and retention deletion deferred.

## Correction 04.5D.1
Initial run at 2302a2a: 18 PowerShell parser checks PASS; dynamic CREATE EVENT SESSION failed with 102 near EVENT/TARGET and 319 near WITH, before workload. Missing comma between ADD EVENT clauses corrected. ADD TARGET follows event list without comma. Print generated DDL before execution for diagnostic evidence. Existing-session guard remains; verify no retained probe definition before retry. No change to workload, main XE, repository or files. Runtime retest pending.

## Diagnostic 04.5D.2
At dca2207, generated CREATE EVENT SESSION reached target parameter validation; 25641 explicitly rejects max_file_size=1. Added independent size probe 1–20 MB, CREATE/DROP only (never START), unique filename prefix, guard against existing probe definitions, report metadata and exact errors, abort on unexpected rejection. This establishes accepted CREATE values only, not runtime rollover behavior or universal minimum. No workload, no change to main session, no file deletion, no modification to original rollover runner. Use Invoke-SizeProbe.ps1 and retain all SIZE_PROBE lines; original rollover remains blocked pending selection of tested value and workload review.

## Correction 04.5D.3
Size probe at b187d0a: 1 MB rejected with 25641; every integer 2–20 MB accepted at CREATE, 19/20. Metadata max_file_size uint64 default 1024 MB, max_rollover_files uint32 default 5. Select 2 MB, the smallest tested accepted positive integer; runtime rollover still pending. Keep 60 x 12 workload bound. Permit initial sample with valid EventFileTarget root and no File element before first workload; later absent file remains a failure. No universal minimum or runtime guarantee. No migration or main session changes. Retest original rollover runner.

## Acceptance 2026-12-09
RO01–10 PASS. Run 11D02B6F43C3435EA7F1D54BFFE80770; three files observed at samples 0/11/21, 21 rounds/252 statements, 504 events in 21 blocks (240/240/24 events, 10/10/1 blocks). All NameIndex=0, FILETIME increasing. Min event minus candidate UTC +50/-650/-306 ms; not a timestamp lower bound. First file max offset 1830912, exclusive resume returned 264 events from two other files, exact multiset PASS. Closed candidate stable across reads and stop. Main protection and test session removal PASS. Completeness UNPROVEN. Retain originals for Phase 04.5E.
