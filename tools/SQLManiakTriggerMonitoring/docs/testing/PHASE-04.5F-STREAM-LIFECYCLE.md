# Phase 04.5F — Stream Generation Lifecycle
Status: PASS on SQL Server 2022 CU28 Linux LAB, commit 0305619. Migration 0009 adds monitoring.TransitionXeStream; no new tables. Old migrations immutable. Installer defaults to 9.

Explicit operator decision only: expected active generation, expected checkpoint ID/rowversion pair, new session/path, nonblank close reason. Same per-source transaction applock as registration and writer. Resolve old cursor under lock, compare-and-swap, close old generation and insert new generation in one transaction. Historical blocks/raw events/checkpoint untouched. New checkpoint absent until first import. Old generation rejected by existing cursor/writer. Reused configured path rejected; different path string does NOT prove disjoint physical files. No automatic transition, no real filesystem action, no claim of missing file verification by procedure. SyntheticOnly BlockWriterLab-Lifecycle-* guard; real source prohibited until gap and file integration. No audit of operator identity beyond existing metadata; dedicated gap linkage and authorization pending. A retry after successful commit with old generation fails; reconcile current generation rather than retry blindly. Error outputs discarded. Transactional semantics via TRY/CATCH and XACT_ABORT; this test does not inject a failure after old close or prove concurrent serialization.

SG01–10: fixture, stale cursor, explicit config, main guard, transition, history, empty cursor, closed generation rejection, new bootstrap, unchanged main. Cleanup exact synthetic source only on success. Migration replay verifies ledger unchanged. Historical runners still require their own schema version. Run:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5F/Invoke-StreamLifecycleTests.ps1
```
Expect MIGRATION_REPLAY PASS, SG01–10 PASS, SYNTHETIC_FIXTURE_REMOVED PASS, PHASE 04.5F PASS. SQL/native parser not executed by authoring assistant. Gap persistence and atomic linkage before actual recovery in 04.5G; concurrency and failure injection later.

## Acceptance
Migration 9 applied 2026-12-09 22:52:51.6648881 UTC, replay unchanged. 21 parser checks, SG01–10 and cleanup PASS. Source 15, old generation 56E05578-E6F3-4B43-ACF2-AC53733F4F06, block 18, new generation 7863BCB4-3199-48AF-8CFC-176DFDDE566D. Concurrency and injected rollback pending.
