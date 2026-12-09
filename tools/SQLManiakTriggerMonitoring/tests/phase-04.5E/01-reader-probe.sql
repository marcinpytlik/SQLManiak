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
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52700,'Dedicated LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>8 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=8 AND MigrationName=N'XE block replay and idempotency') THROW 52701,'Expected repository version 8.',1;
IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringRolloverLabXE') THROW 52702,'Probe must be stopped and removed.',1;
DECLARE @s bigint,@g uniqueidentifier,@mainPath nvarchar(260),@mainFile nvarchar(260),@mainOffset bigint,@block bigint,@rv binary(8);
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@mainPath OUTPUT,@mainFile OUTPUT,@mainOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL OR @mainPath<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52703,'Unexpected main cursor.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THROW 52704,'Main XE not running.',1;
DECLARE @b bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),@r bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),@c bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
DECLARE @XelPath nvarchar(260)=N'$(CopyDirectory)/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770*.xel',
 @InitialFile nvarchar(260)=N'$(CopyDirectory)/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284554200000.xel',
 @InitialOffset bigint=1830912;
:r importer/00-stage.sql
BEGIN TRY
:r importer/01-xel-reader.sql
 SELECT CONCAT('MF_READER_RESULT|RETURNED|',COUNT_BIG(*),'|',COUNT(DISTINCT FileName)) FROM #XeStage;
 SELECT CONCAT('MF_FILE|',FileName,'|',COUNT_BIG(*),'|',COUNT(DISTINCT FileOffset),'|',MIN(FileOffset),'|',MAX(FileOffset)) FROM #XeStage GROUP BY FileName ORDER BY FileName;
END TRY
BEGIN CATCH
 SELECT CONCAT('MF_READER_RESULT|ERROR|',ERROR_NUMBER(),'|',ERROR_MESSAGE());
 SELECT CONCAT('MF_ROWS_AFTER_ERROR|',COUNT_BIG(*)) FROM #XeStage;
 IF N'$(Scenario)'=N'BASELINE' THROW;
END CATCH;
IF N'$(Scenario)'=N'BASELINE'
BEGIN
 IF (SELECT COUNT_BIG(*) FROM #XeStage)<>264 OR (SELECT COUNT(DISTINCT FileName) FROM #XeStage)<>2
 OR EXISTS(SELECT 1 FROM #XeStage WHERE FileName=@InitialFile COLLATE Latin1_General_100_BIN2)
 OR (SELECT COUNT_BIG(*) FROM #XeStage WHERE FileName=N'$(CopyDirectory)/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284674190000.xel')<>240
 OR (SELECT COUNT_BIG(*) FROM #XeStage WHERE FileName=N'$(CopyDirectory)/RolloverProbe_11D02B6F43C3435EA7F1D54BFFE80770_0_134413284784220000.xel')<>24
 THROW 52705,'Baseline fixture differs from accepted rollover evidence.',1;
 SELECT 'MF_BASELINE_RESUME PASS';
END;
IF @b<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @r<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @c<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint) THROW 52706,'Repository counts changed.',1;
SELECT 'MF_REPOSITORY_READ_ONLY PASS';
GO
