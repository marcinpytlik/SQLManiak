[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 $expanded=foreach($line in Get-Content -LiteralPath './tests/phase-04.5D/01-rollover.sql'){
  if($line.StartsWith(':r ')){
   $include=$line.Substring(3).Trim()
   if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql')){throw "Unknown include: $include"}
   Get-Content -LiteralPath $include
  }else{$line}
 }
 $sql=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -y 0 -w 65535)
 $exit=$LASTEXITCODE
 $sql | Write-Output
 if($exit -ne 0){throw "Rollover experiment failed: $exit. Inspect retained probe session/files; do not blindly retry."}
 $clean=@($sql | ForEach-Object {$_.Trim()})
 foreach($marker in @('RO01_ISOLATED_SESSION PASS','RO02_BOUNDED_WORKLOAD PASS','RO03_NATURAL_ROLLOVER PASS','RO04_ACTIVE_FILE_TRANSITIONS PASS','RO07_CLOSED_FILE_STABILITY PASS','RO08_CROSS_FILE_RESUME PASS','RO10_MAIN_LAB_PROTECTION PASS','RO_TEST_SESSION_REMOVED PASS','RO_COMPLETENESS UNPROVEN')){
  if($clean -cnotcontains $marker){throw "Missing marker: $marker"}
 }
 $order=@(foreach($line in $clean){
  if($line.StartsWith('RO_ORDER|')){
   $p=$line.Split('|')
   if($p.Count -ne 4){throw 'Malformed order row.'}
   $m=[regex]::Match($p[3],'^/var/opt/mssql/log/RolloverProbe_([0-9A-Fa-f]{32})_([0-9]+)_([0-9]+)\.xel$')
   if(-not $m.Success){throw "Unrecognized probe filename: $($p[3])"}
   [pscustomobject]@{Ordinal=[int]$p[1];Sample=[int]$p[2];Path=$p[3];Run=$m.Groups[1].Value;NameIndex=[long]$m.Groups[2].Value;FileTime=[long]$m.Groups[3].Value;CandidateUTC=[datetime]::FromFileTimeUtc([long]$m.Groups[3].Value).ToString('o')}
  }
 })
 if($order.Count -ne 3 -or ($order.Ordinal -join ',') -ne '1,2,3' -or @($order.Run | Sort-Object -Unique).Count -ne 1){throw 'Unexpected observed order.'}
 'RO05_NAME_INDEX_OBSERVED PASS'
 'RO06_FILETIME_DECODED PASS'
 $order | ConvertTo-Json -Depth 3 | Write-Output
 # Report ordering evidence rather than impose undocumented numeric rules.
 $indexIncreasing=$order[0].NameIndex -lt $order[1].NameIndex -and $order[1].NameIndex -lt $order[2].NameIndex
 $timeIncreasing=$order[0].FileTime -lt $order[1].FileTime -and $order[1].FileTime -lt $order[2].FileTime
 "RO09_ORDER_EVIDENCE PASS IndexIncreasing=$indexIncreasing FileTimeIncreasing=$timeIncreasing"
 'PHASE 04.5D PASS'
} finally {Pop-Location}
