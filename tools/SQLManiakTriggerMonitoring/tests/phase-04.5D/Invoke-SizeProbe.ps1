[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
 Get-Content -LiteralPath './tests/phase-04.5D/02-size-probe.sql' -Raw |
  docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -I -b -W -w 250
 if($LASTEXITCODE -ne 0){throw 'Size probe failed; inspect retained definitions.'}
} finally {Pop-Location}
