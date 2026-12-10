[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 Import-Module (Join-Path $PSScriptRoot 'FileInventory.psm1') -Force
 function Get-Files {
  # Linux filesystem snapshot; no shell glob expansion on Windows.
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
 # Naming tests, including malformed and overflow candidates. These are parser tests,
 # not claims that the engine always follows this format.
 $probe=ConvertFrom-LabXelName '/var/opt/mssql/log/TriggerMonitoringLabXE_0_134413184886840000.xel'
 if(-not $probe.Recognized -or $probe.NameIndex -ne 0 -or $probe.NameFileTime -ne 134413184886840000L -or $probe.CandidateUTC.Kind -ne 'Utc'){throw 'Known naming probe failed.'}
 foreach($bad in @('TriggerMonitoringLabXE.xel','TriggerMonitoringLabXE_0_bad.xel','TriggerMonitoringLabXE_0_99999999999999999999999.xel','Other_0_134413184886840000.xel')){
  if((ConvertFrom-LabXelName $bad).Recognized){throw "Invalid name accepted: $bad"}
 }
 'INV01_NAMING_PARSER PASS'
 $before=@(Get-Files)
 if($before.Count -eq 0){throw 'No matching filesystem files.'}
 'INV02_FILESYSTEM_BEFORE PASS'
 $before | Sort-Object Path | Format-Table Path,Bytes,MTimeEpoch -AutoSize | Out-String -Width 250 | Write-Output
 $expanded=foreach($line in Get-Content -LiteralPath './tests/phase-04.5A/01-inventory.sql'){
  if($line.StartsWith(':r ')){
   $include=$line.Substring(3).Trim()
   if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql','importer/02-block-summary.sql')){throw "Unknown include: $include"}
   Get-Content -LiteralPath $include
  } else {$line}
 }
 $sql=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -h -1 -W -w 65535)
 if($LASTEXITCODE -ne 0){$sql | Write-Output;throw 'SQL inventory failed.'}
 $sql | Write-Output
 if(-not ($sql -match '^INV_SQL_READ_ONLY PASS\s*$')){throw 'SQL acceptance marker missing.'}
 $readable=@(foreach($line in $sql){
  if($line.StartsWith('INV_FILE|')){
   $p=$line.Split('|')
   if($p.Count -ne 9){throw "Malformed SQL inventory: $line"}
   [pscustomobject]@{Path=$p[1];Blocks=[long]$p[2];Events=[long]$p[3];MinOffset=[long]$p[4];MaxOffset=[long]$p[5];MinUTC=$p[6];MaxUTC=$p[7];PayloadBytes=[long]$p[8]}
  }
 })
 if($readable.Count -eq 0){throw 'No SQL-readable files.'}
 'INV03_SQL_READABLE_FILES PASS'
 $after=@(Get-Files)
 if($after.Count -eq 0){throw 'No matching files after read.'}
 'INV04_FILESYSTEM_AFTER PASS'
 # Ordinal equality: Linux file paths are case-sensitive.
 $beforePaths=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 $afterPaths=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 $readPaths=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 foreach($f in $before){[void]$beforePaths.Add($f.Path)}
 foreach($f in $after){[void]$afterPaths.Add($f.Path)}
 foreach($f in $readable){[void]$readPaths.Add($f.Path)}
 $paths=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 $paths.UnionWith($beforePaths);$paths.UnionWith($afterPaths);$paths.UnionWith($readPaths)
 $report=@(foreach($p in $paths){
  $n=ConvertFrom-LabXelName $p
  $b=$before | Where-Object {$_.Path -ceq $p} | Select-Object -First 1
  $a=$after | Where-Object {$_.Path -ceq $p} | Select-Object -First 1
  $r=$readable | Where-Object {$_.Path -ceq $p} | Select-Object -First 1
  [pscustomobject]@{
   Path=$p; Before=$beforePaths.Contains($p); After=$afterPaths.Contains($p); Readable=$readPaths.Contains($p)
   BytesBefore=if($null -ne $b){$b.Bytes}else{$null}
   BytesAfter=if($null -ne $a){$a.Bytes}else{$null}
   MTimeBefore=if($null -ne $b){$b.MTimeEpoch}else{$null}
   MTimeAfter=if($null -ne $a){$a.MTimeEpoch}else{$null}
   NameRecognized=$n.Recognized; NameIndex=$n.NameIndex; NameFileTime=$n.NameFileTime
   CandidateUTC=if($n.Recognized){$n.CandidateUTC.ToString('o')}else{$null}
   Blocks=if($null -ne $r){$r.Blocks}else{$null}
   Events=if($null -ne $r){$r.Events}else{$null}
   MinOffset=if($null -ne $r){$r.MinOffset}else{$null}
   MaxOffset=if($null -ne $r){$r.MaxOffset}else{$null}
   MinEventUTC=if($null -ne $r){$r.MinUTC}else{$null}
   MaxEventUTC=if($null -ne $r){$r.MaxUTC}else{$null}
   PayloadBytes=if($null -ne $r){$r.PayloadBytes}else{$null}
  }
 })
 'INV05_RECONCILIATION'
 $report | Sort-Object NameFileTime,Path | ConvertTo-Json -Depth 4 | Write-Output
 $unstable=@($report | Where-Object {-not $_.Before -or -not $_.After})
 $unread=@($report | Where-Object {$_.Before -and $_.After -and -not $_.Readable})
 $unknown=@($report | Where-Object {-not $_.NameRecognized})
 # No false PASS when inventory changed or names did not match observed format.
 # Stable files with zero returned events are not automatically missing/corrupt.
 if($unstable.Count -gt 0){throw 'Inventory membership changed or SQL-only file observed; retain evidence and rerun.'}
 if($unknown.Count -gt 0){throw 'Unrecognized naming pattern; investigate before ordering.'}
 'INV05_RECONCILIATION PASS'
 "INV06_NAMING_OBSERVATION PASS Files=$($report.Count)"
 "INV07_FILES_WITHOUT_RETURNED_EVENTS Count=$($unread.Count)"
 if($unread.Count -gt 0){Write-Warning 'Files without returned events require separate inspection; no corruption inference.'}
 'PHASE 04.5A PASS'
} finally {Pop-Location}
