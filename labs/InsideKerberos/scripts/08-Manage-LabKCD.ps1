# Lab only. Read-only by default; Apply and Rollback require explicit confirmation.
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidateSet('Inspect','Apply','Rollback')][string]$Mode = 'Inspect',
    [string]$DomainController = 'DC01.bank.local',
    [string]$SourceAccount = 'gMSA_SQL01',
    [string]$TargetAccount = 'gMSA_SQL02',
    [string]$TargetSpn = 'MSSQLSvc/SQLB.bank.local:1530',
    [string]$StatePath = (Join-Path $PWD 'inside-kerberos-kcd-state.json'),
    [switch]$LabOnly
)
$ErrorActionPreference='Stop'
Import-Module ActiveDirectory
$domain = Get-ADDomain -Server $DomainController
if ($domain.DNSRoot -ne 'bank.local') { throw 'Only the documented lab domain is supported.' }
$props = @('msDS-AllowedToDelegateTo','TrustedForDelegation','TrustedToAuthForDelegation','ServicePrincipalName','PrincipalsAllowedToDelegateToAccount')
$a = Get-ADServiceAccount $SourceAccount -Server $DomainController -Properties $props
$b = Get-ADServiceAccount $TargetAccount -Server $DomainController -Properties $props
$allowed = @($a.'msDS-AllowedToDelegateTo' | Where-Object { $_ })
[pscustomobject]@{Source=$a.Name;Target=$b.Name;Allowed=$allowed -join ';';TargetSpn=$TargetSpn;Unconstrained=$a.TrustedForDelegation;ProtocolTransition=$a.TrustedToAuthForDelegation}
if ($Mode -eq 'Inspect') { return }
if (-not $LabOnly) { throw 'Specify -LabOnly only in an isolated lab.' }
if ($a.TrustedForDelegation -or $a.TrustedToAuthForDelegation) { throw 'Unexpected delegation flags.' }
if ($b.ServicePrincipalName -notcontains $TargetSpn) { throw 'Target SPN does not belong to target account.' }
if ($a.ObjectGUID -eq $b.ObjectGUID) { throw 'Source and target must differ.' }
if ($Mode -eq 'Apply') {
    if (Test-Path -LiteralPath $StatePath) { throw 'State file already exists; inspect before retrying.' }
    if ($allowed -contains $TargetSpn) { throw 'SPN already allowed; no change made.' }
    if ($allowed.Count -ne 0 -or @($b.PrincipalsAllowedToDelegateToAccount | Where-Object {$_}).Count -ne 0) { throw 'Expected clean dedicated lab delegation configuration.' }
    if ($PSCmdlet.ShouldProcess($a.DistinguishedName,"Add KCD target $TargetSpn")) {
        # Create recovery intent first; preserve it even if AD write fails.
        $state = [pscustomobject]@{Domain=$domain.DNSRoot;DC=$DomainController;SourceGuid=$a.ObjectGUID.ToString();TargetGuid=$b.ObjectGUID.ToString();SPN=$TargetSpn;PreviouslyPresent=$false}
        $state | ConvertTo-Json | Out-File -LiteralPath $StatePath -Encoding utf8 -NoClobber
        Set-ADServiceAccount -Identity $a.ObjectGUID -Server $DomainController -Add @{'msDS-AllowedToDelegateTo'=$TargetSpn}
    }
} else {
    $s=Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
    if ($s.Domain -ne $domain.DNSRoot -or $s.DC -ne $DomainController -or $s.SourceGuid -ne $a.ObjectGUID.ToString() -or $s.TargetGuid -ne $b.ObjectGUID.ToString() -or $s.SPN -ne $TargetSpn -or $s.PreviouslyPresent -ne $false) { throw 'State mismatch.' }
    if ($allowed -notcontains $TargetSpn) { Write-Warning 'Value absent; inspect state file manually.'; return }
    if ($PSCmdlet.ShouldProcess($a.DistinguishedName,"Remove only $TargetSpn")) {
        Set-ADServiceAccount -Identity $a.ObjectGUID -Server $DomainController -Remove @{'msDS-AllowedToDelegateTo'=$TargetSpn}
        Write-Host 'Rollback submitted; retain state file as evidence and verify replication.'
    }
}
Get-ADServiceAccount -Identity $a.ObjectGUID -Server $DomainController -Properties 'msDS-AllowedToDelegateTo' |
    Select-Object Name,'msDS-AllowedToDelegateTo'
