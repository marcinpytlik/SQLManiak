-- SQLCMD mode, SQL A only. Requires installed MSOLEDBSQL and trusted TLS.
:setvar ExpectedServer "REPLACE_WITH_EXACT_SERVER_NAME"
:ON ERROR EXIT
USE master;
IF CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) <> N'$(ExpectedServer)'
    THROW 51010,'Wrong SQL instance.',1;
IF EXISTS(SELECT 1 FROM sys.servers WHERE name=N'KERBEROS_LAB_B')
    THROW 51011,'Linked server already exists.',1;
EXEC sys.sp_addlinkedserver @server=N'KERBEROS_LAB_B', @srvproduct=N'',
    @provider=N'MSOLEDBSQL', @datasrc=N'SQLB.firma.pl,1313',
    @provstr=N'Encrypt=Mandatory;TrustServerCertificate=No;';
-- Remove default all-login mapping; allow only the dedicated lab user's login.
EXEC sys.sp_droplinkedsrvlogin @rmtsrvname=N'KERBEROS_LAB_B', @locallogin=NULL;
-- SQL requires an explicit local server login for per-login mapping.
IF SUSER_ID(N'FIRMA\KerberosLabUser') IS NOT NULL
    THROW 51012,'Individual login exists: inspect manually.',1;
CREATE LOGIN [FIRMA\KerberosLabUser] FROM WINDOWS;
EXEC sys.sp_addlinkedsrvlogin @rmtsrvname=N'KERBEROS_LAB_B',
    @useself=N'True', @locallogin=N'FIRMA\KerberosLabUser';
EXEC sys.sp_serveroption @server=N'KERBEROS_LAB_B', @optname=N'data access', @optvalue=N'true';
-- This intentionally adds an individual login only on A for the mapping test.
-- Run group-only authorization lab before this step.
