[CmdletBinding()]
param([string]$ProjectName='sqlmaniaktriggermonitoring',[string]$ComposeFile='compose.yaml',[switch]$Regression,[ValidateSet(5,6,7,8,9,10,11,12,13,14)][int]$TargetVersion=14)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Push-Location $root
try {
 $compose=@('compose','-p',$ProjectName,'-f',$ComposeFile)
 function Invoke-File([string]$Path) {
  Get-Content -LiteralPath $Path -Raw |
   docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if ($LASTEXITCODE -ne 0) {throw "SQL file failed: $Path"}
 }
 function Invoke-Scalar([string]$Query,[string]$Database='master') {
  $rows=docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d $Database -Q "SET NOCOUNT ON; $Query"
  if ($LASTEXITCODE -ne 0) {throw 'SQL query failed.'}
  return ($rows | ForEach-Object {$_.Trim()} | Where-Object {$_})
 }
 $names=@('Repository foundation','Monitoring configuration and object identity','XE blocks raw events and checkpoints','Trigger observations state and incidents','Alert outbox and monitoring health','XE stream identity and cursor resolution','Transactional XE block writer','XE block replay and idempotency','Explicit XE stream generation transition','XE stream gap integration','Ordered XE block plan','Trigger polling state machine','Agent and mail dispatch','Operational health and XE evidence')
 $paths=@('02-migration-0001.sql','03-migration-0002.sql','04-migration-0003.sql','05-migration-0004.sql','06-migration-0005.sql','07-migration-0006.sql','08-migration-0007.sql','09-migration-0008.sql','10-migration-0009.sql','11-migration-0010.sql','12-migration-0011.sql','13-migration-0012.sql','14-migration-0013.sql','15-migration-0014.sql')
 function Get-Ledger {
  $exists=@(Invoke-Scalar "SELECT CASE WHEN OBJECT_ID(N'monitoring.SchemaVersion',N'U') IS NULL THEN 0 ELSE 1 END;" 'SQLManiakTriggerMonitoring')
  if ($exists.Count -ne 1 -or $exists[0] -notin '0','1') {throw 'Unexpected ledger probe.'}
  if ($exists[0] -eq '0') {return}
  Invoke-Scalar "SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;" 'SQLManiakTriggerMonitoring'
 }
 function Assert-Ledger([string[]]$Rows) {
  if ($Rows.Count -gt $TargetVersion) {throw 'Unsupported newer schema.'}
  for($j=0;$j -lt $Rows.Count;$j++){
   $prefix=('{0}|{1}|' -f ($j+1),$names[$j])
   if (-not $Rows[$j].StartsWith($prefix,[StringComparison]::Ordinal)) {throw "Unexpected ledger row $($j+1)."}
  }
 }
 Invoke-File './repository/01-create-database.sql'
 $before=@(Get-Ledger); Assert-Ledger $before
 if ($Regression -and $before.Count -ne 0) {throw 'Historical regression requires empty repository.'}
 for($v=$before.Count+1;$v -le $TargetVersion;$v++){
  $previous=@(Get-Ledger); Assert-Ledger $previous
  if ($previous.Count -ne ($v-1)) {throw 'Concurrent schema change: rerun after other installer finishes.'}
  Invoke-File (Join-Path './repository' $paths[$v-1])
  $current=@(Get-Ledger); Assert-Ledger $current
  if ($current.Count -ne $v) {throw 'Unexpected version after migration.'}
  for($j=0;$j -lt $previous.Count;$j++){if($previous[$j] -cne $current[$j]){throw 'Migration history changed.'}}
  if($Regression){
   switch($v){
    1 {Invoke-File './tests/phase-03.1/01-foundation.sql'; Invoke-File './tests/phase-03.1/02-negative.sql'}
    2 {Invoke-File './tests/phase-03.2/01-registration.sql'; Invoke-File './tests/phase-03.2/02-generation.sql'}
    3 {Invoke-File './tests/phase-03.3/01-integrity.sql'}
    4 {Invoke-File './tests/phase-03.4/01-integrity.sql'}
    5 {Invoke-File './tests/phase-03.5/01-integrity.sql'}
   }
   if ((@(Get-Ledger) -join '|') -cne ($current -join '|')) {throw 'Regression changed ledger.'}
  }
 }
 $final=@(Get-Ledger); Assert-Ledger $final
 if($final.Count -ne $TargetVersion){throw 'Repository not at target version.'}
 for($j=0;$j -lt $before.Count;$j++){if($before[$j] -cne $final[$j]){throw 'Original ledger changed.'}}
 if($Regression){'INT15_HISTORICAL_REGRESSION PASS'}
 'INSTALL_REPOSITORY PASS'
} finally {Pop-Location}
