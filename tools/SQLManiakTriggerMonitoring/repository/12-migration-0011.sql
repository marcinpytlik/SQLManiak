-- Phase 04.5H: ordered frozen fixture import, synthetic source only.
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
IF @@TRANCOUNT<>0 THROW 53000,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53001,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 53002,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 53003,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition'),(10,N'XE stream gap integration');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9,10,11)) THROW 53004,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.ImportXeBlock',N'P') IS NULL OR OBJECT_ID(N'monitoring.XeStreamGap',N'U') IS NULL THROW 53005,'Required schema missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=11)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=11 AND MigrationName=N'Ordered XE block plan') OR OBJECT_ID(N'monitoring.XeBlockPlan',N'U') IS NULL OR OBJECT_ID(N'monitoring.RegisterXeBlockPlan',N'P') IS NULL THROW 53006,'Migration 0011 drift.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.XeBlockPlan') IS NOT NULL OR OBJECT_ID(N'monitoring.RegisterXeBlockPlan') IS NOT NULL THROW 53007,'Conflicting objects.',1;
  EXEC(N'CREATE TABLE monitoring.XeBlockPlan
(
 SourceId bigint NOT NULL,
 StreamGeneration uniqueidentifier NOT NULL,
 BlockOrdinal int NOT NULL,
 FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL,
 FileOffset bigint NOT NULL,
 EventCount bigint NOT NULL,
 CONSTRAINT PK_XeBlockPlan PRIMARY KEY(SourceId,StreamGeneration,BlockOrdinal),
 CONSTRAINT UQ_XeBlockPlan_Location UNIQUE(SourceId,StreamGeneration,FileName,FileOffset),
 CONSTRAINT FK_XeBlockPlan_Stream FOREIGN KEY(SourceId,StreamGeneration) REFERENCES monitoring.XeStream(SourceId,StreamGeneration),
 CONSTRAINT CK_XeBlockPlan_Values CHECK(BlockOrdinal>0 AND LEN(FileName)>0 AND FileOffset>=0 AND EventCount>0)
);');
  EXEC(N'CREATE PROCEDURE monitoring.RegisterXeBlockPlan
 @SourceId bigint,@StreamGeneration uniqueidentifier
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53010,''Independent transaction required.'',1;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 IF OBJECT_ID(''tempdb..#XeStage'') IS NULL OR OBJECT_ID(''tempdb..#XeFileOrder'') IS NULL THROW 53011,''Caller stage and explicit file order required.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@path nvarchar(260),@file nvarchar(260),@offset bigint,@block bigint,@version binary(8),@n int;
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 53012,''Source lock unavailable.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND InstanceName=N''SyntheticOnly'' AND SourceName LIKE N''BlockWriterLab-Lifecycle-CrossFile-%'' AND IsEnabled=1) THROW 53013,''Cross-file plan restricted to synthetic LAB.'',1;
  EXEC monitoring.ResolveXeCursor @SourceId,@StreamGeneration,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@version OUTPUT;
  IF @block IS NOT NULL OR EXISTS(SELECT 1 FROM monitoring.XeBlockPlan WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration) THROW 53014,''Plan must be registered once before first import.'',1;
  SELECT @n=COUNT(*) FROM #XeFileOrder;
  IF @n<1 OR EXISTS(SELECT 1 FROM #XeFileOrder WHERE FileOrdinal IS NULL OR FileOrdinal<=0 OR FileName IS NULL OR LEN(FileName)=0)
   OR (SELECT COUNT(DISTINCT FileOrdinal) FROM #XeFileOrder)<>@n OR (SELECT COUNT(DISTINCT FileName COLLATE Latin1_General_100_BIN2) FROM #XeFileOrder)<>@n
   OR (SELECT MAX(FileOrdinal) FROM #XeFileOrder)<>@n THROW 53015,''Invalid explicit file order.'',1;
  IF EXISTS(SELECT 1 FROM #XeStage s WHERE NOT EXISTS(SELECT 1 FROM #XeFileOrder f WHERE f.FileName COLLATE Latin1_General_100_BIN2=s.FileName COLLATE Latin1_General_100_BIN2))
   OR EXISTS(SELECT 1 FROM #XeFileOrder f WHERE NOT EXISTS(SELECT 1 FROM #XeStage s WHERE f.FileName COLLATE Latin1_General_100_BIN2=s.FileName COLLATE Latin1_General_100_BIN2)) THROW 53016,''Stage and ordered file membership differ.'',1;
  INSERT monitoring.XeBlockPlan(SourceId,StreamGeneration,BlockOrdinal,FileName,FileOffset,EventCount)
  SELECT @SourceId,@StreamGeneration,ROW_NUMBER() OVER(ORDER BY FileOrdinal,FileOffset),FileName,FileOffset,EventCount
  FROM (SELECT f.FileOrdinal,s.FileName,s.FileOffset,COUNT_BIG(*) EventCount FROM #XeStage s JOIN #XeFileOrder f ON f.FileName COLLATE Latin1_General_100_BIN2=s.FileName COLLATE Latin1_General_100_BIN2 GROUP BY f.FileOrdinal,s.FileName,s.FileOffset) q;
  COMMIT;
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
  DECLARE @planned bit=0,@ordinal int,@oldOrdinal int,@plannedCount bigint;
  IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND SourceName LIKE N''BlockWriterLab-Lifecycle-CrossFile-%'') SET @planned=1;
  IF @planned=1
  BEGIN
   SELECT @ordinal=BlockOrdinal,@plannedCount=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
   IF @ordinal IS NULL OR @plannedCount<>@ExpectedEventCount THROW 53017,''Block not in registered plan or count mismatch.'',1;
   IF @oldBlock IS NOT NULL
   BEGIN
    SELECT @oldOrdinal=BlockOrdinal FROM monitoring.XeBlockPlan WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND FileName=@oldFile COLLATE Latin1_General_100_BIN2 AND FileOffset=@oldOffset;
    IF @oldOrdinal IS NULL THROW 53018,''Checkpoint outside registered plan.'',1;
   END;
  END;
  -- A replay is checked before stale-cursor/forward-offset validation. No writes on exact match.
  DECLARE @existing bigint,@storedCount bigint;
  SELECT @existing=BlockId,@storedCount=EventCount FROM monitoring.XeImportedBlock
  WHERE SourceId=@SourceId AND StreamGeneration=@StreamGeneration AND FileName=@FileName COLLATE Latin1_General_100_BIN2 AND FileOffset=@FileOffset;
  IF @existing IS NOT NULL
  BEGIN
   IF @oldBlock IS NULL OR (@planned=1 AND @ordinal>@oldOrdinal) OR (@planned=0 AND (@oldFile COLLATE Latin1_General_100_BIN2<>@FileName COLLATE Latin1_General_100_BIN2 OR @oldOffset<@FileOffset))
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
  IF @planned=1 AND @ordinal<>ISNULL(@oldOrdinal,0)+1 THROW 53019,''Expected next planned block.'',1;
  -- Unplanned legacy synthetic streams retain same-file-only behavior.
  IF @planned=0 AND @oldBlock IS NOT NULL AND (@oldFile COLLATE Latin1_General_100_BIN2<>@FileName COLLATE Latin1_General_100_BIN2 OR @FileOffset<=@oldOffset)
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
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(11,N'Ordered XE block plan');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
