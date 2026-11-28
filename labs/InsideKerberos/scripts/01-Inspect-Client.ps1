# Read-only diagnostics; run as the lab user on DEVELOPER.
[CmdletBinding()]
param(
    [string]$Domain = 'firma.pl',
    [string]$SqlA = 'SQLA.firma.pl',
    [string]$SqlB = 'SQLB.firma.pl',
    [int]$PortA = 1313,
    [int]$PortB = 1313
)
$ErrorActionPreference = 'Stop'
whoami /user
whoami /groups
nltest "/dsgetdc:$Domain"
Resolve-DnsName -Type SRV "_kerberos._tcp.$Domain"
w32tm /query /status
klist tgt
klist
foreach ($target in @(@{HostName=$SqlA;Port=$PortA},@{HostName=$SqlB;Port=$PortB})) {
    Resolve-DnsName $target.HostName
    Test-NetConnection -ComputerName $target.HostName -Port $target.Port |
        Select-Object ComputerName,RemoteAddress,RemotePort,TcpTestSucceeded
}
# No cache purge or changes to credentials.
