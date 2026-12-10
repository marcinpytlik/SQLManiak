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
DECLARE @s bigint,@g uniqueidentifier,@name sysname=N'BlockWriterLab-Lifecycle-CrossFile-IntegrationI',@id bigint,@rv binary(8),@cp bigint=NULL,@version binary(8)=NULL,@status varchar(20),@cur bigint,@file nvarchar(260),@offset bigint,@count bigint,@i int=1,@err int,@gap bigint;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'FrozenRolloverFixture',@XelPath,@g OUTPUT;
EXEC monitoring.RegisterXeBlockPlan @s,@g;
IF (SELECT COUNT(*) FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g)<>21 THROW 53036,'Plan count mismatch.',1;
SELECT 'CF01_ISOLATED_PLAN PASS' TestName,@s SourceId,@g StreamGeneration;
DECLARE @stop int=10;
WHILE @i<=@stop
BEGIN
 SELECT @file=FileName,@offset=FileOffset,@count=EventCount FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g AND BlockOrdinal=@i;
 EXEC monitoring.ImportXeBlock @s,@g,@file,@offset,@count,@cp,@version,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
 IF ISNULL(@status,'')<>'IMPORTED' OR @id IS NULL OR @rv IS NULL OR ISNULL(@cur,-1)<>@id THROW 53110,'Import failed.',1;
 SET @cp=@cur; SET @version=@rv;
 SELECT CONCAT('IA_BLOCK|',@i,'|',@id,'|',@offset,'|',@count);
 SET @i+=1;
END;
IF (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>10 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s)<>240 THROW 53111,'Partial import mismatch.',1;
SELECT CONCAT('IA_CURSOR|',@s,'|',CONVERT(varchar(36),@g),'|',@cp,'|',CONVERT(varchar(18),@version,1),'|',@@SPID);
SELECT 'IA05_PARTIAL_COMMIT PASS';
GO
