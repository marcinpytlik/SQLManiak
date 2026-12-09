[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
$project='sqlmaniak-trigger-race-'+([guid]::NewGuid().ToString('N').Substring(0,12))
$file='tests/phase-03.6/compose.clean.yaml'
$compose=@('compose','-p',$project,'-f',$file)
$jobs=[System.Collections.Generic.List[object]]::new()
try {
 function Invoke-File([string]$Path) {
  Get-Content -LiteralPath $Path -Raw |
   docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if($LASTEXITCODE -ne 0){throw "SQL file failed: $Path"}
 }
 function Invoke-Query([string]$Query,[string]$Database='SQLManiakTriggerMonitoring'){
  $r=docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d $Database -Q "SET NOCOUNT ON; $Query"
  if($LASTEXITCODE -ne 0){throw 'SQL query failed.'}
  return ($r | ForEach-Object {$_.Trim()} | Where-Object {$_})
 }
 function Get-Ledger {
  Invoke-Query "SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
 }
 function Start-SqlJob([string]$Path,[string]$Prefix=''){
  $sql=$Prefix+[Environment]::NewLine+(Get-Content -LiteralPath $Path -Raw)
  Start-Job -ArgumentList $root,$project,$file,$sql -ScriptBlock {
   param($root,$project,$file,$sql)
   $ErrorActionPreference='Stop'
   Set-Location $root
   $sql | docker compose -p $project -f $file exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
   if($LASTEXITCODE -ne 0){throw "Worker sqlcmd failed: $LASTEXITCODE"}
  }
 }
 function Wait-Workers($a,$b,[string]$expectedB){
  $null=Wait-Job -Job @($a,$b) -Timeout 90
  foreach($j in @($a,$b)){
   if($j.State -ne 'Completed'){Receive-Job $j;throw "Worker $($j.Id) ended in $($j.State)"}
  }
  $outA=(Receive-Job $a | Out-String)
  $outB=(Receive-Job $b | Out-String)
  Write-Output $outA; Write-Output $outB
  if($outA -notmatch 'A_COMMIT PASS' -or $outB -notmatch $expectedB){throw 'Expected worker outcome missing.'}
 }
 function Invoke-Race([string]$PathA,[string]$PathB,[string]$ExpectedB,[switch]$Migration){
  Invoke-Query "DELETE FROM tempdb.dbo.Phase036BSignal; DELETE FROM tempdb.dbo.Phase036BRelease;" | Out-Null
  $a=Start-SqlJob $PathA
  $jobs.Add($a)
  $ready=$false
  for($k=0;$k -lt 60;$k++){
   if($a.State -in 'Failed','Completed','Stopped'){Receive-Job $a;throw 'Writer A exited before barrier.'}
   $n=@(Invoke-Query "SELECT SessionId FROM tempdb.dbo.Phase036BSignal WITH (READUNCOMMITTED) WHERE SignalName='READY';")
   if($n.Count -eq 1 -and $n[0] -match '^[0-9]+
   Start-Sleep -Milliseconds 250
  }
  if(-not $ready){Receive-Job $a -Keep -ErrorAction Continue; Invoke-Query "SELECT CONCAT(s.session_id,'|',CONVERT(varchar(260),s.context_info,1),'|',s.open_transaction_count,'|',COALESCE(r.wait_type,''),'|',COALESCE(r.status,'')) FROM sys.dm_exec_sessions s LEFT JOIN sys.dm_exec_requests r ON r.session_id=s.session_id WHERE s.is_user_process=1;";throw 'Writer A did not publish READY.'}
  "A_READY_OBSERVED PASS SessionId=$sessionA"
  $prefix=''
  if($Migration){$prefix="USE SQLManiakTriggerMonitoring; SET CONTEXT_INFO 0xB1;"+[Environment]::NewLine+'GO'}
  $b=Start-SqlJob $PathB $prefix
  $jobs.Add($b)
  $blocked=$false
  for($k=0;$k -lt 30;$k++){
   if($b.State -in 'Failed','Completed','Stopped'){Receive-Job $b -Keep -ErrorAction Continue;throw 'Writer B exited before blocking was observed.'}
   $e=@(Invoke-Query "SELECT CONCAT(r.session_id,'|',r.blocking_session_id,'|',r.wait_type,'|',r.wait_resource) FROM sys.dm_exec_requests r JOIN sys.dm_exec_sessions b ON b.session_id=r.session_id WHERE r.blocking_session_id=$sessionA AND r.session_id<>@@SPID AND b.is_user_process=1 AND r.wait_type LIKE 'LCK[_]M[_]%';")
   if($e.Count -eq 1){Write-Output "BLOCKING_EVIDENCE $($e[0])";$blocked=$true;break}
   # Diagnostic fallback: APPLICATION lock ownership can be observed independently of request wait fields.
   if($Migration){
    $locks=@(Invoke-Query "SELECT CONCAT(w.request_session_id,'|',g.request_session_id,'|',w.resource_type,'|',w.request_status,'|',w.resource_description) FROM sys.dm_tran_locks w JOIN sys.dm_tran_locks g ON g.resource_type=w.resource_type AND g.resource_database_id=w.resource_database_id AND g.resource_description=w.resource_description AND g.resource_associated_entity_id=w.resource_associated_entity_id WHERE g.request_session_id=$sessionA AND g.request_status='GRANT' AND g.request_mode='X' AND w.request_session_id<>g.request_session_id AND w.resource_type='APPLICATION' AND w.resource_database_id=DB_ID() AND w.request_status IN('WAIT','CONVERT');")
    if($locks.Count -eq 1){Write-Output "BLOCKING_EVIDENCE $($locks[0])";$blocked=$true;break}
   }
   Start-Sleep -Milliseconds 250
  }
  if(-not $blocked){Receive-Job $a -Keep -ErrorAction Continue; Receive-Job $b -Keep -ErrorAction Continue; Invoke-Query "SELECT CONCAT(s.session_id,'|',CONVERT(varchar(260),s.context_info,1),'|',s.open_transaction_count,'|',COALESCE(r.wait_type,''),'|',COALESCE(r.blocking_session_id,0)) FROM sys.dm_exec_sessions s LEFT JOIN sys.dm_exec_requests r ON r.session_id=s.session_id WHERE s.is_user_process=1;";throw 'Actual A -> B blocking not observed.'}
  Invoke-Query "INSERT tempdb.dbo.Phase036BRelease(SignalName) VALUES('RELEASE');" | Out-Null
  Wait-Workers $a $b $ExpectedB
 }
 "Isolated concurrency project: $project"
 docker @compose up -d
 if($LASTEXITCODE -ne 0){throw 'Container startup failed.'}
 $ready=$false
 for($k=0;$k -lt 60;$k++){
  docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -b -l 2 -Q 'SET NOCOUNT ON; SELECT 1;' 2>$null | Out-Null
  if($LASTEXITCODE -eq 0){$ready=$true;break}
  Start-Sleep -Seconds 2
 }
 if(-not $ready){throw 'Instance not ready.'}
 Invoke-File './lab/01-setup.sql'
 foreach($p in @('01-create-database.sql','02-migration-0001.sql','03-migration-0002.sql','04-migration-0003.sql','05-migration-0004.sql')){Invoke-File (Join-Path './repository' $p)}
 $before=@(Get-Ledger)
 if($before.Count -ne 4){throw 'Expected version 4.'}
 Invoke-Query "CREATE TABLE tempdb.dbo.Phase036BSignal(SignalName varchar(20) PRIMARY KEY,SessionId int NOT NULL); CREATE TABLE tempdb.dbo.Phase036BRelease(SignalName varchar(20) PRIMARY KEY);" | Out-Null
 Invoke-Race './tests/phase-03.6B/migration-a.sql' './repository/06-migration-0005.sql' '5 Alert outbox and monitoring health' -Migration
 $after=@(Get-Ledger)
 if($after.Count -ne 5 -or ($after[0..3] -join '|') -cne ($before -join '|')){throw 'Migration history changed.'}
 Invoke-File './repository/06-migration-0005.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Migration replay changed ledger.'}
 $installJobs=@()
 foreach($n in 1..2){
  $j=Start-Job -ArgumentList $root,$project,$file -ScriptBlock {param($root,$project,$file);$ErrorActionPreference='Stop';Set-Location $root;& './repository/Install-Repository.ps1' -ProjectName $project -ComposeFile $file}
  $installJobs+=@($j);$jobs.Add($j)
 }
 $null=Wait-Job -Job $installJobs -Timeout 120
 foreach($j in $installJobs){
  if($j.State -ne 'Completed'){Receive-Job $j;throw 'Concurrent installer failed.'}
  $out=Receive-Job $j | Out-String;Write-Output $out
  if($out -notmatch 'INSTALL_REPOSITORY PASS'){throw 'Installer PASS marker missing.'}
 }
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Concurrent installer changed ledger.'}
 'INT11_MIGRATION_CONCURRENCY PASS'
 Invoke-File './tests/phase-03.6B/01-fixture.sql'
 Invoke-Race './tests/phase-03.6B/incident-a.sql' './tests/phase-03.6B/incident-b.sql' 'B_DUPLICATE_REJECTED PASS'
 $count=@(Invoke-Query "SELECT COUNT(*) FROM monitoring.TriggerIncident WHERE ClosedUTC IS NULL;")
 if($count.Count -ne 1 -or $count[0] -ne '1'){throw 'Incident count mismatch.'}
 'INT09_CONCURRENT_INCIDENT PASS'
 Invoke-Race './tests/phase-03.6B/alert-a.sql' './tests/phase-03.6B/alert-b.sql' 'B_DUPLICATE_REJECTED PASS'
 Invoke-File './tests/phase-03.6B/verify.sql'
 'INT10_CONCURRENT_ALERT PASS'
 Invoke-File './tests/phase-03.6/01-audit.sql'
 Invoke-File './tests/phase-03.6/03-consistency.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Final ledger changed.'}
 docker @compose down --volumes
 if($LASTEXITCODE -ne 0){throw 'Clean project cleanup failed.'}
 'CONCURRENCY_PROJECT_REMOVED PASS'
 'PHASE 03.6B PASS'
} catch {
 try { Invoke-Query "SELECT CONCAT(s.session_id,'|',CONVERT(varchar(260),s.context_info,1),'|',s.open_transaction_count,'|',COALESCE(r.wait_type,''),'|',COALESCE(r.blocking_session_id,0),'|',COALESCE(r.wait_resource,'')) FROM sys.dm_exec_sessions s LEFT JOIN sys.dm_exec_requests r ON r.session_id=s.session_id WHERE s.is_user_process=1;"; Invoke-Query "SELECT CONCAT(request_session_id,'|',resource_type,'|',request_mode,'|',request_status,'|',resource_description) FROM sys.dm_tran_locks WHERE resource_type='APPLICATION';" } catch { Write-Warning 'Additional DMV diagnostics unavailable.' }
 Write-Warning "Isolated project retained for diagnostics: $project (compose file: $file)"
 throw
} finally {
 foreach($j in $jobs){if($j.State -eq 'Running'){Stop-Job $j -ErrorAction SilentlyContinue};Remove-Job $j -Force -ErrorAction SilentlyContinue}
 Pop-Location
}
){$sessionA=[int]$n[0];$ready=$true;break}
   Start-Sleep -Milliseconds 250
  }
  if(-not $ready){Receive-Job $a -Keep -ErrorAction Continue; Invoke-Query "SELECT CONCAT(s.session_id,'|',CONVERT(varchar(260),s.context_info,1),'|',s.open_transaction_count,'|',COALESCE(r.wait_type,''),'|',COALESCE(r.status,'')) FROM sys.dm_exec_sessions s LEFT JOIN sys.dm_exec_requests r ON r.session_id=s.session_id WHERE s.is_user_process=1;";throw 'Writer A did not publish READY.'}
  'A_READY_OBSERVED PASS'
  $prefix=''
  if($Migration){$prefix="USE SQLManiakTriggerMonitoring; SET CONTEXT_INFO 0xB1;"+[Environment]::NewLine+'GO'}
  $b=Start-SqlJob $PathB $prefix
  $jobs.Add($b)
  $blocked=$false
  for($k=0;$k -lt 30;$k++){
   if($b.State -in 'Failed','Completed','Stopped'){Receive-Job $b;throw 'Writer B exited before blocking was observed.'}
   $e=@(Invoke-Query "SELECT CONCAT(r.session_id,'|',r.blocking_session_id,'|',r.wait_type,'|',r.wait_resource) FROM sys.dm_exec_requests r JOIN sys.dm_exec_sessions b ON b.session_id=r.session_id JOIN sys.dm_exec_sessions a ON a.session_id=r.blocking_session_id WHERE SUBSTRING(b.context_info,1,1)=0xB1 AND SUBSTRING(a.context_info,1,1)=0xA1 AND r.wait_type LIKE 'LCK[_]M[_]%';")
   if($e.Count -eq 1){Write-Output "BLOCKING_EVIDENCE $($e[0])";$blocked=$true;break}
   Start-Sleep -Milliseconds 250
  }
  if(-not $blocked){Receive-Job $a -Keep -ErrorAction Continue; Receive-Job $b -Keep -ErrorAction Continue; Invoke-Query "SELECT CONCAT(s.session_id,'|',CONVERT(varchar(260),s.context_info,1),'|',s.open_transaction_count,'|',COALESCE(r.wait_type,''),'|',COALESCE(r.blocking_session_id,0)) FROM sys.dm_exec_sessions s LEFT JOIN sys.dm_exec_requests r ON r.session_id=s.session_id WHERE s.is_user_process=1;";throw 'Actual A -> B blocking not observed.'}
  Invoke-Query "INSERT tempdb.dbo.Phase036BRelease(SignalName) VALUES('RELEASE');" | Out-Null
  Wait-Workers $a $b $ExpectedB
 }
 "Isolated concurrency project: $project"
 docker @compose up -d
 if($LASTEXITCODE -ne 0){throw 'Container startup failed.'}
 $ready=$false
 for($k=0;$k -lt 60;$k++){
  docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -b -l 2 -Q 'SET NOCOUNT ON; SELECT 1;' 2>$null | Out-Null
  if($LASTEXITCODE -eq 0){$ready=$true;break}
  Start-Sleep -Seconds 2
 }
 if(-not $ready){throw 'Instance not ready.'}
 Invoke-File './lab/01-setup.sql'
 foreach($p in @('01-create-database.sql','02-migration-0001.sql','03-migration-0002.sql','04-migration-0003.sql','05-migration-0004.sql')){Invoke-File (Join-Path './repository' $p)}
 $before=@(Get-Ledger)
 if($before.Count -ne 4){throw 'Expected version 4.'}
 Invoke-Query "CREATE TABLE tempdb.dbo.Phase036BSignal(SignalName varchar(20) PRIMARY KEY,SessionId int NOT NULL); CREATE TABLE tempdb.dbo.Phase036BRelease(SignalName varchar(20) PRIMARY KEY);" | Out-Null
 Invoke-Race './tests/phase-03.6B/migration-a.sql' './repository/06-migration-0005.sql' '5 Alert outbox and monitoring health' -Migration
 $after=@(Get-Ledger)
 if($after.Count -ne 5 -or ($after[0..3] -join '|') -cne ($before -join '|')){throw 'Migration history changed.'}
 Invoke-File './repository/06-migration-0005.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Migration replay changed ledger.'}
 $installJobs=@()
 foreach($n in 1..2){
  $j=Start-Job -ArgumentList $root,$project,$file -ScriptBlock {param($root,$project,$file);$ErrorActionPreference='Stop';Set-Location $root;& './repository/Install-Repository.ps1' -ProjectName $project -ComposeFile $file}
  $installJobs+=@($j);$jobs.Add($j)
 }
 $null=Wait-Job -Job $installJobs -Timeout 120
 foreach($j in $installJobs){
  if($j.State -ne 'Completed'){Receive-Job $j;throw 'Concurrent installer failed.'}
  $out=Receive-Job $j | Out-String;Write-Output $out
  if($out -notmatch 'INSTALL_REPOSITORY PASS'){throw 'Installer PASS marker missing.'}
 }
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Concurrent installer changed ledger.'}
 'INT11_MIGRATION_CONCURRENCY PASS'
 Invoke-File './tests/phase-03.6B/01-fixture.sql'
 Invoke-Race './tests/phase-03.6B/incident-a.sql' './tests/phase-03.6B/incident-b.sql' 'B_DUPLICATE_REJECTED PASS'
 $count=@(Invoke-Query "SELECT COUNT(*) FROM monitoring.TriggerIncident WHERE ClosedUTC IS NULL;")
 if($count.Count -ne 1 -or $count[0] -ne '1'){throw 'Incident count mismatch.'}
 'INT09_CONCURRENT_INCIDENT PASS'
 Invoke-Race './tests/phase-03.6B/alert-a.sql' './tests/phase-03.6B/alert-b.sql' 'B_DUPLICATE_REJECTED PASS'
 Invoke-File './tests/phase-03.6B/verify.sql'
 'INT10_CONCURRENT_ALERT PASS'
 Invoke-File './tests/phase-03.6/01-audit.sql'
 Invoke-File './tests/phase-03.6/03-consistency.sql'
 if((@(Get-Ledger) -join '|') -cne ($after -join '|')){throw 'Final ledger changed.'}
 docker @compose down --volumes
 if($LASTEXITCODE -ne 0){throw 'Clean project cleanup failed.'}
 'CONCURRENCY_PROJECT_REMOVED PASS'
 'PHASE 03.6B PASS'
} catch {
 Write-Warning "Isolated project retained for diagnostics: $project (compose file: $file)"
 throw
} finally {
 foreach($j in $jobs){if($j.State -eq 'Running'){Stop-Job $j -ErrorAction SilentlyContinue};Remove-Job $j -Force -ErrorAction SilentlyContinue}
 Pop-Location
}
