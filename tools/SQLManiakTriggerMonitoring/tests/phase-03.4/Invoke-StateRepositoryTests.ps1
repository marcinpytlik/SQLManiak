[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 function Invoke-SqlFile([string]$Path) {
  Get-Content -LiteralPath $Path -Raw |
   docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if ($LASTEXITCODE -ne 0) { throw "SQL file failed: $Path (exit $LASTEXITCODE)" }
 }
 function Get-Ledger {
  $q="SET NOCOUNT ON; SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
  $r=docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d SQLManiakTriggerMonitoring -Q $q
  if ($LASTEXITCODE -ne 0) {throw 'Ledger read failed.'}
  return ($r | ForEach-Object {$_.Trim()} | Where-Object {$_})
 }
 $before=@(Get-Ledger)
 if ($before.Count -notin 3,4) {throw 'Expected migration history 0001/0002/0003, optionally 0004.'}
 Invoke-SqlFile './repository/05-migration-0004.sql'
 $after=@(Get-Ledger)
 if ($after.Count -ne 4) {throw 'Expected exactly four migrations.'}
 for($i=0;$i -lt $before.Count;$i++){if($before[$i] -cne $after[$i]){throw 'Existing ledger changed.'}}
 Invoke-SqlFile './repository/05-migration-0004.sql'
 if ((@(Get-Ledger) -join "`n") -cne ($after -join "`n")) {throw 'Migration replay changed ledger.'}
 'MIGRATION_REPLAY PASS'
 Invoke-SqlFile './tests/phase-03.4/01-integrity.sql'
 if ((@(Get-Ledger) -join "`n") -cne ($after -join "`n")) {throw 'Tests changed ledger.'}
 'PHASE 03.4 PASS'
} finally {Pop-Location}
