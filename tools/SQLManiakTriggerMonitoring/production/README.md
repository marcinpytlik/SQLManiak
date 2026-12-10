# Phase 10 — Production Deployment Package

Status: 10.1 started, **read-only preflight implemented; installation and activation blocked**. Baseline master b6f3af5, schema 0014 unchanged. Do not use the historical LAB installer on production.

## Design decision
Preserve immutable LAB migrations and build a separate supported production installation path. Do not create a dummy LAB database or remove guards manually. Reuse tested observation/outbox semantics, but keep warnings explicitly uncertain until live XE evidence can establish continuity. Production must not silently downgrade the business requirement. Confirm whether polling-only warning is acceptable before activation.

## Run the preflight
Prerequisites: PowerShell 7, current SqlServer module with Microsoft.Data.SqlClient, Windows integrated authentication, approved DBA inventory permissions, trusted SQL TLS certificate. Install the module from the approved enterprise source if missing. No automatic dependency installation, no passwords, no TrustServerCertificate bypass.

Copy Configuration.example.json to Configuration.local.json, set actual virtual SQL instance/port, expected SERVERPROPERTY('ServerName'), paths, approved profile and recipients and target trigger. Sample placeholders are not real configuration. The local file is gitignored. Execute from this directory:

```powershell
Copy-Item ./Configuration.example.json ./Configuration.local.json
# Edit Configuration.local.json locally; do not commit real names/addresses.
pwsh -NoProfile -File ./Install.ps1 -ConfigurationFile ./Configuration.local.json -ValidateOnly
```

Connects only to the selected instance, reads inventory, metadata and configured target identities. Requires Windows SQL Server 2022, FCI if selected, Agent running, mail XPs/profile, no repository/job/session collisions. Reads may require VIEW SERVER PERFORMANCE STATE and other DBA permissions; permission failures fail closed. No DDL, DML, mail or job start. File paths are syntactically checked only, not verified on cluster storage. Edition licensing must be confirmed separately. PREFLIGHT_READONLY PASS is not production acceptance. No runtime execution of this new script by authoring assistant.

## Remaining 10.1
- Separate production schema installation and explicit scope; immutable existing migrations.
- Approved least-privilege module execution and SQL Agent owner, repository files and backup policy.
- Windows XE and live bounded ingestion / gap detection; classification and state correlation; no unsupported continuous duration assertions.
- Jobs initially disabled; independent health job, external watchdog, retention with FK-safe policy, explicit activation and pause/rollback.

## 10.2 and 10.3
One Windows FCI pilot on test trigger, real 60-minute interval, planned failover under change approval, SMTP and restart recovery, representative overhead. Then sign off all production checklist gates. No direct production execution yet.
