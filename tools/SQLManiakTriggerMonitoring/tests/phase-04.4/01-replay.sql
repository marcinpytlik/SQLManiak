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
SET XACT_ABORT OFF;
:r importer/00-stage.sql
DECLARE @s bigint,@g uniqueidentifier,@id1 bigint,@id2 bigint,@rv1 binary(8),@rv2 binary(8),@id bigint,@rv binary(8),@cp bigint,@status varchar(20),@err int,
 @file nvarchar(260)=N'/lab/replay_0_1.xel',@utc datetime2(7)=SYSUTCDATETIME(),
 @payload nvarchar(max)=N'<event>'+REPLICATE(CONVERT(nvarchar(max),N'Z'),24000)+N'</event>',
 @name sysname=CONCAT(N'BlockWriterLab-Replay-',NEWID()),@n int=0;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly') THROW 52230,'Prior fixture retained; inspect before retry.',1;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'ReplayProbe',N'/lab/replay*.xel',@g OUTPUT;
SELECT 'FIXTURE_CREATED' TestName,@s SourceId,@g StreamGeneration;
WHILE @n<110
BEGIN
 INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,4096,N'probe',@utc,@payload);
 SET @n+=1;
END;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,4096,N'other',@utc,N'<event/>'),(@file,8192,N'next',@utc,N'<event/>'),(@file,12288,N'future',@utc,N'<event/>');
EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id1 OUTPUT,@rv1 OUTPUT,@status OUTPUT,@cp OUTPUT;
IF ISNULL(@status,'')<>'IMPORTED' OR @id1 IS NULL OR @rv1 IS NULL OR ISNULL(@cp,-1)<>@id1 THROW 52231,'Initial import failed.',1;
-- Simulate loss of acknowledgement: repeat the original bootstrap call.
EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
IF ISNULL(@status,'')<>'ALREADY_IMPORTED' OR ISNULL(@id,-1)<>@id1 OR @rv IS NULL OR @rv<>@rv1 OR ISNULL(@cp,-1)<>@id1 THROW 52232,'Exact replay failed.',1;
SELECT 'RP01_EXACT_REPLAY PASS' TestName,@id BlockId,@status Disposition;
SELECT 'RP09_REPLAY_AFTER_COMMIT PASS' TestName;
-- Reorder all rows via a local copy, keep exact multiset.
SELECT FileName,FileOffset,EventName,EventTimestampUTC,EventData,StageId INTO #Original FROM #XeStage;
TRUNCATE TABLE #XeStage;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData)
 SELECT FileName,FileOffset,EventName,EventTimestampUTC,EventData FROM #Original ORDER BY StageId DESC OFFSET 0 ROWS;
EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
IF ISNULL(@status,'')<>'ALREADY_IMPORTED' OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent WHERE BlockId=@id1)<>111 THROW 52233,'Multiplicity replay failed.',1;
SELECT 'RP02_MULTIPLICITY_REPLAY PASS' TestName;
-- Equal total, different multiplicity: replace one probe with the other event.
DECLARE @one bigint=(SELECT MIN(StageId) FROM #XeStage WHERE FileOffset=4096 AND EventName=N'probe');
UPDATE #XeStage SET EventName=N'other',EventData=N'<event/>' WHERE StageId=@one;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52212 OR @@TRANCOUNT<>0 THROW 52234,'Changed multiplicity accepted.',1;
UPDATE #XeStage SET EventName=N'probe',EventData=@payload WHERE StageId=@one;
SELECT 'RP02_EQUAL_COUNT_MULTIPLICITY_CONFLICT PASS' TestName;
-- Same count and same payload length, change final part beyond 4000 chars.
UPDATE #XeStage SET EventData=STUFF(EventData,20000,1,N'Y') WHERE StageId=@one;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52212 OR @@TRANCOUNT<>0 THROW 52235,'Changed payload accepted.',1;
UPDATE #XeStage SET EventData=@payload WHERE StageId=@one;
SELECT 'RP03_PAYLOAD_MISMATCH PASS' TestName;
DELETE #XeStage WHERE StageId=@one;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,4096,110,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52211 OR @@TRANCOUNT<>0 THROW 52236,'Changed count accepted.',1;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,4096,N'probe',@utc,@payload);
SET @one=SCOPE_IDENTITY();
SELECT 'RP04_EVENT_COUNT_MISMATCH PASS' TestName;
UPDATE #XeStage SET EventTimestampUTC=DATEADD(nanosecond,100,@utc) WHERE StageId=@one;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52212 OR @@TRANCOUNT<>0 THROW 52237,'Changed timestamp accepted.',1;
UPDATE #XeStage SET EventTimestampUTC=@utc WHERE StageId=@one;
SELECT 'RP05_TIMESTAMP_MISMATCH PASS' TestName;
UPDATE #XeStage SET EventName=N'Probe' WHERE StageId=@one;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52212 OR @@TRANCOUNT<>0 THROW 52238,'Changed event name accepted.',1;
UPDATE #XeStage SET EventName=N'probe' WHERE StageId=@one;
SELECT 'RP06_EVENT_NAME_MISMATCH PASS' TestName;
EXEC monitoring.ImportXeBlock @s,@g,@file,8192,1,@id1,@rv1,@id2 OUTPUT,@rv2 OUTPUT,@status OUTPUT,@cp OUTPUT;
IF ISNULL(@status,'')<>'IMPORTED' OR @id2 IS NULL OR @rv2 IS NULL OR @rv2=@rv1 OR ISNULL(@cp,-1)<>@id2 THROW 52239,'Second import failed.',1;
EXEC monitoring.ImportXeBlock @s,@g,@file,4096,111,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
IF ISNULL(@status,'')<>'ALREADY_IMPORTED' OR ISNULL(@id,-1)<>@id1 OR ISNULL(@cp,-1)<>@id2 OR @rv IS NULL OR @rv<>@rv2 THROW 52240,'Historical replay failed.',1;
SELECT 'RP07_HISTORICAL_BLOCK_REPLAY PASS' TestName,@id ReplayedBlockId,@cp CurrentCheckpointBlockId;
IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@id2 AND RowVersion=@rv2) THROW 52241,'Replay rewound checkpoint.',1;
SELECT 'RP08_CHECKPOINT_PRESERVATION PASS' TestName;
-- A new block with stale cursor must still fail; replay branch is not a CAS bypass for new writes.
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,12288,1,@id1,@rv1,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cp OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52116 OR @@TRANCOUNT<>0 THROW 52242,'New block bypassed CAS.',1;
SELECT 'NEW_BLOCK_CAS_UNCHANGED PASS' TestName;
IF (SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g)<>2
 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g)<>112
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent r WHERE r.BlockId=b.BlockId) c WHERE b.SourceId=@s AND b.StreamGeneration=@g AND c.n<>b.EventCount)
 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint c JOIN monitoring.Source s ON s.SourceId=c.SourceId WHERE s.SourceName=N'Phase03Lab')
 THROW 52243,'Repository consistency failed.',1;
SELECT 'RP10_REPOSITORY_CONSISTENCY PASS' TestName;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g;
DELETE monitoring.XeStream WHERE SourceId=@s AND StreamGeneration=@g;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName=@name AND InstanceName=N'SyntheticOnly';
COMMIT;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 52244,'Cleanup failed.',1;
SELECT 'SYNTHETIC_FIXTURE_REMOVED PASS' TestName;
GO
