[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 # Expand a restricted set of SQLCMD includes on the host. SQLCMD runs in Linux.
 function Invoke-Test([string]$Path) {
  $lines=Get-Content -LiteralPath $Path
  $expanded=foreach($line in $lines){
   if($line.StartsWith(':r ')){
    $include=$line.Substring(3).Trim()
    if($include -notin @('importer/00-stage.sql','importer/01-xel-reader.sql','importer/02-block-summary.sql')){throw "Unknown include: $include"}
    Get-Content -LiteralPath $include
   } else { $line }
  }
  $expanded | docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
  if($LASTEXITCODE -ne 0){throw "SQL file failed: $Path (exit $LASTEXITCODE)"}
 }
 foreach($p in @('01-live-reader.sql','02-synthetic-stage.sql','03-reader-negative.sql')){
  Invoke-Test (Join-Path './tests/phase-04.1' $p)
 }
 'PHASE 04.1 PASS'
} finally {Pop-Location}
