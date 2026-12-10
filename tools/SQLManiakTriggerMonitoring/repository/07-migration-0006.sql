-- Phase 04.2, dedicated LAB only. Existing history is not silently adopted.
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
IF @@TRANCOUNT<>0 THROW 52000,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 52001,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 52002,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 52003,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6))
 THROW 52004,'Unexpected migration history.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=6)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=6 AND MigrationName=N'XE stream identity and cursor resolution')
   OR OBJECT_ID(N'monitoring.XeStream',N'U') IS NULL OR OBJECT_ID(N'monitoring.RegisterXeStream',N'P') IS NULL OR OBJECT_ID(N'monitoring.ResolveXeCursor',N'P') IS NULL
   OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'monitoring.XeStream') AND name=N'UX_XeStream_Active' AND is_unique=1 AND has_filter=1 AND is_disabled=0)
   OR NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(N'monitoring.XeImportedBlock') AND name=N'FK_XeImportedBlock_Stream' AND is_disabled=0 AND is_not_trusted=0)
   THROW 52005,'Migration 0006 drift detected.',1;
 END
 ELSE
 BEGIN
  IF EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'XeStream',N'RegisterXeStream',N'ResolveXeCursor',N'FK_XeImportedBlock_Stream'))
   THROW 52006,'Partial migration or conflicting objects.',1;
  IF EXISTS(SELECT 1 FROM monitoring.XeImportedBlock) OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint)
   THROW 52007,'Legacy imported data exists. Explicit stream adoption required.',1;
  EXEC(N'CREATE TABLE monitoring.XeStream
(
 SourceId bigint NOT NULL CONSTRAINT FK_XeStream_Source REFERENCES monitoring.Source(SourceId),
 StreamGeneration uniqueidentifier NOT NULL CONSTRAINT DF_XeStream_Generation DEFAULT NEWID(),
 SessionName sysname COLLATE Latin1_General_100_BIN2 NOT NULL,
 XelPath nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL,
 CreatedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 ClosedUTC datetime2(7) NULL,
 CloseReason nvarchar(2048) NULL,
 CONSTRAINT PK_XeStream PRIMARY KEY(SourceId,StreamGeneration),
 CONSTRAINT CK_XeStream_Names CHECK(LEN(SessionName)>0 AND LEN(XelPath)>0),
 CONSTRAINT CK_XeStream_Close CHECK((ClosedUTC IS NULL AND CloseReason IS NULL) OR (ClosedUTC IS NOT NULL AND ClosedUTC>=CreatedUTC AND CloseReason IS NOT NULL AND LEN(CloseReason)>0))
);
CREATE UNIQUE INDEX UX_XeStream_Active ON monitoring.XeStream(SourceId) WHERE ClosedUTC IS NULL;
ALTER TABLE monitoring.XeImportedBlock WITH CHECK ADD CONSTRAINT FK_XeImportedBlock_Stream FOREIGN KEY(SourceId,StreamGeneration) REFERENCES monitoring.XeStream(SourceId,StreamGeneration);
');
  EXEC(N'CREATE PROCEDURE monitoring.RegisterXeStream
 @SourceId bigint,
 @SessionName sysname,
 @XelPath nvarchar(260),
 @StreamGeneration uniqueidentifier OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET @StreamGeneration=NULL;
 IF @@TRANCOUNT<>0 THROW 52010,''Independent registration required.'',1;
 IF @SourceId IS NULL OR @SessionName IS NULL OR LEN(@SessionName)=0 OR @XelPath IS NULL OR LEN(@XelPath)=0 THROW 52011,''Invalid stream configuration.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@oldSession sysname,@oldPath nvarchar(260),@generation uniqueidentifier;
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 52012,''Stream registration lock unavailable.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND IsEnabled=1) THROW 52013,''Source missing or disabled.'',1;
  SELECT @generation=StreamGeneration,@oldSession=SessionName,@oldPath=XelPath FROM monitoring.XeStream WHERE SourceId=@SourceId AND ClosedUTC IS NULL;
  IF @generation IS NOT NULL AND (@oldSession COLLATE Latin1_General_100_BIN2<>@SessionName COLLATE Latin1_General_100_BIN2 OR @oldPath COLLATE Latin1_General_100_BIN2<>@XelPath COLLATE Latin1_General_100_BIN2)
   THROW 52014,''Active stream configuration differs. Explicit lifecycle decision required.'',1;
  IF @generation IS NULL
  BEGIN
   IF EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@SourceId) THROW 52015,''Closed stream history exists. Explicit generation transition required.'',1;
   SET @generation=NEWID();
   INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath) VALUES(@SourceId,@generation,@SessionName,@XelPath);
  END;
  COMMIT;
  SET @StreamGeneration=@generation;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;
');
  EXEC(N'CREATE PROCEDURE monitoring.ResolveXeCursor
 @SourceId bigint,
 @StreamGeneration uniqueidentifier,
 @XelPath nvarchar(260) OUTPUT,
 @InitialFile nvarchar(260) OUTPUT,
 @InitialOffset bigint OUTPUT,
 @LastImportedBlockId bigint OUTPUT,
 @CheckpointVersion binary(8) OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 SET @XelPath=NULL; SET @InitialFile=NULL; SET @InitialOffset=NULL;
 SET @LastImportedBlockId=NULL; SET @CheckpointVersion=NULL;
 -- One statement reads a consistent logical join; future importer must hold source serialization.
 SELECT @XelPath=s.XelPath,@InitialFile=b.FileName,@InitialOffset=b.FileOffset,
 @LastImportedBlockId=c.LastImportedBlockId,@CheckpointVersion=c.RowVersion
 FROM monitoring.XeStream s JOIN monitoring.Source src ON src.SourceId=s.SourceId
 LEFT JOIN monitoring.XeCheckpoint c ON c.SourceId=s.SourceId AND c.StreamGeneration=s.StreamGeneration
 LEFT JOIN monitoring.XeImportedBlock b ON b.SourceId=c.SourceId AND b.StreamGeneration=c.StreamGeneration AND b.BlockId=c.LastImportedBlockId
 WHERE s.SourceId=@SourceId AND s.StreamGeneration=@StreamGeneration AND s.ClosedUTC IS NULL AND src.IsEnabled=1;
 IF @XelPath IS NULL THROW 52020,''Active stream missing or disabled.'',1;
 IF @LastImportedBlockId IS NOT NULL AND (@InitialFile IS NULL OR @InitialOffset IS NULL) THROW 52021,''Invalid checkpoint reference.'',1;
 IF @LastImportedBlockId IS NULL AND EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration)
  THROW 52022,''Blocks exist without checkpoint; refusing silent bootstrap.'',1;
END;
');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(6,N'XE stream identity and cursor resolution');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
