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
IF (SELECT COUNT(*) FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly')<>1 THROW 53112,'Expected exactly one retained fixture.',1;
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
DECLARE @s bigint,@g uniqueidentifier,@name sysname=N'BlockWriterLab-Lifecycle-CrossFile-IntegrationI',@id bigint,@rv binary(8),@cp bigint=NULL,@version binary(8)=NULL,@status varchar(20),@cur bigint,@file nvarchar(260),@offset bigint,@count bigint,@i int=1,@err int,@gap bigint;
DECLARE @stop int=21,@resolvedPath nvarchar(260),@resolvedFile nvarchar(260),@resolvedOffset bigint,@expectedCp bigint=TRY_CONVERT(bigint,N'$(ExpectedBlock)'),@expectedVersion binary(8)=TRY_CONVERT(binary(8),N'$(ExpectedVersion)',1);
SELECT @s=SourceId FROM monitoring.Source WHERE SourceName=@name AND InstanceName=N'SyntheticOnly';
SELECT @g=StreamGeneration FROM monitoring.XeStream WHERE SourceId=@s AND ClosedUTC IS NULL;
IF @s IS NULL OR @g IS NULL OR @s<>TRY_CONVERT(bigint,N'$(ExpectedSource)') OR @g<>TRY_CONVERT(uniqueidentifier,N'$(ExpectedGeneration)') THROW 53113,'Wrong retained fixture.',1;
EXEC monitoring.ResolveXeCursor @s,@g,@resolvedPath OUTPUT,@resolvedFile OUTPUT,@resolvedOffset OUTPUT,@cp OUTPUT,@version OUTPUT;
IF @cp IS NULL OR @version IS NULL OR @expectedCp IS NULL OR @expectedVersion IS NULL OR @cp<>@expectedCp OR @version<>@expectedVersion OR @resolvedOffset<>1830912 OR @resolvedFile<>(SELECT FileName FROM #XeFileOrder WHERE FileOrdinal=1) OR @resolvedPath<>@XelPath THROW 53114,'Persisted cursor mismatch.',1;
SELECT CONCAT('IA_CURSOR|',@s,'|',CONVERT(varchar(36),@g),'|',@cp,'|',CONVERT(varchar(18),@version,1),'|',@@SPID);
SELECT 'IA06_RECONNECT_CURSOR PASS';
-- Materialize actual incremental resume separately; compare against full stage subset.
SELECT FileName,FileOffset,EventName,EventTimestampUTC,EventData INTO #FullStage FROM #XeStage;
TRUNCATE TABLE #XeStage;
SET @InitialFile=@resolvedFile; SET @InitialOffset=@resolvedOffset;
:r importer/01-xel-reader.sql
IF (SELECT COUNT_BIG(*) FROM #XeStage)<>264 OR (SELECT COUNT(DISTINCT FileName) FROM #XeStage)<>2 OR EXISTS(SELECT 1 FROM #XeStage WHERE FileName=@resolvedFile) THROW 53115,'Incremental resume mismatch.',1;
SELECT 'IA05_INCREMENTAL_RESUME PASS';
SET @i=11;
WHILE @i<=@stop
BEGIN
 SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=@i;
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,@cp,@version,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
 IF ISNULL(@status,'')<>'IMPORTED' OR @id IS NULL OR @rv IS NULL OR ISNULL(@cur,-1)<>@id THROW 53110,'Import failed.',1;
 SET @cp=@cur; SET @version=@rv;
 SELECT CONCAT('IA_BLOCK|',@i,'|',@id,'|',@offset,'|',@count);
 SET @i+=1;
END;
TRUNCATE TABLE #XeStage;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) SELECT FileName,FileOffset,EventName,EventTimestampUTC,EventData FROM #FullStage;
-- Compare every payload and multiplicity, not only counts.
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Incoming FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
SELECT b.FileName,b.FileOffset,r.EventTimestampUTC,CONVERT(varbinary(512),r.EventName) NameBytes,DATALENGTH(r.EventName) NameLength,CONVERT(varbinary(max),r.EventData) PayloadBytes,DATALENGTH(r.EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Stored FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g GROUP BY b.FileName,b.FileOffset,r.EventTimestampUTC,CONVERT(varbinary(512),r.EventName),DATALENGTH(r.EventName),CONVERT(varbinary(max),r.EventData),DATALENGTH(r.EventData);
IF EXISTS(SELECT * FROM #Incoming EXCEPT SELECT * FROM #Stored) OR EXISTS(SELECT * FROM #Stored EXCEPT SELECT * FROM #Incoming) THROW 53042,'Full multiset mismatch.',1;
SELECT 'IA05_EXACT_MULTISET PASS';
EXEC monitoring.RecordMissingXeCheckpoint @s,@g,@cp,@version,N'Synthetic gap during integration; no physical removal',@gap OUTPUT;
SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=21;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,NULL,NULL,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52918 OR @@TRANCOUNT<>0 OR @gap IS NULL THROW 53116,'Gap did not block replay.',1;
DECLARE @next uniqueidentifier;
EXEC monitoring.TransitionXeStream @s,@g,@cp,@version,N'IntegrationRecovery',N'/lab/integration-recovery*.xel',N'Explicit synthetic recovery',@next OUTPUT,@gap;
IF @next IS NULL OR NOT EXISTS(SELECT 1 FROM monitoring.XeStreamGap x JOIN monitoring.MonitoringGap m ON m.GapId=x.GapId WHERE x.GapId=@gap AND x.IsOpen=0 AND x.RecoveryGeneration=@next AND m.EndedUTC IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@cp AND RowVersion=@version) THROW 53117,'Recovery linkage mismatch.',1;
TRUNCATE TABLE #XeStage; TRUNCATE TABLE #XeFileOrder;
INSERT #XeFileOrder VALUES(1,N'/lab/integration-recovery_0_1.xel');
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(N'/lab/integration-recovery_0_1.xel',4096,N'probe',SYSUTCDATETIME(),N'<event/>');
EXEC monitoring.RegisterXeBlockPlan @s,@next;
EXEC monitoring.ImportXeBlock @s,@next,N'/lab/integration-recovery_0_1.xel',4096,1,NULL,NULL,@id OUTPUT,@rv OUTPUT;
IF @id IS NULL OR @rv IS NULL OR (SELECT COUNT(*) FROM monitoring.XeCheckpoint WHERE SourceId=@s)<>2 OR (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>22 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s)<>505 THROW 53118,'Recovery bootstrap mismatch.',1;
SELECT 'IA07_GAP_RECOVERY PASS' TestName,@gap GapId,@next RecoveryGeneration;
IF EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@main) OR NOT EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@main AND StreamGeneration=@mainGen AND ClosedUTC IS NULL) OR EXISTS(SELECT 1 FROM monitoring.XeBlockPlan WHERE SourceId=@main) OR NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THROW 53119,'Main source changed.',1;
SELECT 'IA08_MAIN_PROTECTED PASS';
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
