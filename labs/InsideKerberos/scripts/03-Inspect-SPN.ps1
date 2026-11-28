[CmdletBinding()]
param(
    [string]$SqlA = 'SQLA.firma.pl',
    [string]$SqlB = 'SQLB.firma.pl',
    [int]$PortA = 1313,
    [int]$PortB = 1313,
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
