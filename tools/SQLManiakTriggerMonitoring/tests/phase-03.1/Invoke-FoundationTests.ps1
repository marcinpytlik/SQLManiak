# Run from any location with Docker Compose and the existing LAB running.
# Requires TRIGGER_LAB_PASSWORD for compose interpolation, never prints it.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
Push-Location $root
try {
    function Invoke-SqlFile([string]$Path) {
        Get-Content -LiteralPath $Path -Raw |
            docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -b -W -w 250
        if ($LASTEXITCODE -ne 0) { throw "SQL file failed: $Path (exit $LASTEXITCODE)" }
    }
    function Get-LedgerFingerprint {
        $query = "SET NOCOUNT ON; SELECT CONCAT(MigrationVersion,'|',MigrationName,'|',CONVERT(varchar(33),AppliedUTC,126),'|',AppliedBy) FROM monitoring.SchemaVersion ORDER BY MigrationVersion;"
        $output = docker compose exec -T sql /bin/bash -c 'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd "$@"' bash -S localhost -U sa -C -b -h -1 -W -w 65535 -d SQLManiakTriggerMonitoring -Q $query
        if ($LASTEXITCODE -ne 0) { throw 'Ledger read failed.' }
        return (($output | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n")
    }
    Invoke-SqlFile './repository/01-create-database.sql'
    Invoke-SqlFile './repository/02-migration-0001.sql'
    Invoke-SqlFile './tests/phase-03.1/01-foundation.sql'
    $before = Get-LedgerFingerprint
    Invoke-SqlFile './repository/01-create-database.sql'
    Invoke-SqlFile './repository/02-migration-0001.sql'
    $after = Get-LedgerFingerprint
    if ([string]::IsNullOrWhiteSpace($before) -or $before -cne $after) {
        throw 'Migration replay changed ledger.'
    }
    Write-Output 'REPLAY PASS'
    Invoke-SqlFile './tests/phase-03.1/02-negative.sql'
    if ((Get-LedgerFingerprint) -cne $before) { throw 'Negative tests changed ledger.' }
    Invoke-SqlFile './tests/phase-03.1/01-foundation.sql'
    Write-Output 'PHASE 03.1 PASS'
}
finally {
    Pop-Location
}
