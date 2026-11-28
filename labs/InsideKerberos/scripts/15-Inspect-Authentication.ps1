Resolve-DnsName SQLB.firma.pl
Test-NetConnection SQLB.firma.pl -Port 1313
setspn -Q MSSQLSvc/SQLB.firma.pl:1313
klist
