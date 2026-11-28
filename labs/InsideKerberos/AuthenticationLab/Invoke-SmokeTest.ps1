param([string]$BaseUri='http://localhost:5080',
[ValidateSet('sql','service','delegate')][string]$Mode='sql',
[Parameter(Mandatory)][string]$ExpectedLogin,
[Parameter(Mandatory)][ValidateSet('SQL','KERBEROS','NTLM')][string]$ExpectedAuth,
[switch]$UseDefaultCredentials)
$ErrorActionPreference='Stop'
foreach ($pool in @('false','true')) {
    $request=@{Uri="$BaseUri/probe/$($Mode)?pooling=$pool";TimeoutSec=60}
    if ($UseDefaultCredentials) {$request.UseDefaultCredentials=$true}
    $r=Invoke-RestMethod @request
    if ($r.samples.Count -ne 3) {throw 'Expected three samples'}
    foreach ($s in $r.samples) {
        if ($s.values.OriginalLogin -ne $ExpectedLogin -or $s.values.AuthScheme -ne $ExpectedAuth) {throw 'Unexpected authentication'}
        if ($s.values.ProbeRows -ne 1 -or $s.values.CanInsert -ne 0) {throw 'Unexpected permissions or data'}
        if ($r.requestIdentity -ne $s.values.BusinessUser) {throw 'Business identity mismatch'}
    }
    [pscustomobject]@{Mode=$Mode;Pooling=$pool;Result='PASS'}
    $r.samples | ConvertTo-Json -Depth 6
}
