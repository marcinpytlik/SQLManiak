[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 $source='/var/opt/mssql/log'
 $prefix='RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_'
 $names=@(@('134413284554200000','134413284674190000','134413284784220000') | ForEach-Object {"$prefix$_.xel"})
 $dir='/var/opt/mssql/log/MissingFileProbe_'+[guid]::NewGuid().ToString('N')
 $hold="$dir/held"
 function Invoke-Os([string[]]$Arguments){
  $out=@(docker compose exec -T sql @Arguments)
  if($LASTEXITCODE -ne 0){throw "OS command failed: $($Arguments[0])"}
  $out
 }
 function Get-Hash([string]$Path){
  $h=@(Invoke-Os @('sha256sum','--',$Path))
  if($h.Count -ne 1 -or $h[0] -notmatch '^[0-9a-f]{64}\s'){throw "Unexpected hash output: $Path"}
  $h[0].Substring(0,64)
 }
 function Get-Inventory {
  @(Invoke-Os @('find',$dir,'-maxdepth','1','-type','f','-name','*.xel','-printf','%f\n'))
 }
 function Get-CursorDecision([string]$CheckpointName,[string[]]$Inventory){
  if($Inventory -ccontains $CheckpointName){'PRESENT_OBSERVED'}else{'BLOCKED_MISSING_CHECKPOINT_FILE'}
 }
 function Invoke-Probe([string]$Scenario){
  $expanded=foreach($line in Get-Content -LiteralPath './tests/phase-04.5E/01-reader-probe.sql'){
   if($line.StartsWith(':r ')){
    $include=$line.Substring(3).Trim()
    if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql')){throw "Unknown include: $include"}
    Get-Content -LiteralPath $include
   }else{$line}
  }
  $out=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -y 0 -w 65535 -v "CopyDirectory=$dir" "Scenario=$Scenario")
  $exit=$LASTEXITCODE
  $out | Write-Host
  if($exit -ne 0){throw "SQL probe failed: $Scenario ($exit)"}
  $clean=@($out | ForEach-Object {$_.Trim()})
  if($clean -cnotcontains 'MF_REPOSITORY_READ_ONLY PASS'){throw 'Repository check missing.'}
  $result=@($clean | Where-Object {$_.StartsWith('MF_READER_RESULT|')})
  if($result.Count -ne 1){throw 'Expected exactly one reader result.'}
  if($Scenario -eq 'BASELINE' -and $clean -cnotcontains 'MF_BASELINE_RESUME PASS'){throw 'Baseline check missing.'}
  $result[0]
 }
 # Guard before copying: only exact known fixture paths, no glob or delete.
 $original=@{}
 foreach($n in $names){$original[$n]=Get-Hash "$source/$n"}
 Invoke-Os @('mkdir','--',$dir)
 Invoke-Os @('mkdir','--',$hold)
 "MF_COPY_DIRECTORY|$dir"
 foreach($n in $names){
  Invoke-Os @('cp','--',"$source/$n","$dir/$n")
  if((Get-Hash "$dir/$n") -cne $original[$n]){throw 'Copy hash mismatch.'}
 }
 'MF01_FIXTURE_COPIED PASS'
 $inventory=@(Get-Inventory)
 if($inventory.Count -ne 3 -or (Get-CursorDecision $names[0] $inventory) -ne 'PRESENT_OBSERVED'){throw 'Unexpected baseline inventory.'}
 $baseline=Invoke-Probe 'BASELINE'
 "MF_BASELINE|$baseline"
 'MF02_BASELINE_CURSOR PASS'
 # Move the COPY out of the wildcard scope; restore even on failure.
 Invoke-Os @('mv','--',"$dir/$($names[0])","$hold/$($names[0])")
 try {
  $inventory=@(Get-Inventory)
  if($inventory.Count -ne 2 -or $inventory -ccontains $names[0] -or $inventory -cnotcontains $names[1] -or $inventory -cnotcontains $names[2]){throw 'Missing-file fixture invalid.'}
  'MF03_CHECKPOINT_COPY_ABSENT PASS'
  # Raw reader invocation is a research-only bypass, not the guarded import path.
  $raw=Invoke-Probe 'MISSING'
  "MF_RAW_MISSING_RESULT|$raw"
  'MF04_READER_BEHAVIOR_COLLECTED PASS'
  $decision=Get-CursorDecision $names[0] $inventory
  "MF_GUARD_DECISION|$decision"
  if($decision -cne 'BLOCKED_MISSING_CHECKPOINT_FILE'){throw 'Guard failed.'}
  # No reader call or writer call from the blocked branch.
  'MF05_FAIL_CLOSED_POLICY PASS'
 } finally {
  Invoke-Os @('mv','--',"$hold/$($names[0])","$dir/$($names[0])")
 }
 $inventory=@(Get-Inventory)
 if($inventory.Count -ne 3 -or (Get-CursorDecision $names[0] $inventory) -ne 'PRESENT_OBSERVED'){throw 'Restore failed.'}
 $restored=Invoke-Probe 'BASELINE'
 if($restored -cne $baseline){throw 'Restored baseline result differs.'}
 'MF06_RESTORED_CURSOR PASS'
 foreach($n in $names){
  if((Get-Hash "$source/$n") -cne $original[$n] -or (Get-Hash "$dir/$n") -cne $original[$n]){throw 'Original or restored copy changed.'}
 }
 'MF07_ORIGINAL_HASHES_UNCHANGED PASS'
 'MF08_REPOSITORY_PROTECTION PASS'
 "MF_EVIDENCE_RETAINED|$dir"
 'PHASE 04.5E PASS'
} finally {Pop-Location}
