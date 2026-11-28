-- Dedicated disposable instance only. Run with sqlcmd -b.
USE master;
GO
IF DB_ID(N'KerberosAuthLab10') IS NOT NULL
    THROW 51000, 'KerberosAuthLab10 already exists; stop.', 1;
EXEC(N'CREATE DATABASE KerberosAuthLab10');
EXEC(N'USE KerberosAuthLab10;
CREATE TABLE dbo.Probe (Id int NOT NULL PRIMARY KEY, Note nvarchar(100) NOT NULL);
INSERT dbo.Probe VALUES (1,N''Authentication lab'');
CREATE ROLE LabReader;
GRANT SELECT ON OBJECT::dbo.Probe TO LabReader;
DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.Probe TO LabReader;');
GO
-- Create dedicated logins separately and map to LabReader per README.
