[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 function Invoke-File([string]$Path,[string[]]$Variables=@()){
  $expanded=foreach($line in Get-Content -LiteralPath $Path){
   if($line.StartsWith(':r ')){
    $include=$line.Substring(3).Trim()
    if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql')){throw "Unknown include: $include"}
    Get-Content -LiteralPath $include
   }else{$line}
  }
  $argsSql=@('-S','localhost','-U','sa','-C','-I','-b','-W','-w','250')
  if($Variables.Count){$argsSql+=@('-v')+$Variables}
  $out=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash @argsSql)
  $exit=$LASTEXITCODE
  $out | Write-Host
  if($exit -ne 0){throw "SQL failed: $Path ($exit)"}
  $out | ForEach-Object {$_.Trim()}
 }
 function Get-Ledger {
  $q="SET NOCOUNT ON; SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
  $r=docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d SQLManiakTriggerMonitoring -Q $q
  if($LASTEXITCODE -ne 0){throw 'Ledger read failed.'}
  $r | ForEach-Object {$_.Trim()} | Where-Object {$_}
 }
 $before=@(Get-Ledger)
 if($before.Count -ne 11){throw 'Expected schema 0011.'}
 $null=Invoke-File './tests/phase-04.5I/01-audit.sql'
 $null=Invoke-File './tests/phase-04.5I/04-consistency.sql'
 & './tests/phase-04.5I/Invoke-CleanInstallTests.ps1'
 $first=@(Invoke-File './tests/phase-04.5I/02-first-connection.sql')
 if($first -cnotcontains 'IA05_PARTIAL_COMMIT PASS'){throw 'Partial commit marker absent.'}
 $rows=@($first | Where-Object {$_.StartsWith('IA_CURSOR|')})
 if($rows.Count -ne 1 -or $rows[0] -notmatch '^IA_CURSOR\|([0-9]+)\|([0-9A-Fa-f-]{36})\|([0-9]+)\|(0x[0-9A-Fa-f]{16})\|([0-9]+)$'){throw 'Invalid persisted cursor evidence.'}
 $vars=@("ExpectedSource=$($Matches[1])","ExpectedGeneration=$($Matches[2])","ExpectedBlock=$($Matches[3])","ExpectedVersion=$($Matches[4])")
 # First sqlcmd process has exited. New invocation reads durable cursor; SPID may be reused.
 $second=@(Invoke-File './tests/phase-04.5I/03-second-connection.sql' $vars)
 foreach($m in @('IA06_RECONNECT_CURSOR PASS','IA05_INCREMENTAL_RESUME PASS','IA05_EXACT_MULTISET PASS','IA08_MAIN_PROTECTED PASS','SYNTHETIC_FIXTURE_REMOVED PASS')){
  if($second -cnotcontains $m){throw "Missing marker $m"}
 }
 $null=Invoke-File './tests/phase-04.5I/04-consistency.sql'
 if((@(Get-Ledger) -join '|') -cne ($before -join '|')){throw 'Ledger changed.'}
 'IA10_EVIDENCE_COLLECTED PASS'
 'PHASE 04.5I PASS'
} finally {Pop-Location}
