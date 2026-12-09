# Phase 03.2 — Configuration & Object Identity
Status: implementation pending LAB acceptance. Requires successful migration 0001. Do not rerun the 03.1 installer after 0002; it intentionally rejects newer versions. Migration 0002 is atomic and serialized; replay checks ledger and object existence, not full drift/checksums.
 
## Design
Source = logical local instance alias, bound to SERVERPROPERTY('ServerName'); registration API disallows second alias via serialized check (direct table writes are not supported). MonitoredTrigger = canonical database/schema/table/trigger names, defaults 60 min/60 s/3000 ms, recovery alert enabled, no automatic ENABLE. Binary name keys preserve case-sensitive names; resolution uses target DB collation. ObjectGeneration = database GUID and ID, trigger ID, parent ID, create_date; create_date is native metadata time, not UTC conversion. Filtered unique index allows one open generation. Identity evidence is best effort, not proof against all ID reuse/restore scenarios; rename, restore, cross-db and FCI identity still require tests.
 
RegisterTrigger resolves local table DML triggers only, creates configuration, preserves settings on replay, rotates generation on changed identity. ValidateTrigger is read-only and returns MATCH/CHANGED/MISSING/UNKNOWN; CHANGED requires explicit registration before state processing. Requires database VIEW DEFINITION and visibility of database GUID. Failure => UNKNOWN, not MISSING. Use independent autocommit READ COMMITTED connection; production privilege model and concurrent observation guarantees remain pending. Metadata lock timeout bounds lock waits, not total runtime. No SQL Agent or mail changes.
 
## Run
From module directory with LAB running:
```powershell
pwsh -NoProfile -File ./tests/phase-03.2/Invoke-ConfigurationTests.ps1
```
Tests preserve prior ledger, replay migration, register existing trg_Orders, verify defaults and identity, reject missing trigger, create isolated probe, drop/recreate, verify MISSING/CHANGED and new generation, clean up probe on success. Existing trg_Orders state unchanged. Phase03Lab source and trg_Orders configuration intentionally remain. On failure probe may remain for diagnostics; do not blindly drop it. No runtime tests executed by authoring assistant. Further constraint, permission, timeout and concurrent tests planned for 03.6/07.

## Correction 03.2A
First LAB run failed with 1934 at filtered index creation (QUOTED_IDENTIFIER OFF in sqlcmd). Migration 0002 not accepted; correction adds explicit filtered-index SET options, sqlcmd -I and preflight for partial migration. Stored procedures are created under QUOTED_IDENTIFIER ON and ANSI_NULLS ON; RegisterTrigger sets runtime DML options. Direct DML on filtered-index tables must use compatible settings. Retry only after preflight; do not delete objects or ledger manually. This correction assumes no successful deployment of the original 0002; if already applied elsewhere, use a separate corrective migration. Runtime acceptance pending.

## Correction 03.2B
Second LAB attempt: preflight PASS (only migration 0001, no partial objects), then error 102 compiling RegisterTrigger: SET LOCK_TIMEOUT does not accept a variable. Removed manual restoration in procedure scope; SQL Server restores SET options on return. ValidateTrigger uses a bounded integer rendered into a dynamic batch containing both SET LOCK_TIMEOUT and ResolveTrigger (a SET-only dynamic batch would restore the option before the read). Added optional output parameters and result suppression so tests avoid INSERT EXEC transaction context. Added caller timeout restoration regression test. Repository configuration read still precedes the configured metadata timeout; total runtime and repository contention remain separate concerns. Migration 0002 not accepted, corrected in place; runtime retest pending.
