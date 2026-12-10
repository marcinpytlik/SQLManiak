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
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>11 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53030,'Expected version 11 LAB.',1;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly') THROW 53031,'Retained fixture; inspect.',1;
IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringRolloverLabXE') THROW 53032,'Rollover probe must be removed.',1;
DECLARE @main bigint,@mainGen uniqueidentifier;
SELECT @main=s.SourceId,@mainGen=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
IF @main IS NULL OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@main) THROW 53033,'Unexpected main source.',1;
DECLARE @XelPath nvarchar(260)=N'/var/opt/mssql/log/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770*.xel',@InitialFile nvarchar(260)=NULL,@InitialOffset bigint=NULL;
:r importer/00-stage.sql
:r importer/01-xel-reader.sql
CREATE TABLE #XeFileOrder(FileOrdinal int NOT NULL PRIMARY KEY,FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL UNIQUE);
INSERT #XeFileOrder VALUES
(1,N'/var/opt/mssql/log/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284554200000.xel'),
(2,N'/var/opt/mssql/log/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284674190000.xel'),
(3,N'/var/opt/mssql/log/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284784220000.xel');
IF (SELECT COUNT_BIG(*) FROM #XeStage)<>504 OR (SELECT COUNT(DISTINCT FileName) FROM #XeStage)<>3 OR EXISTS(SELECT 1 FROM #XeStage s WHERE NOT EXISTS(SELECT 1 FROM #XeFileOrder f WHERE f.FileName=s.FileName)) THROW 53034,'Fixture membership/count mismatch.',1;
IF EXISTS(SELECT 1 FROM #XeFileOrder f CROSS APPLY(SELECT COUNT_BIG(*) n,COUNT(DISTINCT FileOffset) blocks FROM #XeStage s WHERE s.FileName=f.FileName) q WHERE q.n<>CASE WHEN f.FileOrdinal=3 THEN 24 ELSE 240 END OR q.blocks<>CASE WHEN f.FileOrdinal=3 THEN 1 ELSE 10 END) THROW 53035,'Fixture per-file count mismatch.',1;
DECLARE @s bigint,@g uniqueidentifier,@name sysname=CONCAT(N'BlockWriterLab-Lifecycle-CrossFile-',NEWID()),@id bigint,@rv binary(8),@cp bigint=NULL,@version binary(8)=NULL,@status varchar(20),@cur bigint,@file nvarchar(260),@offset bigint,@count bigint,@i int=1,@err int,@gap bigint;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'FrozenRolloverFixture',@XelPath,@g OUTPUT;
EXEC monitoring.RegisterXeBlockPlan @s,@g;
IF (SELECT COUNT(*) FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g)<>21 THROW 53036,'Plan count mismatch.',1;
SELECT 'CF01_ISOLATED_PLAN PASS' TestName,@s SourceId,@g StreamGeneration;
-- Attempt to skip first block; no checkpoint may be created.
SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=2;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,NULL,NULL,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>53019 OR @@TRANCOUNT<>0 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s) THROW 53037,'Bootstrap skip accepted.',1;
WHILE @i<=21
BEGIN
 SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=@i;
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,@cp,@version,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
 IF ISNULL(@status,'')<>'IMPORTED' OR @id IS NULL OR @rv IS NULL OR ISNULL(@cur,-1)<>@id THROW 53038,'Planned import failed.',1;
 SET @cp=@cur;SET @version=@rv;
 SELECT CONCAT('CF_BLOCK|',@i,'|',@file,'|',@offset,'|',@count,'|',@id);
 IF @i=10 SELECT 'CF02_FIRST_FILE PASS';
 IF @i=11 SELECT 'CF03_SECOND_FILE_TRANSITION PASS';
 IF @i=21 SELECT 'CF04_THIRD_FILE_TRANSITION PASS';
 IF @i=10
 BEGIN
  SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=12;
  SET @err=0;
  BEGIN TRY
   EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,@cp,@version,@id OUTPUT,@rv OUTPUT;
  END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
  IF @err<>53019 OR @@TRANCOUNT<>0 OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@cp AND RowVersion=@version) THROW 53039,'Cross-file skip accepted.',1;
 END;
 SET @i+=1;
END;
IF (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g)<>504 THROW 53040,'Raw count mismatch.',1;
SELECT 'CF05_ALL_EVENTS PASS';
IF (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g)<>21 THROW 53041,'Block count mismatch.',1;
SELECT 'CF06_ALL_BLOCKS PASS';
-- Compare every payload and multiplicity, not only counts.
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Incoming FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
SELECT b.FileName,b.FileOffset,r.EventTimestampUTC,CONVERT(varbinary(512),r.EventName) NameBytes,DATALENGTH(r.EventName) NameLength,CONVERT(varbinary(max),r.EventData) PayloadBytes,DATALENGTH(r.EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Stored FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g GROUP BY b.FileName,b.FileOffset,r.EventTimestampUTC,CONVERT(varbinary(512),r.EventName),DATALENGTH(r.EventName),CONVERT(varbinary(max),r.EventData),DATALENGTH(r.EventData);
IF EXISTS(SELECT * FROM #Incoming EXCEPT SELECT * FROM #Stored) OR EXISTS(SELECT * FROM #Stored EXCEPT SELECT * FROM #Incoming) THROW 53042,'Full multiset mismatch.',1;
SELECT 'CF_EXACT_MULTISET PASS';
-- Replay all blocks after final checkpoint, including previous files.
SET @i=1;
WHILE @i<=21
BEGIN
 SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=@i;
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
 IF ISNULL(@status,'')<>'ALREADY_IMPORTED' OR ISNULL(@cur,-1)<>@cp OR @rv IS NULL OR @rv<>@version OR NOT EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@id AND SourceId=@s AND StreamGeneration=@g AND FileName=@file AND FileOffset=@offset) THROW 53043,'Cross-file replay failed.',1;
 SET @i+=1;
END;
SELECT 'CF07_CROSS_FILE_REPLAY PASS';
SELECT 'CF08_WRONG_ORDER_REJECTED PASS';
EXEC monitoring.RecordMissingXeCheckpoint @s,@g,@cp,@version,N'Synthetic gap on frozen fixture; no real file removed',@gap OUTPUT;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,NULL,NULL,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52918 OR @@TRANCOUNT<>0 OR @gap IS NULL THROW 53044,'Open gap failed to block replay.',1;
SELECT 'CF09_OPEN_GAP_BLOCKS_REPLAY PASS';
IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint c JOIN monitoring.XeImportedBlock b ON b.BlockId=c.LastImportedBlockId JOIN monitoring.XeBlockPlan p ON p.SourceId=b.SourceId AND p.StreamGeneration=b.StreamGeneration AND p.FileName=b.FileName AND p.FileOffset=b.FileOffset WHERE c.SourceId=@s AND c.StreamGeneration=@g AND c.LastImportedBlockId=@cp AND c.RowVersion=@version AND p.BlockOrdinal=21)
 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@main)
 OR NOT EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@main AND StreamGeneration=@mainGen AND ClosedUTC IS NULL)
 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s)<>504
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent r WHERE r.BlockId=b.BlockId) q WHERE b.SourceId=@s AND q.n<>b.EventCount) THROW 53045,'Final integrity mismatch.',1;
SELECT 'CF10_FINAL_INTEGRITY PASS' TestName,@cp FinalCheckpointBlockId,@gap GapId;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeStreamGap WHERE SourceId=@s;
DELETE monitoring.MonitoringGap WHERE SourceId=@s;
DELETE monitoring.XeBlockPlan WHERE SourceId=@s;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s;
DELETE monitoring.XeStream WHERE SourceId=@s;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName=@name AND InstanceName=N'SyntheticOnly';
COMMIT;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 53046,'Cleanup failed.',1;
SELECT 'SYNTHETIC_FIXTURE_REMOVED PASS';
GO
