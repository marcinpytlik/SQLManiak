-- Phase 03.1; dedicated LAB only. Run using sqlcmd -b.
USE master;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
IF @@TRANCOUNT <> 0 THROW 51001, 'Run outside a user transaction.', 1;
IF TRY_CONVERT(int, SERVERPROPERTY('ProductMajorVersion')) <> 16
    THROW 51002, 'Phase 03.1 requires SQL Server 2022 (major 16).', 1;
IF DB_ID(N'TriggerMonitoringLab') IS NULL
    THROW 51003, 'Dedicated LAB marker database is missing.', 1;
DECLARE @LockResult int;
EXEC @LockResult = sys.sp_getapplock
    @Resource=N'SQLManiakTriggerMonitoring:bootstrap',
    @LockMode=N'Exclusive', @LockOwner=N'Session', @LockTimeout=10000;
IF @LockResult < 0 THROW 51004, 'Cannot acquire bootstrap lock.', 1;
BEGIN TRY
    IF DB_ID(N'SQLManiakTriggerMonitoring') IS NULL
        EXEC(N'CREATE DATABASE [SQLManiakTriggerMonitoring];');
    IF NOT EXISTS (SELECT 1 FROM sys.databases
        WHERE name=N'SQLManiakTriggerMonitoring' AND state=0
          AND is_read_only=0 AND compatibility_level=160)
        THROW 51005, 'Repository must be ONLINE, writable and compatibility 160.', 1;
    EXEC sys.sp_releaseapplock
        @Resource=N'SQLManiakTriggerMonitoring:bootstrap', @LockOwner=N'Session';
END TRY
BEGIN CATCH
    EXEC sys.sp_releaseapplock
        @Resource=N'SQLManiakTriggerMonitoring:bootstrap', @LockOwner=N'Session';
    THROW;
END CATCH;
SELECT name,state_desc,compatibility_level,recovery_model_desc
FROM sys.databases WHERE name=N'SQLManiakTriggerMonitoring';
GO
