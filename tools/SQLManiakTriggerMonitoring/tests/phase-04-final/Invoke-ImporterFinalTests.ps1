[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
$jobs=@()
try {
 function Expand-Sql([string]$Path){
  $lines=foreach($line in Get-Content -LiteralPath $Path){
   if($line.StartsWith(':r ')){
    if($line.Substring(3).Trim() -ne 'importer/00-stage.sql'){throw 'Unexpected include.'}
    Get-Content -LiteralPath './importer/00-stage.sql'
   }else{$line}
  }
  $lines -join [Environment]::NewLine
 }
 function Invoke-File([string]$Path){
  $out=@((Expand-Sql $Path) | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 65535)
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
 $null=Invoke-File './tests/phase-04-final/01-fixture.sql'
 $sql=Expand-Sql './tests/phase-04-final/02-worker.sql'
 foreach($n in 1..2){
  $jobs+=@(Start-Job -ArgumentList $root,$sql -ScriptBlock {
   param($root,$sql)
   $ErrorActionPreference='Stop'
   Set-Location $root
   $sql | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 65535
   if($LASTEXITCODE -ne 0){throw "Worker failed: $LASTEXITCODE"}
  })
 }
 $null=Wait-Job -Job $jobs -Timeout 90
 $evidence=@()
 foreach($j in $jobs){
  if($j.State -ne 'Completed'){Receive-Job $j -Keep -ErrorAction Continue;throw "Worker state: $($j.State)"}
  $out=@(Receive-Job $j)
  $out | Write-Host
  $rows=@($out | ForEach-Object {$_.Trim()} | Where-Object {$_.StartsWith('FINAL_RACE|')})
  if($rows.Count -ne 1 -or $rows[0] -notmatch '^FINAL_RACE\|[0-9]+\|(IMPORTED|ALREADY_IMPORTED)\|[0-9]+\|0x[0-9A-Fa-f]{16}$'){throw 'Invalid race evidence.'}
  $p=$rows[0].Split('|')
  $evidence+=[pscustomobject]@{Spid=$p[1];Status=$p[2];Block=$p[3];Version=$p[4]}
 }
 if($evidence[0].Spid -eq $evidence[1].Spid -or (($evidence.Status | Sort-Object) -join ',') -cne 'ALREADY_IMPORTED,IMPORTED' -or $evidence[0].Block -ne $evidence[1].Block -or $evidence[0].Version -ne $evidence[1].Version){throw 'Concurrent result mismatch.'}
 'FINAL_CONCURRENCY PASS'
 $result=@(Invoke-File './tests/phase-04-final/03-recovery-benchmark.sql')
 foreach($m in @('FINAL_ROLLBACK PASS','FINAL_RESUME PASS','FINAL_INTEGRITY PASS','FINAL_FIXTURE_REMOVED PASS')){
  if($result -cnotcontains $m){throw "Missing marker: $m"}
 }
 if(@($result | Where-Object {$_.StartsWith('FINAL_BENCHMARK|')}).Count -ne 1){throw 'Benchmark evidence missing.'}
 $null=Invoke-File './tests/phase-04.5I/04-consistency.sql'
 if((@(Get-Ledger) -join '|') -cne ($before -join '|')){throw 'Ledger changed.'}
 'PHASE 04.6-04.9 PASS'
} catch {
 Write-Warning 'Failure: inspect retained synthetic source and tempdb.dbo.TriggerFinalBarrier; do not blindly retry.'
 throw
} finally {
 foreach($j in $jobs){
  if($j.State -eq 'Running'){Stop-Job $j -ErrorAction SilentlyContinue}
  Remove-Job $j -Force -ErrorAction SilentlyContinue
 }
 Pop-Location
}
