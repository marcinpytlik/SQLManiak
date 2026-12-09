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
IF @@TRANCOUNT<>0 OR DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16
 THROW 52300,'Dedicated SQL Server 2022 LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>8 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=8 AND MigrationName=N'XE block replay and idempotency')
 THROW 52301,'Expected repository version 8.',1;
DECLARE @s bigint,@g uniqueidentifier,@XelPath nvarchar(260),@InitialFile nvarchar(260),@InitialOffset bigint,@block bigint,@rv binary(8);
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId
WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL OR @XelPath<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52302,'Unexpected LAB cursor or path.',1;
DECLARE @sessionId int,@runtimeStart datetime;
SELECT @sessionId=event_session_id FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringLabXE';
SELECT @runtimeStart=create_time FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE';
IF @sessionId IS NULL OR @runtimeStart IS NULL THROW 52303,'Expected running LAB XE.',1;
SELECT 'INV_CONFIG|'+CONVERT(varchar(20),@s)+'|'+CONVERT(varchar(36),@g)+'|'+@XelPath;
SELECT CONCAT('INV_SESSION|',name,'|',startup_state,'|',CONVERT(varchar(33),@runtimeStart,126)) FROM sys.server_event_sessions WHERE event_session_id=@sessionId;
SELECT CONCAT('INV_TARGET_FIELD|',f.name,'|',CONVERT(nvarchar(4000),f.value))
FROM sys.server_event_session_fields f JOIN sys.server_event_session_targets t
 ON t.event_session_id=f.event_session_id AND t.target_id=f.object_id
WHERE t.event_session_id=@sessionId AND t.name=N'event_file';
DECLARE @blocksBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),
 @rawBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),
 @cpBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
:r importer/00-stage.sql
:r importer/01-xel-reader.sql
:r importer/02-block-summary.sql
IF NOT EXISTS(SELECT 1 FROM #XeBlocks) THROW 52304,'No readable XEL evidence.',1;
SELECT CONCAT('INV_FILE|',FileName,'|',COUNT_BIG(*),'|',SUM(EventCount),'|',MIN(FileOffset),'|',MAX(FileOffset),'|',
 CONVERT(varchar(33),MIN(MinEventUTC),126),'|',CONVERT(varchar(33),MAX(MaxEventUTC),126),'|',SUM(PayloadBytes))
FROM #XeBlocks GROUP BY FileName ORDER BY FileName;
SELECT CONCAT('INV_TOTAL|',COUNT_BIG(*),'|',SUM(EventCount),'|',SUM(PayloadBytes)) FROM #XeBlocks;
IF (SELECT COUNT_BIG(*) FROM #XeStage)<>(SELECT SUM(EventCount) FROM #XeBlocks) THROW 52305,'Stage count mismatch.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE' AND create_time=@runtimeStart) THROW 52306,'XE runtime changed during sampling.',1;
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @cpBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint)
 THROW 52307,'Repository counts changed during sample.',1;
SELECT 'INV_SQL_READ_ONLY PASS';
GO
