[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 Import-Module './tests/phase-04.5A/FileInventory.psm1' -Force
 function Get-Files {
  $rows=@(docker compose exec -T sql /bin/bash -c 'find /var/opt/mssql/log -maxdepth 1 -type f -name "TriggerMonitoringLabXE*.xel" -printf "%p|%s|%T@\n"')
  if($LASTEXITCODE -ne 0){throw 'Filesystem inventory failed.'}
  foreach($line in $rows){
   $p=$line.Split('|')
   if($p.Count -ne 3){throw "Malformed inventory row: $line"}
   $size=0L
   if(-not [long]::TryParse($p[1],[ref]$size) -or $size -lt 0){throw 'Invalid file size.'}
   [pscustomobject]@{Path=$p[0];Bytes=$size;MTimeEpoch=$p[2]}
  }
 }
 $before=@(Get-Files)
 if($before.Count -eq 0){throw 'No matching physical files.'}
 'AF_FILESYSTEM_BEFORE'
 $before | ConvertTo-Json -Depth 3 | Write-Output
 $expanded=foreach($line in Get-Content -LiteralPath './tests/phase-04.5B/01-active-file.sql'){
  if($line.StartsWith(':r ')){
   $include=$line.Substring(3).Trim()
   if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql','importer/02-block-summary.sql')){throw "Unknown include: $include"}
   Get-Content -LiteralPath $include
  }else{$line}
 }
 # Unlimited variable-width output for target XML; -y 0 cannot be combined with -W or -h.
 $sql=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -y 0 -w 65535)
 $exit=$LASTEXITCODE
 $sql | Write-Output
 $after=@(Get-Files)
 'AF_FILESYSTEM_AFTER'
 $after | ConvertTo-Json -Depth 3 | Write-Output
 if($exit -ne 0){throw "SQL active file probe failed: $exit"}
 $clean=@($sql | ForEach-Object {$_.Trim()})
 foreach($marker in @('AF01_TARGET_DISCOVERY PASS','AF02_TARGET_XML_INSPECTION PASS','AF03_ACTIVE_FILE_EXTRACTION PASS','AF05_SQL_INVENTORY_CORRELATION PASS','AF06_REPEATED_OBSERVATION PASS','AF08_REPOSITORY_PROTECTION PASS')){
  if($clean -cnotcontains $marker){throw "Missing marker: $marker"}
 }
 $active=@(foreach($line in $clean){
  if($line.StartsWith('AF_ACTIVE|')){
   $parts=$line.Split('|')
   if($parts.Count -ne 3){throw 'Malformed active-file observation.'}
   [pscustomobject]@{Sample=[int]$parts[1];Path=$parts[2]}
  }
 })
 if($active.Count -ne 3 -or @($active.Sample | Sort-Object -Unique).Count -ne 3){throw 'Expected three distinct samples.'}
 $candidate=$active[0].Path
 foreach($a in $active){if($a.Path -cne $candidate){throw 'Active file changed.'}}
 if(-not (ConvertFrom-LabXelName $candidate).Recognized){throw 'Unexpected active file naming.'}
 $b=@($before | Where-Object {$_.Path -ceq $candidate})
 $a=@($after | Where-Object {$_.Path -ceq $candidate})
 if($b.Count -ne 1 -or $a.Count -ne 1){throw 'Observed file not present in both filesystem snapshots.'}
 $beforeSet=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 foreach($f in $before){[void]$beforeSet.Add($f.Path)}
 if(-not $beforeSet.SetEquals([string[]]@($after.Path))){throw 'Filesystem membership changed; inspect rollover evidence.'}
 'AF04_PHYSICAL_FILE_VALIDATION PASS'
 [pscustomobject]@{ObservedTargetPath=$candidate;BytesBefore=$b[0].Bytes;BytesAfter=$a[0].Bytes;DeltaBytes=($a[0].Bytes-$b[0].Bytes);MTimeBefore=$b[0].MTimeEpoch;MTimeAfter=$a[0].MTimeEpoch;Samples=$active.Count;RuntimeContinuity='UNCERTAIN'} | ConvertTo-Json -Depth 3 | Write-Output
 if($a[0].Bytes -lt $b[0].Bytes){throw 'Observed file shrank; investigate.'}
 'AF07_SIDE_EFFECT_EVIDENCE_COLLECTED PASS'
 'PHASE 04.5B PASS'
} finally {Pop-Location}
