# Phase 3 — Inside Kerberos laboratory runbook

Status: scripts prepared; actual AD and SQL execution pending. Use only a disposable, isolated BANK.LOCAL domain and two dedicated SQL Server 2022 instances. No production changes. Do not copy passwords, tickets or actual production names into evidence. Windows PowerShell with RSAT ActiveDirectory is required for AD scripts; SSMS in SQLCMD mode for scripts containing :setvar. Use current MSOLEDBSQL with encryption options supported by installed provider (adjust Mandatory to the equivalent supported setting if required; do not disable certificate validation).

## Sequence and acceptance

| Step | Where / identity | Action | Expected evidence |
|---|---|---|---|
| 1 | DEVELOPER / ordinary lab user | scripts/01-Inspect-Client.ps1 | TGT, DNS and TCP to A |
| 2 | RSAT / AD operator | scripts/02-Inspect-AD.ps1 | unique source/target accounts, no unconstrained/protocol transition, clean delegation |
| 3 | DEVELOPER / lab user | scripts/03-Inspect-SPN.ps1 -RequestTicketA | valid MSSQLSvc ticket; exactly one correct SPN owner for each service |
| 4 | SQL A and B / SQL administrator | scripts/05-Setup-Lab.sql | dedicated group login and database, one row |
| 5 | remote SSMS / lab user on A and B | scripts/04-Session.sql then 06-Test-Authorization.sql | Kerberos, SELECT allowed, INSERT denied |
| 6 | SQL A / administrator | scripts/07-Setup-LinkedServer.sql | dedicated mapping only, no global mapping |
| 7 | remote SSMS on A / lab user | scripts/09-Test-DoubleHop.sql with ExpectSuccess=0 | remote failure; verify logs before attributing to delegation |
| 8 | RSAT / AD operator | scripts/08-Manage-LabKCD.ps1 -Mode Inspect, then Apply -LabOnly -WhatIf, then Apply -LabOnly | only specified target SPN added, recovery state retained |
| 9 | remote SSMS on A / lab user | fresh session after AD replication and ticket refresh; script 09 with ExpectSuccess=1 | identity BANK\KerberosLabUser, KERBEROS and row 1 on B |
| 10 | SQL A and B / administrator | scripts/10-Inspect-SQL.sql | evidence of actual logins, transport and mappings |
| 11 | RSAT / AD operator | script 08 -Mode Rollback -LabOnly with same StatePath and parameters | added SPN removed |
| 12 | remote SSMS / lab user | new session after ticket/cache expiry or controlled lab reset; script 09 ExpectSuccess=0 | failure returns; existing tickets may remain valid |
| 13 | SQL A and B / administrator | script 11 after checking all objects are lab-owned | dedicated objects removed |

Before setup: provision test user and group, add user to group, create gMSAs and assign hosts, register and verify SPNs and TLS certificates. No automated domain deployment is provided. Open a new logon session after changing group membership. Run from remote workstation, not locally on SQL A. SQL B must not already permit access through unexpected groups. Check source and target names in scripts, edit SQLCMD ExpectedServer in each script; use SELECT SERVERPROPERTY('ServerName') to obtain exact name. Setup is intentionally not idempotent and can leave partial objects on error. Use a disposable lab or inspect partial state before retry.

## Safety and rollback

KCD script modifies one attribute value only, with ShouldProcess and a recovery intent file; no overwrite of delegation list. Keep the state file private; avoid concurrent edits to accounts. Inspect forest SPN ownership and ensure no competing delegation mechanism before test. A failed AD write may leave a state file; confirm actual AD state before rollback. Do not purge service account caches on production. Use fresh lab sessions and, if necessary, planned lab-only service restarts to clear stale contexts. Do not assume revocation instantly invalidates tickets. Cleanup requires explicit YES, instance guard and database marker; independently verify individual/group logins and linked server were created solely by this lab before dropping them. Close sessions first; script does not forcibly disconnect users.

## Evidence template

Record date/time, DC, SQL versions, provider version, test identity, SPNs, auth_scheme on A/B, exact error messages, expected/observed result, rollback status. Use PASS / FAIL / NOT RUN, never mark a hypothetical result PASS. Check DC Security events 4768/4769/4771 and SQL error logs if auditing/permissions allow. Verify TCP to B from host A as well as client.

## Additional negative cases (manual)

- Ordinary domain account without SQL login or granting group: ticket issuance may succeed but SQL login should fail.
- User allowed on A but missing permissions on B: distinguish successful Kerberos from SQL authorization.
- Wrong SPN: analyze hypothetical result; do not move registered SPNs just to generate failure.
- SSIS: run a dedicated Agent proxy with its own identity, then compare to delegated interactive identity; do not conflate these.

See [series index](README.md) and [Double Hop article](05-DoubleHop.md).
