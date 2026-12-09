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
DECLARE @s bigint,@g uniqueidentifier;
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId AND x.ClosedUTC IS NULL WHERE s.SourceName=N'BlockWriterLab-Lifecycle-CrossFile-Final' AND s.InstanceName=N'SyntheticOnly';
IF @s IS NULL OR @g IS NULL THROW 53201,'Final fixture missing.',1;
:r importer/00-stage.sql
DECLARE @fileA nvarchar(260)=N'/lab/final-a_0_1.xel',@fileB nvarchar(260)=N'/lab/final-b_0_2.xel',@utc datetime2(7)='2026-01-01T00:00:00',@payload nvarchar(max)=N'<event>'+REPLICATE(CONVERT(nvarchar(max),N'X'),1024)+N'</event>';
DECLARE @cp bigint,@version binary(8),@id bigint,@rv binary(8),@status varchar(20),@cur bigint,@err int=0,@i int=1,@j int,@off bigint,@started datetime2(7),@elapsed bigint;
SELECT @cp=LastImportedBlockId,@version=RowVersion FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g;
IF @cp IS NULL OR @version IS NULL OR (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>1 OR (SELECT COUNT(*) FROM monitoring.XeRawEvent WHERE BlockId=@cp)<>1 OR (SELECT COUNT(*) FROM tempdb.dbo.TriggerFinalBarrier)<>2 THROW 53207,'Race state mismatch.',1;
-- Inject a raw insert NOT NULL failure after block insert, without changing repository schema.
DECLARE @drop nvarchar(max)=N'';
SELECT @drop=@drop+N'ALTER TABLE #XeStage DROP CONSTRAINT '+QUOTENAME(name)+N';' FROM tempdb.sys.check_constraints WHERE parent_object_id=OBJECT_ID('tempdb..#XeStage');
EXEC sys.sp_executesql @drop;
ALTER TABLE #XeStage ALTER COLUMN EventData nvarchar(max) NULL;
SET @j=1;
WHILE @j<=100
BEGIN
 INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@fileB,4096,N'probe',@utc,CASE WHEN @j=1 THEN NULL ELSE @payload END);
 SET @j+=1;
END;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@fileB,4096,100,@cp,@version,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>515 OR @@TRANCOUNT<>0 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE SourceId=@s AND FileName=@fileB) OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@cp AND RowVersion=@version) THROW 53208,'Rollback did not preserve cursor.',1;
SELECT 'FINAL_ROLLBACK PASS';
UPDATE #XeStage SET EventData=@payload WHERE EventData IS NULL;
ALTER TABLE #XeStage ALTER COLUMN EventData nvarchar(max) NOT NULL;
-- Stage remaining blocks before timer; benchmark only writer calls, not file I/O.
SET @i=2;
WHILE @i<=10
BEGIN
 SET @j=1;
 WHILE @j<=100
 BEGIN
  INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@fileB,CONVERT(bigint,@i)*4096,N'probe',@utc,@payload);
  SET @j+=1;
 END;
 SET @i+=1;
END;
SET @i=1;
SET @started=SYSUTCDATETIME();
WHILE @i<=10
BEGIN
 SET @off=CONVERT(bigint,@i)*4096;
 EXEC monitoring.ImportXeBlock @s,@g,@fileB,@off,100,@cp,@version,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
 IF ISNULL(@status,'')<>'IMPORTED' OR @id IS NULL OR @rv IS NULL OR ISNULL(@cur,-1)<>@id THROW 53209,'Recovery import failed.',1;
 SET @cp=@cur; SET @version=@rv;
 SET @i+=1;
END;
SET @elapsed=DATEDIFF_BIG(microsecond,@started,SYSUTCDATETIME());
IF @elapsed<=0 THROW 53210,'Invalid benchmark duration.',1;
SELECT 'FINAL_RESUME PASS';
SELECT CONCAT('FINAL_BENCHMARK|Blocks=10|Events=1000|PayloadBytesPerEvent=',DATALENGTH(@payload),'|ElapsedMicroseconds=',@elapsed,'|EventsPerSecond=',CONVERT(decimal(20,2),1000000000.0/@elapsed));
IF (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>11
 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s)<>1001
 OR EXISTS(SELECT 1 FROM monitoring.XeBlockPlan p LEFT JOIN monitoring.XeImportedBlock b ON b.SourceId=p.SourceId AND b.StreamGeneration=p.StreamGeneration AND b.FileName=p.FileName AND b.FileOffset=p.FileOffset WHERE p.SourceId=@s AND (b.BlockId IS NULL OR b.EventCount<>p.EventCount))
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent r WHERE r.BlockId=b.BlockId) q WHERE b.SourceId=@s AND b.EventCount<>q.n)
 OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint c JOIN monitoring.XeImportedBlock b ON b.BlockId=c.LastImportedBlockId WHERE c.SourceId=@s AND c.StreamGeneration=@g AND c.LastImportedBlockId=@cp AND c.RowVersion=@version AND b.FileName=@fileB AND b.FileOffset=40960)
 OR EXISTS(SELECT 1 FROM monitoring.Source s JOIN monitoring.XeCheckpoint c ON c.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab') THROW 53211,'Final integrity mismatch.',1;
SELECT 'FINAL_INTEGRITY PASS';
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeBlockPlan WHERE SourceId=@s;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s;
DELETE monitoring.XeStream WHERE SourceId=@s;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName=N'BlockWriterLab-Lifecycle-CrossFile-Final' AND InstanceName=N'SyntheticOnly';
COMMIT;
DROP TABLE tempdb.dbo.TriggerFinalBarrier;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 53212,'Cleanup failed.',1;
SELECT 'FINAL_FIXTURE_REMOVED PASS';
GO
