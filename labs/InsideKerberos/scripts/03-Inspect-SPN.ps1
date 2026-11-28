[CmdletBinding()]
param(
    [string]$SqlA = 'SQLA.bank.local',
    [string]$SqlB = 'SQLB.bank.local',
    [int]$PortA = 1520,
    [int]$PortB = 1530,
    [switch]$RequestTicketA
)
$ErrorActionPreference = 'Stop'
foreach ($spn in @("MSSQLSvc/$($SqlA):$PortA","MSSQLSvc/$($SqlB):$PortB")) {
    Write-Host "SPN: $spn"
    setspn -Q $spn
}
if ($RequestTicketA) {
    klist get "MSSQLSvc/$($SqlA):$PortA"
    if ($LASTEXITCODE -ne 0) { throw 'Ticket request failed.' }
}
klist
# RequestTicketA is optional: it changes only the current logon ticket cache.
