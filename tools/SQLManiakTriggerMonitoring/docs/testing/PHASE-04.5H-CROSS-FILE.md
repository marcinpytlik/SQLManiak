# Phase 04.5H — Cross-File Transactional Import
Status: implemented, runtime acceptance pending. Migration 0011 adds XeBlockPlan and RegisterXeBlockPlan; alters ImportXeBlock. Prior migrations immutable, installer defaults to 11.

Frozen fixture only: exact three original rollover files from run 11D02B6F43C3435EA7F1D54BFFE80770. Explicit observed file order, 504 rows/21 blocks, per-file 240/240/24 rows and 10/10/1 blocks. No inference from timestamps or names. Register plan once before first import under same source transaction applock. Plan stores ordinal, file, offset and count, not full payload or hash. Trusted LAB caller supplies complete stage and order; this is NOT proof of physical completeness or safe live-file ordering. No new XE session, no file mutation. Main source untouched. Cross-file path restricted to SyntheticOnly BlockWriterLab-Lifecycle-CrossFile-* sources; requires plan even for bootstrap. Other synthetic writers retain same-file behavior. Planned writer checks exact next ordinal for new writes, CAS and gap guard remain. Replay across files allowed only at/before current ordinal and exact binary multiset equality. One transaction per block, NOT one transaction for entire run. No direct-DML protection, production authorization or real missing-file integration. Plan cannot be extended; later design for active streams required.

Tests: reject skipped bootstrap and skipped cross-file block, import 21 blocks, compare full binary multiset to staged fixture, replay all 21 against final checkpoint, simulate open gap and reject replay, verify final checkpoint/row counts/main cursor, clean exact test source on success. Fixture retained on failure. No physical loss asserted by synthetic gap. No mail. Existing historical runners require their schema version; no concurrency or injected mid-block failure test here.

Run:
```powershell
pwsh -NoProfile -File ./tests/phase-04.5H/Invoke-CrossFileTests.ps1
```
Expect MIGRATION_REPLAY PASS, CF01–10 PASS, CF_EXACT_MULTISET PASS, SYNTHETIC_FIXTURE_REMOVED PASS and PHASE 04.5H PASS. Preserve CF_BLOCK lines and final checkpoint. SQL/native PowerShell parser not executed by authoring assistant.
