-- Run manually as DBA on a disposable instance only. No existing DB is modified.
USE master;
GO
IF DB_ID(N'KerberosAuthLab10') IS NOT NULL
    THROW 51000, 'KerberosAuthLab10 already exists; stop.', 1;
-- sqlcmd must use -b so an error in the guard stops subsequent batches.
EXEC(N'CREATE DATABASE KerberosAuthLab10');
GO
USE KerberosAuthLab10;
GO
CREATE TABLE dbo.Probe (Id int NOT NULL PRIMARY KEY, Note nvarchar(100) NOT NULL);
INSERT dbo.Probe VALUES (1,N'Authentication lab');
CREATE ROLE LabReader;
GRANT SELECT ON OBJECT::dbo.Probe TO LabReader;
DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.Probe TO LabReader;
GO
-- Create a dedicated SQL login separately using a secure generated password.
-- Create dedicated Windows logins/groups separately in the isolated domain.
-- Map each approved login individually, e.g.:
-- CREATE USER [AppSqlLogin10] FOR LOGIN [AppSqlLogin10];
-- ALTER ROLE LabReader ADD MEMBER [AppSqlLogin10];
-- Do not use sa or sysadmin for application probes.
