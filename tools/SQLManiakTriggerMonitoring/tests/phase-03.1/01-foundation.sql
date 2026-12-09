USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF SCHEMA_ID(N'monitoring') IS NULL THROW 51100, 'Missing schema.', 1;
IF OBJECT_ID(N'monitoring.SchemaVersion',N'U') IS NULL THROW 51101, 'Missing ledger.', 1;
IF (SELECT COUNT_BIG(*) FROM monitoring.SchemaVersion)<>1
    THROW 51102, 'Unexpected ledger count.', 1;
IF NOT EXISTS (SELECT 1 FROM monitoring.SchemaVersion
    WHERE MigrationVersion=1 AND MigrationName=N'Repository foundation'
      AND AppliedUTC<=SYSUTCDATETIME() AND LEN(AppliedBy)>0)
    THROW 51103, 'Invalid baseline migration.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.key_constraints
    WHERE parent_object_id=OBJECT_ID(N'monitoring.SchemaVersion') AND type='PK')
    THROW 51104, 'Missing primary key.', 1;
IF (SELECT COUNT(*) FROM sys.check_constraints
    WHERE parent_object_id=OBJECT_ID(N'monitoring.SchemaVersion')
      AND is_disabled=0 AND is_not_trusted=0
      AND name IN(N'CK_SchemaVersion_Positive',N'CK_SchemaVersion_Name'))<>2
    THROW 51105, 'Missing trusted checks.', 1;
SELECT N'FOUNDATION' AS TestName,N'PASS' AS Result;
SELECT * FROM monitoring.SchemaVersion;
GO
