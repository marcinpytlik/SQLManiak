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
  if ($LASTEXITCODE -ne 0) { throw 'Ledger read failed.' }
  return (($r | ForEach-Object {$_.Trim()} | Where-Object {$_}) -join "`n")
 }
 Invoke-SqlFile './tests/phase-03.2/00-preflight.sql'
 $before=Get-Ledger
 Invoke-SqlFile './repository/03-migration-0002.sql'
 $after=Get-Ledger
 if (-not $after.StartsWith($before,[StringComparison]::Ordinal)) {throw 'Existing ledger changed.'}
 Invoke-SqlFile './repository/03-migration-0002.sql'
 if ((Get-Ledger) -cne $after) {throw 'Migration replay changed ledger.'}
 'MIGRATION_REPLAY PASS'
 Invoke-SqlFile './tests/phase-03.2/01-registration.sql'
 Invoke-SqlFile './tests/phase-03.2/02-generation.sql'
 if ((Get-Ledger) -cne $after) {throw 'Tests changed ledger.'}
 'PHASE 03.2 PASS'
} finally {Pop-Location}
