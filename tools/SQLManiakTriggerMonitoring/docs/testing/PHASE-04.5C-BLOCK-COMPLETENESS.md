# Phase 04.5C — Active Block Completeness
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit e82904b. Repository version 0008 unchanged.

## Research design
Four target observations bracket three exact-path materializations of the active file, with six-second waits between first/second and second/third reads. No predicate pushed into TVF. No deliberate workload, no session stop, no forced rollover, no persistent writes. The target read may flush buffers and diagnostic statements may themselves produce captured events. Stable target path, address, engine start and nondecreasing ticks/loss counters required; create_time diagnostic only. This is not atomic with the XEL read. No guarantee that the active path remained unchanged between samples.

Compare full binary multisets per offset across reads 1/2 and 2/3 using two-way EXCEPT over timestamp, name bytes/length, payload bytes/length and multiplicity. Report each offset and counts (ABSENT distinct from zero), changes and classification. STABLE_NON_TAIL_CANDIDATE requires presence and equality in all three reads and offset strictly below each read's maximum; latest tail always DEFER_ACTIVE_TAIL, other blocks DEFER_UNVERIFIED. This conservative policy deliberately defers more than the last block of latest sample. No candidate authorized for persistent import; stable observations are not proof of completeness. Non-tail mutation of a previously observed block blocks acceptance; new offsets and tail changes are recorded, not required. No forced workload means no growth may be observed; that is a limitation, not evidence that tail is immutable. No claim of physical adjacency or file ordering. Full binary grouping potentially expensive, performance later. No raw event payload printed. Runtime continuity UNCERTAIN, completeness UNPROVEN. Count and cursor checks protect repository; no writer changes.

## Run
```powershell
pwsh -NoProfile -File ./tests/phase-04.5C/Invoke-BlockCompletenessTests.ps1
```
Expect BC01–BC06 PASS, BC_NON_TAIL_MUTATION NOT_OBSERVED, BC_COMPLETENESS UNPROVEN, BC_RUNTIME_CONTINUITY UNCERTAIN and PHASE 04.5C PASS. Preserve all output, especially BC_READ, BC_BLOCK, BC_SUMMARY, BC_TAILS and BC_TARGET. PASS denotes observed research/policy only. Further controlled workload and rollover experiments may be needed. No native parser or SQL execution by authoring assistant.

## Acceptance 2026-12-09
BC01–06 PASS; 17 parser checks PASS. Three samples 649/652/655 events, 54/56/58 blocks; tails 6385664/6512640/6594560. 53 stable non-tail candidates (645 events), 4 deferred unverified, 1 deferred active tail. No earlier non-tail mutation observed. Same path and runtime address, zero reported losses; create_time varied. Completeness UNPROVEN, continuity UNCERTAIN. No durable import.
