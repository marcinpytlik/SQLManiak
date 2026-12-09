[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 # Expand a restricted set of SQLCMD includes on the host. SQLCMD runs in Linux.
 function Invoke-Test([string]$Path) {
  $lines=Get-Content -LiteralPath $Path
  $expanded=foreach($line in $lines){
   if($line.StartsWith(':r ')){
    $include=$line.Substring(3).Trim()
    if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql','importer/02-block-summary.sql')){throw "Unknown include: $include"}
    Get-Content -LiteralPath $include
   } else { $line }
  }
  $expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if($LASTEXITCODE -ne 0){throw "SQL file failed: $Path (exit $LASTEXITCODE)"}
 }
 $ledgerQuery="SET NOCOUNT ON; SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
 function Get-Ledger {
  $r=docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d SQLManiakTriggerMonitoring -Q $ledgerQuery
  if($LASTEXITCODE -ne 0){throw 'Ledger read failed.'}
  return ($r | ForEach-Object {$_.Trim()} | Where-Object {$_})
 }
 $before=@(Get-Ledger)
 if($before.Count -notin 12,13){throw 'Expected schema 0012 or 0013.'}
 Invoke-Test './repository/14-migration-0013.sql'
 $after=@(Get-Ledger)
 if($after.Count -ne 13){throw 'Expected thirteen migrations.'}
 for($i=0;$i -lt $before.Count;$i++){if($before[$i] -cne $after[$i]){throw 'Original ledger changed.'}}
 Invoke-Test './repository/14-migration-0013.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Replay changed ledger.'}
 'MIGRATION_REPLAY PASS'
 Invoke-Test './agent/01-install-jobs.sql'
 Invoke-Test './tests/phase-06/01-agent-mail.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Tests changed ledger.'}
 'PHASE 06 AGENT/OUTBOX PASS - SMTP PENDING'
} finally {Pop-Location}
