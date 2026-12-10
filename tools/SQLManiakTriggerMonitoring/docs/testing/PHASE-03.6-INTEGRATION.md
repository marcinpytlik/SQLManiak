# Phase 03.6A — Integration and clean installation
Status: PASS on existing and clean LAB (2026-12-09; SQL Server 2022 CU28). Phase 03.5 accepted on 2026-12-09, all 9 markers PASS. No change to migrations 0001–0005.

## Run order
From module directory, existing LAB and password environment variable:
```powershell
pwsh -NoProfile -File ./tests/phase-03.6/Invoke-RepositoryIntegrationTests.ps1
pwsh -NoProfile -File ./tests/phase-03.6/Invoke-RepositoryIntegrationTests.ps1 -Clean
```
First run audits existing version 5 repository and performs synthetic full chain plus actual read-only ValidateTrigger of previously registered trg_Orders. No trigger DDL or mail in existing LAB. Clean run creates a GUID-suffixed Compose project, isolated volume, no published port, same local image tag (not pinned; compare printed build). It initializes LAB marker and runs historical regression at each schema version, not old installers against latest schema. On success removes only its generated project and volume. On failure retains isolated project and prints its name. Requires spare RAM/disk for second SQL instance. Never use down --volumes on main project.

## Common installer
repository/Install-Repository.ps1 checks ordered version/name prefix, applies only missing migration files, checks prior ledger rows after each stage. Existing bootstrap is idempotent. Supports dedicated LAB only, not production. Migration transaction locks protect individual DDL; common installer is not globally serialized across sessions. A concurrent change can fail safely and require rerun. No automatic repair of unknown schema or drift. No checksums yet.

## Acceptance matrix
INT01–05: inventory, ledger, trusted/enabled constraints, required filtered indexes, module SET flags. INT06: actual metadata validation and isolated synthetic join through all components, not real importer or alert evaluation. INT07–08: cross-source/cross-generation rejection. INT12: injected exception and complete rollback. INT13: consistency checks for counts/pointers/outbox. INT14–15: clean installation and historical regression. Concurrent incident/alert/migration tests INT09–11 intentionally deferred to Phase 03.6B; neither this runner nor its PASS closes full Phase 03.6. Constraint audit checks present constraints, not full definition/hash inventory. No runtime execution by authoring assistant.

Phase 03.6A results: INT01–08, INT12–15 PASS; both audits 32 FK/40 CHECK, clean project removed. Remaining concurrency: [Phase 03.6B](PHASE-03.6B-CONCURRENCY.md).
