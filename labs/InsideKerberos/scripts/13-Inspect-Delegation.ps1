setspn -Q HTTP/aplikacja.firma.pl
setspn -Q MSSQLSvc/SQLB.firma.pl:1313
Get-ADUser aplikacja -Properties ServicePrincipalName,msDS-AllowedToDelegateTo,TrustedForDelegation,TrustedToAuthForDelegation |
    Select-Object Name,ServicePrincipalName,msDS-AllowedToDelegateTo,TrustedForDelegation,TrustedToAuthForDelegation
Get-ADServiceAccount gMSA_SQL02 -Properties PrincipalsAllowedToDelegateToAccount |
    Select-Object Name,PrincipalsAllowedToDelegateToAccount
Get-ADUser marcin -Properties AccountNotDelegated |
    Select-Object Name,AccountNotDelegated
Get-ADAccountAuthorizationGroup -Identity marcin |
    Select-Object Name,SID
