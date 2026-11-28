# Read-only diagnostics; run as the lab user on DEVELOPER.
[CmdletBinding()]
param(
    [string]$Domain = 'bank.local',
    [string]$SqlA = 'SQLA.bank.local',
    [string]$SqlB = 'SQLB.bank.local',
    [int]$PortA = 1520,
    [int]$PortB = 1530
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
