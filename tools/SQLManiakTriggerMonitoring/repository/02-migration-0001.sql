-- Immutable migration 0001. Dedicated LAB only.
USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET IMPLICIT_TRANSACTIONS OFF;
IF @@TRANCOUNT <> 0 THROW 51010, 'Run outside a user transaction.', 1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion')) <> 16
    OR DB_ID(N'TriggerMonitoringLab') IS NULL
    THROW 51011, 'SQL Server 2022 LAB required.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE database_id=DB_ID()
    AND compatibility_level=160 AND is_read_only=0 AND state=0)
    THROW 51012, 'Invalid repository database settings.', 1;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @LockResult int;
    EXEC @LockResult=sys.sp_getapplock
        @Resource=N'SQLManiakTriggerMonitoring:migration',
        @LockMode=N'Exclusive', @LockOwner=N'Transaction', @LockTimeout=10000;
    IF @LockResult < 0 THROW 51013, 'Cannot acquire migration lock.', 1;

    IF SCHEMA_ID(N'monitoring') IS NULL
    BEGIN
        -- Refuse adoption of an existing nonempty database.
        IF EXISTS (SELECT 1 FROM sys.objects WHERE is_ms_shipped=0)
            THROW 51014, 'Refusing to adopt a nonempty repository database.', 1;
        EXEC(N'CREATE SCHEMA monitoring AUTHORIZATION dbo;');
        CREATE TABLE monitoring.SchemaVersion
        (
            MigrationVersion int NOT NULL,
            MigrationName nvarchar(200) NOT NULL,
            AppliedUTC datetime2(7) NOT NULL
                CONSTRAINT DF_SchemaVersion_AppliedUTC DEFAULT SYSUTCDATETIME(),
            AppliedBy sysname NOT NULL
                CONSTRAINT DF_SchemaVersion_AppliedBy DEFAULT ORIGINAL_LOGIN(),
            CONSTRAINT PK_SchemaVersion PRIMARY KEY (MigrationVersion),
            CONSTRAINT CK_SchemaVersion_Positive CHECK (MigrationVersion > 0),
            CONSTRAINT CK_SchemaVersion_Name CHECK (LEN(MigrationName) > 0)
        );
        INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName)
        VALUES(1,N'Repository foundation');
    END
    ELSE
    BEGIN
        IF OBJECT_ID(N'monitoring.SchemaVersion',N'U') IS NULL
            THROW 51015, 'Existing monitoring schema has no migration ledger.', 1;
        -- Dynamic batch avoids compile-time resolution against a missing ledger.
        EXEC sys.sp_executesql N'
            IF NOT EXISTS (SELECT 1 FROM monitoring.SchemaVersion
                WHERE MigrationVersion=1 AND MigrationName=N''Repository foundation'')
                THROW 51016, ''Migration 0001 missing or mismatched.'', 1;
            IF EXISTS (SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion<>1)
                THROW 51017, ''Unexpected migration version; use matching installer.'', 1;
        ';
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy
FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
