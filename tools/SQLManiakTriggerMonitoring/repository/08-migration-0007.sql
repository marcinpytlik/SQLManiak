-- Phase 04.3, LAB only.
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
IF @@TRANCOUNT<>0 THROW 52100,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 52101,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 52102,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 52103,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7))
 THROW 52104,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.XeStream',N'U') IS NULL OR OBJECT_ID(N'monitoring.ResolveXeCursor',N'P') IS NULL THROW 52105,'Prerequisite missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=7)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=7 AND MigrationName=N'Transactional XE block writer')
   OR OBJECT_ID(N'monitoring.ImportXeBlock',N'P') IS NULL
   OR NOT EXISTS(SELECT 1 FROM sys.sql_modules WHERE object_id=OBJECT_ID(N'monitoring.ImportXeBlock') AND uses_ansi_nulls=1 AND uses_quoted_identifier=1)
   THROW 52106,'Migration 0007 drift detected.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.ImportXeBlock') IS NOT NULL THROW 52107,'Conflicting writer object.',1;
  EXEC(N'CREATE PROCEDURE monitoring.ImportXeBlock
 @SourceId bigint,
 @StreamGeneration uniqueidentifier,
 @FileName nvarchar(260),
 @FileOffset bigint,
 @ExpectedEventCount bigint,
 @ExpectedBlockId bigint,
 @ExpectedCheckpointVersion binary(8),
 @NewBlockId bigint OUTPUT,
 @NewCheckpointVersion binary(8) OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 52110,''Independent transaction required.'',1;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET @NewBlockId=NULL; SET @NewCheckpointVersion=NULL;
 IF @SourceId IS NULL OR @StreamGeneration IS NULL OR @FileName IS NULL OR LEN(@FileName)=0 OR @FileOffset IS NULL OR @FileOffset<0 OR @ExpectedEventCount IS NULL OR @ExpectedEventCount<=0
 THROW 52111,''Invalid block arguments.'',1;
 IF (@ExpectedBlockId IS NULL AND @ExpectedCheckpointVersion IS NOT NULL) OR (@ExpectedBlockId IS NOT NULL AND @ExpectedCheckpointVersion IS NULL)
 THROW 52112,''Expected checkpoint pair required.'',1;
 IF OBJECT_ID(''tempdb..#XeStage'') IS NULL THROW 52113,''Caller staging required.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@path nvarchar(260),@oldFile nvarchar(260),@oldOffset bigint,@oldBlock bigint,@oldVersion binary(8),@newId bigint,@newVersion binary(8),@actual bigint;
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 52114,''Source lock unavailable.'',1;
  EXEC monitoring.ResolveXeCursor @SourceId,@StreamGeneration,@path OUTPUT,@oldFile OUTPUT,@oldOffset OUTPUT,@oldBlock OUTPUT,@oldVersion OUTPUT;
  -- LAB guard: no actual stream writes until completeness/order checks exist.
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND InstanceName=N''SyntheticOnly'' AND SourceName LIKE N''BlockWriterLab-%'')
   THROW 52115,''Phase 04.3 permits synthetic test streams only.'',1;
  IF (@oldBlock IS NULL AND @ExpectedBlockId IS NOT NULL) OR (@oldBlock IS NOT NULL AND @ExpectedBlockId IS NULL)
   OR @oldBlock<>@ExpectedBlockId OR @oldVersion<>@ExpectedCheckpointVersion
   THROW 52116,''Stale checkpoint.'',1;
  -- Only same-file advancement is supported in this phase; no inferred file ordering.
  IF @oldBlock IS NOT NULL AND (@oldFile COLLATE Latin1_General_100_BIN2<>@FileName COLLATE Latin1_General_100_BIN2 OR @FileOffset<=@oldOffset)
   THROW 52117,''Non-forward or cross-file block not supported yet.'',1;
  SELECT @actual=COUNT_BIG(*) FROM #XeStage WHERE FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
  IF @actual<>@ExpectedEventCount THROW 52118,''Staged event count mismatch.'',1;
  INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount)
  VALUES(@SourceId,@StreamGeneration,@FileName,@FileOffset,@actual);
  SET @newId=SCOPE_IDENTITY();
  INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData)
  SELECT @newId,EventTimestampUTC,EventName,EventData FROM #XeStage WHERE FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
  IF ROWCOUNT_BIG()<>@actual THROW 52119,''Raw write count mismatch.'',1;
  IF @oldBlock IS NULL
   INSERT monitoring.XeCheckpoint(SourceId,StreamGeneration,LastImportedBlockId) VALUES(@SourceId,@StreamGeneration,@newId);
  ELSE
  BEGIN
   UPDATE monitoring.XeCheckpoint SET LastImportedBlockId=@newId,UpdatedUTC=SYSUTCDATETIME()
   WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND LastImportedBlockId=@ExpectedBlockId AND RowVersion=@ExpectedCheckpointVersion;
   IF @@ROWCOUNT<>1 THROW 52116,''Stale checkpoint.'',1;
  END;
  SELECT @newVersion=RowVersion FROM monitoring.XeCheckpoint WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND LastImportedBlockId=@newId;
  IF @newVersion IS NULL THROW 52120,''Checkpoint write missing.'',1;
  COMMIT;
  SET @NewBlockId=@newId; SET @NewCheckpointVersion=@newVersion;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;
');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(7,N'Transactional XE block writer');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
