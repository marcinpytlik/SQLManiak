# Authentication Lab (.NET 10)

Isolated educational lab only. Three fixed profiles: sql (SQL login), service (process identity), delegate (authenticated Windows request identity). Local mode is loopback-only; domain mode requires Windows and Negotiate. Never expose publicly or use privileged SQL accounts.

## Setup

Install .NET 10 SDK. On a disposable SQL Server 2022 instance run setup/01-CreateLab.sql with sqlcmd -b; stop on errors. Create a dedicated SQL login AppSqlLogin10 with a strong generated password, map it to KerberosAuthLab10 and add it to LabReader. Mixed Mode and a trusted SQL TLS certificate are prerequisites.

From this directory in PowerShell, replace the server with your lab endpoint (certificate name must match):

~~~powershell
$secret=Read-Host 'Dedicated SQL password' -AsSecureString
$plain=[System.Net.NetworkCredential]::new('', $secret).Password
$b=[System.Data.Common.DbConnectionStringBuilder]::new()
$b['Server']='tcp:SQLB.firma.pl,1313'
$b['Database']='KerberosAuthLab10'
$b['User ID']='AppSqlLogin10'
$b['Password']=$plain
$b['Encrypt']='True'
$b['TrustServerCertificate']='False'
$env:ConnectionStrings__Sql=$b.ConnectionString
Remove-Variable secret,plain,b
try {
    dotnet build
    if ($LASTEXITCODE -ne 0) {throw 'Build failed'}
    dotnet run --no-build --no-launch-profile --urls http://localhost:5080
} finally {
    Remove-Item Env:\ConnectionStrings__Sql -ErrorAction SilentlyContinue
}
~~~

Open http://localhost:5080. In another shell run:

~~~powershell
./Invoke-SmokeTest.ps1 -ExpectedLogin AppSqlLogin10 -ExpectedAuth SQL
~~~

Local HTTP is loopback only; SQL still uses validated TLS. Local mode has no authenticated business user (NULL). Process environment is not a production vault.

## Domain mode

Use isolated Windows host A running as FIRMA\aplikacja. Configure HTTP SPN for the actual acceptor and SQL SPN on the actual SQL service principal. Map application and designated user/group to LabReader. Configure classic KCD only for the target SQL SPN per episodes 7–8. No unconstrained delegation. Set Lab__DomainMode=true and ConnectionStrings__Windows to an integrated encrypted string with certificate validation. Configure Kestrel HTTPS with a trusted lab certificate and bind the actual HTTPS endpoint; direct Negotiate connection, no arbitrary reverse proxy. Restrict access to designated lab users at network/host level.

~~~powershell
./Invoke-SmokeTest.ps1 -BaseUri https://aplikacja.firma.pl -Mode service -ExpectedLogin 'FIRMA\aplikacja' -ExpectedAuth KERBEROS -UseDefaultCredentials
./Invoke-SmokeTest.ps1 -BaseUri https://aplikacja.firma.pl -Mode delegate -ExpectedLogin 'FIRMA\marcin' -ExpectedAuth KERBEROS -UseDefaultCredentials
~~~

Expected results are not measurements. Protocol Transition, RBCD and Entra require distinct host/platform setup and are not implemented as selectable profiles.

## Pooling and cleanup

Compare three logical opens with pooling on/off using session ID, ClientConnectionId and openMs. Reuse is not guaranteed. Run setup/02-Inspect.sql as DBA (VIEW SERVER PERFORMANCE STATE on SQL 2022). CanInsert is a permission check, not an actual INSERT test. SESSION_CONTEXT reflects application identity, not SQL authentication. Stop the app, remove process secrets, and manually remove only dedicated lab database/logins after verifying ownership. No automatic DROP.

Build and smoke execution pending local verification.
