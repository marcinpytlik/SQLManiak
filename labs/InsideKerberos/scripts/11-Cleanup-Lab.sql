-- SQLCMD mode. Destructive: only after manual verification that all objects are lab-owned.
:setvar ExpectedServer "REPLACE_WITH_EXACT_SERVER_NAME"
:setvar ConfirmCleanup "NO"
:setvar SourceInstance "NO"
:ON ERROR EXIT
USE master;
IF N'$(ConfirmCleanup)' <> N'YES' THROW 51030,'Explicit cleanup confirmation required.',1;
IF CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) <> N'$(ExpectedServer)'
    THROW 51031,'Wrong SQL instance.',1;
IF DB_ID(N'KerberosLab') IS NULL THROW 51032,'Lab database missing.',1;
IF NOT EXISTS(SELECT 1 FROM KerberosLab.sys.extended_properties WHERE class=0 AND name=N'InsideKerberosLab' AND CONVERT(nvarchar(128),value)=N'Phase3')
    THROW 51033,'Lab ownership marker missing.',1;
IF EXISTS(SELECT 1 FROM sys.dm_exec_sessions WHERE database_id=DB_ID(N'KerberosLab') AND session_id<>@@SPID)
    THROW 51034,'Close lab sessions first.',1;
IF N'$(SourceInstance)'=N'YES'
BEGIN
    IF EXISTS(SELECT 1 FROM sys.servers WHERE name=N'KERBEROS_LAB_B' AND data_source<>N'SQLB.firma.pl,1313')
        THROW 51035,'Unexpected linked server destination.',1;
    IF EXISTS(SELECT 1 FROM sys.servers WHERE name=N'KERBEROS_LAB_B')
        EXEC sys.sp_dropserver @server=N'KERBEROS_LAB_B',@droplogins=N'droplogins';
    -- Operator must confirm this individual login was created by script 07.
    IF SUSER_ID(N'FIRMA\KerberosLabUser') IS NOT NULL DROP LOGIN [FIRMA\KerberosLabUser];
END;
DROP DATABASE KerberosLab;
IF SUSER_ID(N'FIRMA\KerberosLabReaders') IS NOT NULL DROP LOGIN [FIRMA\KerberosLabReaders];
