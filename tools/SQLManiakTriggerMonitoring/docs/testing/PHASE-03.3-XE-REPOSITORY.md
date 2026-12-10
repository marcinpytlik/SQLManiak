# Phase 03.3 — XE Raw Events, Blocks & Checkpoints
Status: implementation, LAB acceptance pending. Prerequisite: 0001 and 0002 accepted (LAB 2026-12-09; 0002 after hotfix 63bf1e1, all test markers PASS). Do not rerun previous phase installers after upgrading to 0003; they intentionally reject newer ledger versions.

## Model
- XeImportedBlock: one identity per SourceId + StreamGeneration + FileName (binary collation, nvarchar(260)) + FileOffset. EventCount is declared source multiplicity; positive, bigint.
- XeRawEvent: identity PK per physical row; no unique hash or timestamp. EventData nvarchar(max) preserves text including malformed payloads for later classification. Persisted computed SHA2_256 hashes UTF-16 SQL text bytes, not original XEL binary. No truncation to 4000/8000 bytes. Indexes by block and timestamp.
- XeCheckpoint: one row per source and stream generation, composite FK guarantees checkpoint block belongs to same source/stream. File name/offset derived by joining block, never duplicated. No checkpoint row before first complete block. rowversion is concurrency token, not wall-clock time.
- StreamGeneration is an explicitly assigned GUID for a logical XE stream incarnation; ordinary restart or rollover does not itself require changing it. Phase 04 must define lifecycle and gap policy; current schema permits multiple generations.
- No cascading deletion. Checkpoint prevents deleting its referenced block. Retention and permission design deferred.

## Transaction contract
Schema constraints enforce identities, FK scope and basic values, not completeness or monotonic progress. Phase 04 must enforce count equality, complete blocks, source serialization, checkpoint compare-and-swap and forward movement, replay and atomic commit. Raw hash alone is not a deduplication key. Direct writes are LAB-only; no production writer API in this migration. Source aliases in synthetic tests bypass registration intentionally and are rolled back. Identity and rowversion counters may advance even after rollback.

## Execute
From module directory, running dedicated LAB, TRIGGER_LAB_PASSWORD set:
```powershell
pwsh -NoProfile -File ./tests/phase-03.3/Invoke-XeRepositoryTests.ps1
```
Migration uses explicit seven SET options and sqlcmd -I. Runner compares existing ledger rows exactly and tests replay. Synthetic test writes 61 identical records, each with >12000 characters of payload; checks byte equality and hash, separate namespaces, duplicate block rejection, checkpoint cross-source/cross-stream rejection, orphan rejection, invalid offset/count and referenced-block deletion. Savepoint verifies rollback of block + raw events + checkpoint; outer rollback removes all synthetic rows. No changes to existing XE, triggers, job or mail. No actual XEL reader yet. No runtime execution by authoring assistant.

Expected: MIGRATION_REPLAY PASS, MULTIPLICITY_AND_PAYLOAD PASS, SOURCE_STREAM_NAMESPACE PASS, DUPLICATE_BLOCK_REJECTED PASS, CHECKPOINT_SCOPE PASS, FK_AND_CHECK_CONSTRAINTS PASS, ATOMIC_WRITE_ROLLBACK PASS, TEST_DATA_ROLLBACK PASS, PHASE 03.3 PASS. Further tests: concurrent writers, real XEL, last block completeness, rollover, missing files, crash after commit, retention and permissions.
