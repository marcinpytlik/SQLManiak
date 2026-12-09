[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 $Clean=$true
 $project='sqlmaniaktriggermonitoring'
 $file='compose.yaml'
 if($Clean){
  $project='sqlmaniak-trigger-ia-'+([guid]::NewGuid().ToString('N').Substring(0,12))
  $file='tests/phase-03.6/compose.clean.yaml'
 }
 $compose=@('compose','-p',$project,'-f',$file)
 function Invoke-File([string]$Path){
  Get-Content -LiteralPath $Path -Raw |
   docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if($LASTEXITCODE -ne 0){throw "SQL file failed: $Path"}
 }
 function Get-Ledger {
  $q="SET NOCOUNT ON; SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
  $r=docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535 -d SQLManiakTriggerMonitoring -Q $q
  if($LASTEXITCODE -ne 0){throw 'Ledger read failed.'}
  return ($r | ForEach-Object {$_.Trim()} | Where-Object {$_})
 }
 if($Clean){
  "Clean project: $project"
  docker @compose up -d
  if($LASTEXITCODE -ne 0){throw 'Clean container startup failed.'}
  $ready=$false
  for($i=0;$i -lt 60;$i++){
   docker @compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -b -l 2 -Q 'SET NOCOUNT ON; SELECT 1;' 2>$null | Out-Null
   if($LASTEXITCODE -eq 0){$ready=$true;break}
   Start-Sleep -Seconds 2
  }
  if(-not $ready){throw 'Clean instance not ready.'}
  Invoke-File './lab/01-setup.sql'
  & './repository/Install-Repository.ps1' -ProjectName $project -ComposeFile $file -TargetVersion 11 -Regression
  'IA03_CLEAN_INSTALL PASS'
 } else {
  & './repository/Install-Repository.ps1' -ProjectName $project -ComposeFile $file -TargetVersion 11
 }
 $before=@(Get-Ledger)
 & './repository/Install-Repository.ps1' -ProjectName $project -ComposeFile $file -TargetVersion 11
 if((@(Get-Ledger) -join '|') -cne ($before -join '|')){throw 'Installer replay changed ledger.'}
 'IA04_INSTALL_REPLAY PASS'
 Invoke-File './tests/phase-04.5I/01-audit.sql'
 Invoke-File './tests/phase-04.5I/04-consistency.sql'
 if((@(Get-Ledger) -join '|') -cne ($before -join '|')){throw 'Integration changed ledger.'}
 if($Clean){
  # Only the freshly generated isolated project is removed, never the main LAB.
  docker @compose down --volumes
  if($LASTEXITCODE -ne 0){throw 'Clean project cleanup failed.'}
  'CLEAN_PROJECT_REMOVED PASS'
 }
 'IA_CLEAN_PASS'
} catch {
 if($Clean){Write-Warning "Clean project retained for diagnostics: $project (compose file: $file)"}
 throw
} finally {Pop-Location}
