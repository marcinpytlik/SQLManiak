# Run on RSAT host as an authorized lab administrator.
[CmdletBinding()]
param(
    [string]$DomainController = 'DC01.bank.local',
    [string]$SourceAccount = 'gMSA_SQL01',
    [string]$TargetAccount = 'gMSA_SQL02',
    [string]$LabUser = 'KerberosLabUser'
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory
$props = @('servicePrincipalName','msDS-AllowedToDelegateTo','msDS-SupportedEncryptionTypes','msDS-KeyVersionNumber','TrustedForDelegation','TrustedToAuthForDelegation','PrincipalsAllowedToDelegateToAccount')
foreach ($account in @($SourceAccount,$TargetAccount)) {
    Get-ADServiceAccount -Identity $account -Server $DomainController -Properties $props |
        Select-Object Name,SID,Enabled,ServicePrincipalName,'msDS-AllowedToDelegateTo','msDS-SupportedEncryptionTypes','msDS-KeyVersionNumber',TrustedForDelegation,TrustedToAuthForDelegation,PrincipalsAllowedToDelegateToAccount
}
Get-ADUser -Identity $LabUser -Server $DomainController -Properties AccountNotDelegated,pwdLastSet,'msDS-KeyVersionNumber' |
    Select-Object Name,SID,Enabled,AccountNotDelegated,pwdLastSet,'msDS-KeyVersionNumber'
Get-ADAccountAuthorizationGroup -Identity $LabUser -Server $DomainController |
    Select-Object Name,SID
# Never retrieve passwords, supplementalCredentials or ticket secrets.
