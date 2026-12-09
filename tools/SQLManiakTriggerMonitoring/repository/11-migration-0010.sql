-- Phase 04.5G, synthetic-only gap integration.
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
IF @@TRANCOUNT<>0 THROW 52900,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 52901,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 52902,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 52903,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9,10)) THROW 52904,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.TransitionXeStream',N'P') IS NULL OR OBJECT_ID(N'monitoring.ImportXeBlock',N'P') IS NULL THROW 52905,'Required procedures missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=10)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=10 AND MigrationName=N'XE stream gap integration') OR OBJECT_ID(N'monitoring.XeStreamGap',N'U') IS NULL OR OBJECT_ID(N'monitoring.RecordMissingXeCheckpoint',N'P') IS NULL OR NOT EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID(N'monitoring.TransitionXeStream') AND name=N'@ExpectedGapId') THROW 52906,'Migration 0010 drift.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.XeStreamGap') IS NOT NULL OR OBJECT_ID(N'monitoring.RecordMissingXeCheckpoint') IS NOT NULL THROW 52907,'Conflicting objects.',1;
  EXEC(N'CREATE TABLE monitoring.XeStreamGap
(
 GapId bigint NOT NULL PRIMARY KEY,
 SourceId bigint NOT NULL,
 StreamGeneration uniqueidentifier NOT NULL,
 CheckpointBlockId bigint NOT NULL,
 CheckpointVersion binary(8) NOT NULL,
 IsOpen bit NOT NULL DEFAULT 1,
 RecoveryGeneration uniqueidentifier NULL,
 RecoveryBy sysname NULL,
 CONSTRAINT FK_XeStreamGap_Gap FOREIGN KEY(SourceId,GapId) REFERENCES monitoring.MonitoringGap(SourceId,GapId),
 CONSTRAINT FK_XeStreamGap_Block FOREIGN KEY(SourceId,StreamGeneration,CheckpointBlockId) REFERENCES monitoring.XeImportedBlock(SourceId,StreamGeneration,BlockId),
 CONSTRAINT FK_XeStreamGap_Recovery FOREIGN KEY(SourceId,RecoveryGeneration) REFERENCES monitoring.XeStream(SourceId,StreamGeneration),
 CONSTRAINT CK_XeStreamGap_Recovery CHECK((IsOpen=1 AND RecoveryGeneration IS NULL AND RecoveryBy IS NULL) OR (IsOpen=0 AND RecoveryGeneration IS NOT NULL AND RecoveryGeneration<>StreamGeneration AND RecoveryBy IS NOT NULL))
);
CREATE UNIQUE INDEX UX_XeStreamGap_Open ON monitoring.XeStreamGap(SourceId,StreamGeneration) WHERE IsOpen=1;');
  EXEC(N'CREATE PROCEDURE monitoring.RecordMissingXeCheckpoint
 @SourceId bigint,@StreamGeneration uniqueidentifier,@ExpectedBlockId bigint,@ExpectedCheckpointVersion binary(8),@Evidence nvarchar(2048),@GapId bigint OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 52910,''Independent transaction required.'',1;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET @GapId=NULL;
 IF @SourceId IS NULL OR @StreamGeneration IS NULL OR @ExpectedBlockId IS NULL OR @ExpectedCheckpointVersion IS NULL OR NULLIF(LTRIM(RTRIM(@Evidence)),N'''') IS NULL THROW 52911,''Explicit checkpoint and evidence required.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@path nvarchar(260),@file nvarchar(260),@offset bigint,@block bigint,@version binary(8),@gap bigint,@now datetime2(7)=SYSUTCDATETIME();
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 52912,''Source lock unavailable.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND InstanceName=N''SyntheticOnly'' AND SourceName LIKE N''BlockWriterLab-Lifecycle-%'' AND IsEnabled=1) THROW 52913,''Synthetic LAB source required.'',1;
  EXEC monitoring.ResolveXeCursor @SourceId,@StreamGeneration,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@version OUTPUT;
  IF @block IS NULL OR @version IS NULL OR @block<>@ExpectedBlockId OR @version<>@ExpectedCheckpointVersion THROW 52914,''Stale checkpoint.'',1;
  SELECT @gap=GapId FROM monitoring.XeStreamGap WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND IsOpen=1;
  IF @gap IS NULL
  BEGIN
   -- Detection time only: actual start of missing evidence is unknown.
   SET @now=SYSUTCDATETIME();
   INSERT monitoring.MonitoringGap(SourceId,GapType,StartedUTC,DetectedUTC,Detail) VALUES(@SourceId,''XEL_LOST'',@now,@now,@Evidence);
   SET @gap=SCOPE_IDENTITY();
   INSERT monitoring.XeStreamGap(GapId,SourceId,StreamGeneration,CheckpointBlockId,CheckpointVersion) VALUES(@gap,@SourceId,@StreamGeneration,@block,@version);
  END
  ELSE IF NOT EXISTS(SELECT 1 FROM monitoring.XeStreamGap WHERE GapId=@gap AND CheckpointBlockId=@block AND CheckpointVersion=@version) THROW 52915,''Open gap checkpoint mismatch.'',1;
  COMMIT;
  SET @GapId=@gap;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;');
  EXEC(N'ALTER PROCEDURE monitoring.TransitionXeStream
 @SourceId bigint,
 @ExpectedGeneration uniqueidentifier,
 @ExpectedBlockId bigint,
 @ExpectedCheckpointVersion binary(8),
 @NewSessionName sysname,
 @NewXelPath nvarchar(260),
 @CloseReason nvarchar(2048),
 @NewGeneration uniqueidentifier OUTPUT,
 @ExpectedGapId bigint=NULL
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 52810,''Independent transaction required.'',1;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET @NewGeneration=NULL;
 IF @SourceId IS NULL OR @ExpectedGeneration IS NULL OR NULLIF(LTRIM(RTRIM(@NewSessionName)),N'''') IS NULL OR NULLIF(LTRIM(RTRIM(@NewXelPath)),N'''') IS NULL OR NULLIF(LTRIM(RTRIM(@CloseReason)),N'''') IS NULL THROW 52811,''Explicit generation, configuration and reason required.'',1;
 IF (@ExpectedBlockId IS NULL AND @ExpectedCheckpointVersion IS NOT NULL) OR (@ExpectedBlockId IS NOT NULL AND @ExpectedCheckpointVersion IS NULL) THROW 52812,''Expected checkpoint pair required.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@path nvarchar(260),@file nvarchar(260),@offset bigint,@oldBlock bigint,@oldVersion binary(8),@now datetime2(7),@next uniqueidentifier=NEWID();
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 52813,''Source lock unavailable.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND InstanceName=N''SyntheticOnly'' AND SourceName LIKE N''BlockWriterLab-Lifecycle-%'' AND IsEnabled=1) THROW 52814,''Lifecycle restricted to synthetic LAB sources.'',1;
  EXEC monitoring.ResolveXeCursor @SourceId,@ExpectedGeneration,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@oldBlock OUTPUT,@oldVersion OUTPUT;
  IF (@oldBlock IS NULL AND @ExpectedBlockId IS NOT NULL) OR (@oldBlock IS NOT NULL AND @ExpectedBlockId IS NULL) OR @oldBlock<>@ExpectedBlockId OR @oldVersion<>@ExpectedCheckpointVersion THROW 52815,''Stale checkpoint.'',1;
  -- Require a distinct configured path, not proof of disjoint file membership.
  IF EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@SourceId AND XelPath=@NewXelPath COLLATE Latin1_General_100_BIN2) THROW 52816,''New generation requires unused configured path.'',1;
  DECLARE @openGap bigint;
  SELECT @openGap=GapId FROM monitoring.XeStreamGap WHERE SourceId=@SourceId AND StreamGeneration=@ExpectedGeneration AND IsOpen=1;
  IF (@openGap IS NULL AND @ExpectedGapId IS NOT NULL) OR (@openGap IS NOT NULL AND @ExpectedGapId IS NULL) OR @openGap<>@ExpectedGapId THROW 52916,''Explicit matching gap required.'',1;
  IF @openGap IS NOT NULL AND NOT EXISTS(SELECT 1 FROM monitoring.XeStreamGap x JOIN monitoring.MonitoringGap g ON g.GapId=x.GapId WHERE x.GapId=@openGap AND x.CheckpointBlockId=@oldBlock AND x.CheckpointVersion=@oldVersion AND g.EndedUTC IS NULL) THROW 52917,''Gap state mismatch.'',1;
  SET @now=SYSUTCDATETIME();
  UPDATE monitoring.XeStream SET ClosedUTC=@now,CloseReason=@CloseReason WHERE SourceId=@SourceId AND StreamGeneration=@ExpectedGeneration AND ClosedUTC IS NULL;
  IF @@ROWCOUNT<>1 THROW 52817,''Expected active generation changed.'',1;
  INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath,CreatedUTC) VALUES(@SourceId,@next,@NewSessionName,@NewXelPath,@now);
  IF @openGap IS NOT NULL
  BEGIN
   UPDATE monitoring.XeStreamGap SET IsOpen=0,RecoveryGeneration=@next,RecoveryBy=ORIGINAL_LOGIN() WHERE GapId=@openGap AND IsOpen=1;
   IF @@ROWCOUNT<>1 THROW 52917,''Gap state mismatch.'',1;
   UPDATE monitoring.MonitoringGap SET EndedUTC=@now WHERE GapId=@openGap AND EndedUTC IS NULL;
   IF @@ROWCOUNT<>1 THROW 52917,''Gap state mismatch.'',1;
  END;
  COMMIT;
  SET @NewGeneration=@next;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;');
  EXEC(N'ALTER PROCEDURE monitoring.ImportXeBlock
 @SourceId bigint,
 @StreamGeneration uniqueidentifier,
 @FileName nvarchar(260),
 @FileOffset bigint,
 @ExpectedEventCount bigint,
 @ExpectedBlockId bigint,
 @ExpectedCheckpointVersion binary(8),
 @NewBlockId bigint OUTPUT,
 @NewCheckpointVersion binary(8) OUTPUT,
 @ImportDisposition varchar(20)=NULL OUTPUT,
 @CurrentCheckpointBlockId bigint=NULL OUTPUT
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
 SET @NewBlockId=NULL; SET @NewCheckpointVersion=NULL; SET @ImportDisposition=NULL; SET @CurrentCheckpointBlockId=NULL;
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
  IF EXISTS(SELECT 1 FROM monitoring.XeStreamGap WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND IsOpen=1) THROW 52918,''Import blocked by open stream gap.'',1;
  -- A replay is checked before stale-cursor/forward-offset validation. No writes on exact match.
  DECLARE @existing bigint,@storedCount bigint;
  SELECT @existing=BlockId,@storedCount=EventCount FROM monitoring.XeImportedBlock
  WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
  IF @existing IS NOT NULL
  BEGIN
   IF @oldBlock IS NULL OR @oldFile COLLATE Latin1_General_100_BIN2<>@FileName COLLATE Latin1_General_100_BIN2 OR @oldOffset<@FileOffset
    THROW 52210,''Existing block not covered by current checkpoint.'',1;
   SELECT @actual=COUNT_BIG(*) FROM #XeStage WHERE FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
   IF @actual<>@ExpectedEventCount OR @storedCount<>@actual OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent WHERE BlockId=@existing)<>@actual
    THROW 52211,''Replay event count mismatch.'',1;
   IF EXISTS(SELECT 1 FROM #XeStage WHERE FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset AND (EventName IS NULL OR EventTimestampUTC IS NULL OR EventData IS NULL))
    THROW 52212,''Replay content mismatch.'',1;
   -- Compare the multisets by full binary values and lengths, not merely a hash.
   -- DATALENGTH prevents padded binary comparisons from treating different lengths as equal.
   SELECT EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,
    CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity
   INTO #ReplayIncoming FROM #XeStage WHERE FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset
   GROUP BY EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
   SELECT EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,
    CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity
   INTO #ReplayStored FROM monitoring.XeRawEvent WHERE BlockId=@existing
   GROUP BY EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
   IF EXISTS(SELECT * FROM #ReplayIncoming EXCEPT SELECT * FROM #ReplayStored)
    OR EXISTS(SELECT * FROM #ReplayStored EXCEPT SELECT * FROM #ReplayIncoming)
    THROW 52212,''Replay content mismatch.'',1;
   COMMIT;
   SET @NewBlockId=@existing; SET @NewCheckpointVersion=@oldVersion;
   SET @CurrentCheckpointBlockId=@oldBlock; SET @ImportDisposition=''ALREADY_IMPORTED'';
   RETURN;
  END;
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
  SET @NewBlockId=@newId; SET @NewCheckpointVersion=@newVersion; SET @CurrentCheckpointBlockId=@newId; SET @ImportDisposition=''IMPORTED'';
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(10,N'XE stream gap integration');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
