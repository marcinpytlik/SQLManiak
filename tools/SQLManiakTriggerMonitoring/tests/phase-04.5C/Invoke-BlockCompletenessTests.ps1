[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 $expanded=foreach($line in Get-Content -LiteralPath './tests/phase-04.5C/01-block-observation.sql'){
  if($line.StartsWith(':r ')){
   $include=$line.Substring(3).Trim()
   if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql')){throw "Unknown include: $include"}
   Get-Content -LiteralPath $include
  }else{$line}
 }
 $sql=@($expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -y 0 -w 65535)
 $exit=$LASTEXITCODE
 $sql | Write-Output
 if($exit -ne 0){throw "Block observation failed: $exit"}
 $clean=@($sql | ForEach-Object {$_.Trim()})
 foreach($marker in @('BC01_ACTIVE_PATH_STABLE PASS','BC02_THREE_MATERIALIZED_READS PASS','BC03_EXACT_MULTISET_COMPARISON PASS','BC04_ACTIVE_TAIL_DEFERRED PASS','BC05_CANDIDATE_POLICY PASS','BC06_REPOSITORY_PROTECTION PASS','BC_COMPLETENESS UNPROVEN','BC_RUNTIME_CONTINUITY UNCERTAIN')){
  if($clean -cnotcontains $marker){throw "Missing marker: $marker"}
 }
 if($clean -ccontains 'BC_NON_TAIL_MUTATION OBSERVED'){throw 'Contrary evidence: non-tail block mutation observed; investigate before acceptance.'}
 'PHASE 04.5C PASS'
} finally {Pop-Location}
