-- SQLCMD mode. Run on A and B separately as an authorized administrator.
-- Refuses to run unless expected instance name matches exactly.
:setvar ExpectedServer "REPLACE_WITH_EXACT_SERVER_NAME"
:ON ERROR EXIT
USE master;
SET NOCOUNT ON;
IF CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) <> N'$(ExpectedServer)'
    THROW 51000,'Wrong SQL instance.',1;
IF DB_ID(N'KerberosLab') IS NOT NULL OR SUSER_ID(N'FIRMA\KerberosLabReaders') IS NOT NULL
    THROW 51001,'Existing lab objects: stop and inspect.',1;
CREATE LOGIN [FIRMA\KerberosLabReaders] FROM WINDOWS;
CREATE DATABASE KerberosLab;
GO
USE KerberosLab;
EXEC sys.sp_addextendedproperty @name=N'InsideKerberosLab', @value=N'Phase3';
CREATE USER [FIRMA\KerberosLabReaders] FOR LOGIN [FIRMA\KerberosLabReaders];
CREATE TABLE dbo.Probe(Id int NOT NULL PRIMARY KEY);
INSERT dbo.Probe VALUES(1);
GRANT SELECT ON dbo.Probe TO [FIRMA\KerberosLabReaders];
GO
-- If setup fails halfway, inspect created objects manually before retrying.
