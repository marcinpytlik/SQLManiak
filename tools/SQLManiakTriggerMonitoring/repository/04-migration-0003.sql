-- Immutable after LAB acceptance. Phase 03.3, dedicated LAB only.
USE SQLManiakTriggerMonitoring;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51400,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL
 THROW 51401,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0)
 THROW 51402,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 51403,'Migration lock unavailable.',1;
 IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=1 AND MigrationName=N'Repository foundation')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2 AND MigrationName=N'Monitoring configuration and object identity')
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3))
 THROW 51404,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.Source',N'U') IS NULL THROW 51405,'Source table missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=3)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=3 AND MigrationName=N'XE blocks raw events and checkpoints')
   OR OBJECT_ID(N'monitoring.XeImportedBlock',N'U') IS NULL
   OR OBJECT_ID(N'monitoring.XeRawEvent',N'U') IS NULL
   OR OBJECT_ID(N'monitoring.XeCheckpoint',N'U') IS NULL
   OR NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(N'monitoring.XeCheckpoint') AND name=N'FK_XeCheckpoint_Block' AND is_disabled=0 AND is_not_trusted=0)
   OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'monitoring.XeImportedBlock') AND name=N'UQ_XeImportedBlock_Location' AND is_unique=1 AND is_disabled=0)
   THROW 51406,'Migration 0003 drift detected.',1;
 END
 ELSE
 BEGIN
  IF EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'XeImportedBlock',N'XeRawEvent',N'XeCheckpoint'))
   THROW 51407,'Partial migration or conflicting objects. Inspect before retry.',1;
  EXEC(N'CREATE TABLE monitoring.XeImportedBlock
(
 BlockId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_XeImportedBlock PRIMARY KEY,
 SourceId bigint NOT NULL CONSTRAINT FK_XeImportedBlock_Source REFERENCES monitoring.Source(SourceId),
 StreamGeneration uniqueidentifier NOT NULL,
 FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL,
 FileOffset bigint NOT NULL,
 EventCount bigint NOT NULL,
 ImportedUTC datetime2(7) NOT NULL CONSTRAINT DF_XeImportedBlock_UTC DEFAULT SYSUTCDATETIME(),
 CONSTRAINT CK_XeImportedBlock_File CHECK(LEN(FileName)>0),
 CONSTRAINT CK_XeImportedBlock_Offset CHECK(FileOffset>=0),
 CONSTRAINT CK_XeImportedBlock_Count CHECK(EventCount>0),
 CONSTRAINT UQ_XeImportedBlock_Location UNIQUE NONCLUSTERED(SourceId,StreamGeneration,FileName,FileOffset),
 CONSTRAINT UQ_XeImportedBlock_Identity UNIQUE NONCLUSTERED(SourceId,StreamGeneration,BlockId)
);
CREATE TABLE monitoring.XeRawEvent
(
 RawEventId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_XeRawEvent PRIMARY KEY,
 BlockId bigint NOT NULL CONSTRAINT FK_XeRawEvent_Block REFERENCES monitoring.XeImportedBlock(BlockId),
 EventTimestampUTC datetime2(7) NOT NULL,
 EventName nvarchar(256) NOT NULL,
 EventData nvarchar(max) NOT NULL,
 EventHash AS CONVERT(binary(32),HASHBYTES(''SHA2_256'',EventData)) PERSISTED,
 ImportedUTC datetime2(7) NOT NULL CONSTRAINT DF_XeRawEvent_UTC DEFAULT SYSUTCDATETIME(),
 CONSTRAINT CK_XeRawEvent_Name CHECK(LEN(EventName)>0),
 CONSTRAINT CK_XeRawEvent_Data CHECK(DATALENGTH(EventData)>0)
);
CREATE INDEX IX_XeRawEvent_Block ON monitoring.XeRawEvent(BlockId,RawEventId);
CREATE INDEX IX_XeRawEvent_Time ON monitoring.XeRawEvent(EventTimestampUTC,RawEventId);
CREATE TABLE monitoring.XeCheckpoint
(
 SourceId bigint NOT NULL,
 StreamGeneration uniqueidentifier NOT NULL,
 LastImportedBlockId bigint NOT NULL,
 UpdatedUTC datetime2(7) NOT NULL CONSTRAINT DF_XeCheckpoint_UTC DEFAULT SYSUTCDATETIME(),
 RowVersion rowversion NOT NULL,
 CONSTRAINT PK_XeCheckpoint PRIMARY KEY(SourceId,StreamGeneration),
 CONSTRAINT FK_XeCheckpoint_Block FOREIGN KEY(SourceId,StreamGeneration,LastImportedBlockId)
 REFERENCES monitoring.XeImportedBlock(SourceId,StreamGeneration,BlockId)
);
');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(3,N'XE blocks raw events and checkpoints');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
