# Production preflight only. Installation and activation intentionally unavailable.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$ConfigurationFile,
 [switch]$ValidateOnly,
 [switch]$EnableMonitoring
)
$ErrorActionPreference='Stop'
if(-not $ValidateOnly -or $EnableMonitoring){throw 'Only -ValidateOnly is implemented. No installation or activation permitted.'}
if($PSVersionTable.PSVersion.Major -lt 7){throw 'PowerShell 7 required.'}
$c=Get-Content -LiteralPath $ConfigurationFile -Raw | ConvertFrom-Json -AsHashtable
if($c -isnot [System.Collections.IDictionary]){throw 'Expected JSON object.'}
foreach($k in @('SqlInstance','ExpectedServerName','RequireFCI','RepositoryDatabase','RepositoryDataPath','RepositoryLogPath','ExtendedEvents','Monitoring','DatabaseMail','Retention','Triggers')){
 if(-not $c.Contains($k)){throw "Missing configuration key: $k"}
}
function Assert-Name($v,[string]$label){
 if($v -isnot [string] -or [string]::IsNullOrWhiteSpace($v) -or $v.Length -gt 128 -or $v -match '[\x00-\x1f]'){throw "Invalid $label"}
}
function Assert-Integer($v,[int]$lo,[int]$hi,[string]$label){
 if(($v -isnot [int] -and $v -isnot [long]) -or $v -lt $lo -or $v -gt $hi){throw "Invalid $label"}
}
function Assert-Path($v,[string]$label){
 if($v -isnot [string] -or $v -notmatch '^[A-Za-z]:\\' -or $v -match '[\x00-\x1f*?<>|"]' -or $v -match '(^|\\)\.\.?($|\\)'){throw "Expected absolute Windows drive path: $label"}
}
Assert-Name $c.SqlInstance 'SqlInstance'
Assert-Name $c.ExpectedServerName 'ExpectedServerName'
if($c.RequireFCI -isnot [bool]){throw 'RequireFCI must be Boolean.'}
if($c.RepositoryDatabase -cne 'SQLManiakTriggerMonitoring'){throw 'Only the existing repository name is supported in this phase.'}
Assert-Path $c.RepositoryDataPath 'RepositoryDataPath'
Assert-Path $c.RepositoryLogPath 'RepositoryLogPath'
foreach($k in @('ExtendedEvents','Monitoring','DatabaseMail','Retention')){
 if($c[$k] -isnot [System.Collections.IDictionary]){throw "Expected object: $k"}
}
if($c.ExtendedEvents.Enabled -isnot [bool]){throw 'ExtendedEvents.Enabled must be Boolean.'}
Assert-Name $c.ExtendedEvents.SessionName 'XE SessionName'
Assert-Path $c.ExtendedEvents.FilePath 'XE FilePath'
if(-not $c.ExtendedEvents.FilePath.EndsWith('.xel',[StringComparison]::OrdinalIgnoreCase)){throw 'XE FilePath must end in .xel'}
Assert-Integer $c.ExtendedEvents.MaxFileSizeMB 2 1024 'MaxFileSizeMB'
Assert-Integer $c.ExtendedEvents.MaxRolloverFiles 2 100 'MaxRolloverFiles'
if($c.Monitoring.PollingIntervalSeconds -ne 60){throw 'Current planned scheduler supports 60 seconds only.'}
Assert-Integer $c.Monitoring.PollingIntervalSeconds 60 60 'PollingIntervalSeconds'
Assert-Integer $c.Monitoring.AlertThresholdMinutes 1 1440 'AlertThresholdMinutes'
Assert-Integer $c.Monitoring.MetadataLockTimeoutMs 1 60000 'MetadataLockTimeoutMs'
if($c.Monitoring.RecoveryAlertEnabled -isnot [bool]){throw 'RecoveryAlertEnabled must be Boolean.'}
Assert-Name $c.DatabaseMail.ProfileName 'ProfileName'
if($c.DatabaseMail.Recipients -isnot [string] -or $c.DatabaseMail.Recipients.Length -gt 2000){throw 'Invalid Recipients'}
foreach($address in $c.DatabaseMail.Recipients.Split(';')){
 if($address.Trim() -match '@example\.(test|com|org|net)$'){throw 'Replace example recipient with an approved address.'}
 try{$parsed=[System.Net.Mail.MailAddress]::new($address.Trim())}catch{throw 'Invalid recipient address.'}
 if($parsed.Address -cne $address.Trim()){throw 'Use plain SMTP addresses separated by semicolons.'}
}
foreach($k in @('ObservationsDays','IncidentsDays','AlertsDays')){Assert-Integer $c.Retention[$k] 1 3650 $k}
if($c.Triggers -isnot [array] -or $c.Triggers.Count -lt 1 -or $c.Triggers.Count -gt 1000){throw 'Expected 1–1000 triggers.'}
$keys=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach($t in $c.Triggers){
 if($t -isnot [System.Collections.IDictionary]){throw 'Invalid trigger configuration.'}
 foreach($k in @('DatabaseName','SchemaName','TableName','TriggerName')){Assert-Name $t[$k] $k}
 if($t.DatabaseName -in @('master','model','msdb','tempdb','TriggerMonitoringLab',$c.RepositoryDatabase)){throw 'System, repository and LAB databases are excluded.'}
 if(-not $keys.Add((@($t.DatabaseName,$t.SchemaName,$t.TableName,$t.TriggerName)|ConvertTo-Json -Compress))){throw 'Duplicate trigger registration.'}
}
# Integrated authentication, encrypted connection, trusted certificate required.
Import-Module SqlServer -ErrorAction Stop
# Load modern Microsoft.Data.SqlClient through the SqlServer module.
if(-not ('Microsoft.Data.SqlClient.SqlConnection' -as [type])){throw 'Microsoft.Data.SqlClient unavailable; install a current SqlServer module.'}
$builder=[Microsoft.Data.SqlClient.SqlConnectionStringBuilder]::new()
$builder.DataSource=$c.SqlInstance
$builder.InitialCatalog='master'
$builder.IntegratedSecurity=$true
$builder['Encrypt']='Mandatory'
$builder.TrustServerCertificate=$false
$builder.ConnectTimeout=10
$builder.ApplicationName='SQLManiakTriggerMonitoring-Preflight'
$conn=[Microsoft.Data.SqlClient.SqlConnection]::new($builder.ConnectionString)
function Invoke-Read([string]$query,[hashtable]$parameters=@{}){
 $cmd=$conn.CreateCommand()
 try{
  $cmd.CommandText=$query
  $cmd.CommandTimeout=15
  foreach($k in $parameters.Keys){
   $p=$cmd.Parameters.Add($k,[System.Data.SqlDbType]::NVarChar,128)
   $p.Value=[string]$parameters[$k]
  }
  $reader=$cmd.ExecuteReader()
  try{
   do{
    $rows=[System.Collections.Generic.List[object]]::new()
    while($reader.Read()){
     $row=[ordered]@{}
     for($i=0;$i -lt $reader.FieldCount;$i++){
      $row[$reader.GetName($i)]=if($reader.IsDBNull($i)){$null}else{$reader.GetValue($i)}
     }
     $rows.Add([pscustomobject]$row)
    }
    # Keep one result-set object even for empty results.
    [pscustomobject]@{Rows=$rows.ToArray()}
   }while($reader.NextResult())
  }finally{$reader.Dispose()}
 }finally{$cmd.Dispose()}
}
try{
 $conn.Open()
 $sets=@(Invoke-Read (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'sql/00-Preflight.sql') -Raw))
 if($sets.Count -ne 8 -or $sets[0].Rows.Count -ne 1 -or $sets[1].Rows.Count -ne 1){throw 'Unexpected inventory result sets.'}
 $s=$sets[0].Rows[0]
 $s | Format-List | Out-Host
 $sets[1].Rows | Format-Table | Out-Host
 $sets[2].Rows | Format-Table | Out-Host
 $blockers=[System.Collections.Generic.List[string]]::new()
 if($s.ServerName -ine $c.ExpectedServerName){$blockers.Add('Virtual instance identity mismatch.')}
 if($s.MajorVersion -ne 16 -or $s.EngineEdition -notin 2,3){$blockers.Add('Expected supported SQL Server 2022 Standard/Enterprise family; licensing must be verified separately.')}
 if($sets[1].Rows[0].host_platform -ine 'Windows'){$blockers.Add('Expected Windows.')}
 if($c.RequireFCI -and $s.IsClustered -ne 1){$blockers.Add('Expected FCI.')}
 if(-not @($sets[2].Rows | Where-Object {$_.servicename -like 'SQL Server Agent*' -and $_.status_desc -eq 'Running'}).Count){$blockers.Add('SQL Agent running state not established.')}
 if(-not @($sets[3].Rows|Where-Object {$_.value_in_use -eq 1}).Count){$blockers.Add('Database Mail XPs not enabled.')}
 if(@($sets[4].Rows|Where-Object {$_.name -eq 'TriggerMonitoringLab'}).Count){$blockers.Add('LAB marker exists; do not install into this instance.')}
 if(@($sets[4].Rows|Where-Object {$_.name -eq $c.RepositoryDatabase}).Count){$blockers.Add('Repository name collision; upgrade/adoption not supported yet.')}
 if($sets[5].Rows.Count){$blockers.Add('Existing project Agent jobs; inspect before install.')}
 $profile=@(Invoke-Read 'SELECT name FROM msdb.dbo.sysmail_profile WHERE name=@profile;' @{'@profile'=$c.DatabaseMail.ProfileName})
 if($profile[0].Rows.Count -ne 1){$blockers.Add('Configured Database Mail profile not found.')}
 $xe=@(Invoke-Read 'SELECT name FROM sys.server_event_sessions WHERE name=@name;' @{'@name'=$c.ExtendedEvents.SessionName})
 if($xe[0].Rows.Count){$blockers.Add('Configured XE session already exists.')}
 foreach($t in $c.Triggers){
  # Identifier quoted independently; all object names are bound parameters.
  $db='['+$t.DatabaseName.Replace(']',']]')+']'
  $dbcheck=@(Invoke-Read 'SELECT name,state_desc,is_read_only FROM sys.databases WHERE name=@db;' @{'@db'=$t.DatabaseName})
  if($dbcheck[0].Rows.Count -ne 1 -or $dbcheck[0].Rows[0].state_desc -ne 'ONLINE' -or $dbcheck[0].Rows[0].is_read_only){
   $blockers.Add("Target database not online/read-write: $($t.DatabaseName)");continue
  }
  try{
   $q="USE $db; SELECT HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','VIEW DEFINITION') AS CanViewDefinition; SELECT tr.object_id,tr.is_disabled FROM sys.triggers tr JOIN sys.tables tb ON tb.object_id=tr.parent_id JOIN sys.schemas sc ON sc.schema_id=tb.schema_id WHERE tr.parent_class=1 AND sc.name=@schema AND tb.name=@table AND tr.name=@trigger;"
   $result=@(Invoke-Read $q @{'@schema'=$t.SchemaName;'@table'=$t.TableName;'@trigger'=$t.TriggerName})
   if($result[0].Rows[0].CanViewDefinition -ne 1 -or $result[1].Rows.Count -ne 1){$blockers.Add("Trigger not uniquely visible: $($t.DatabaseName).$($t.SchemaName).$($t.TableName).$($t.TriggerName)")}
   else{Write-Host "TRIGGER_VISIBLE | $($t.DatabaseName).$($t.SchemaName).$($t.TableName).$($t.TriggerName) | IsDisabled=$($result[1].Rows[0].is_disabled)"}
  }finally{
   # USE changes connection context. Restore master before the next probe.
   $conn.ChangeDatabase('master')
  }
 }
 if($blockers.Count){$blockers|ForEach-Object{Write-Warning $_};throw 'PREFLIGHT_BLOCKED'}
 Write-Host 'PREFLIGHT_READONLY PASS'
 Write-Host 'OPEN: shared storage and service ACLs, runtime permissions, SMTP delivery, backup/restore, live XE integration, failover and production installer.'
 Write-Host 'PRODUCTION NO-GO - no changes made.'
}finally{$conn.Dispose()}
