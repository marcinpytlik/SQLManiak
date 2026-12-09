# Phase 03.1 — Database Foundation & Schema Versioning
Status: implementation committed; runtime acceptance pending. Dedicated Docker LAB only. No changes to existing test trigger, XE or Agent.
 
## Design
Database SQLManiakTriggerMonitoring, compatibility 160, schema monitoring owned by dbo. CREATE DATABASE runs outside explicit transaction; bootstrap serialized by session application lock in master. Migration 0001 uses transaction-owned application lock, XACT_ABORT and TRY/CATCH. Schema, ledger and initial row are atomic. Database creation is intentionally separate and an empty database can remain after a migration failure. No DROP, TRUNCATE, ALTER DATABASE or recovery-model override. Refuse nonempty database adoption if schema absent, missing ledger if schema exists, or unknown migration versions. LAB marker is a safety check, not a guarantee of environment identity; operator must verify container. Future migrations extend ordered ledger and runner; 0001 currently rejects newer versions, no general migration framework or checksum validation yet.

## Run
From module directory, existing LAB running and TRIGGER_LAB_PASSWORD set:
```powershell
pwsh -NoProfile -File ./tests/phase-03.1/Invoke-FoundationTests.ps1
```
The runner installs, verifies, repeats install, compares full ledger row, tests PK and CHECK constraints and rollback, then verifies ledger again. Expected PHASE 03.1 PASS. Negative tests deliberately trigger 2627 and 547 inside TRY/CATCH; their writes are rolled back. No SQL runtime test was performed by the authoring assistant.

## Acceptance
Foundation and ledger, replay preserves applied UTC/login, PK/CHECK and rollback tests pass. Further negative tests (concurrent installers, incompatible database, foreign schema, forced failure) remain pending. Recovery model, sizing, owner/security and production deployment policy deferred. Phase 03.2 starts only after review of LAB output.
