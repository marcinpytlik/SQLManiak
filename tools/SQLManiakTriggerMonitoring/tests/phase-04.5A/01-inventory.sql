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
DECLARE @sessionId int;
SELECT @sessionId=event_session_id FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringLabXE';
-- Preserve native DMV data types without conversion through a datetime variable.
SELECT s.name,s.address,s.create_time,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks INTO #RuntimeBefore FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
IF @sessionId IS NULL OR (SELECT COUNT(*) FROM #RuntimeBefore)<>1 THROW 52303,'Expected running LAB XE.',1;
SELECT CONCAT('INV_RUNTIME_TYPE|',t.name,'|scale=',c.scale,'|precision=',c.precision)
FROM tempdb.sys.columns c JOIN tempdb.sys.types t ON t.user_type_id=c.user_type_id
WHERE c.object_id=OBJECT_ID('tempdb..#RuntimeBefore') AND c.name=N'create_time';
SELECT CONCAT('INV_RUNTIME_BEFORE|',name,'|',CONVERT(varchar(34),address,1),'|',CONVERT(varchar(33),create_time,126)) FROM #RuntimeBefore;
SELECT CONCAT('INV_RUNTIME_LEGACY_CONVERSION|',CONVERT(varchar(33),CONVERT(datetime,create_time),126),'|ExactMatch=',CASE WHEN create_time=CONVERT(datetime,create_time) THEN 1 ELSE 0 END) FROM #RuntimeBefore;
SELECT 'INV_CONFIG|'+CONVERT(varchar(20),@s)+'|'+CONVERT(varchar(36),@g)+'|'+@XelPath;
SELECT CONCAT('INV_SESSION|',s.name,'|',s.startup_state,'|',CONVERT(varchar(33),r.create_time,126)) FROM sys.server_event_sessions s JOIN #RuntimeBefore r ON r.name=s.name WHERE s.event_session_id=@sessionId;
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
SELECT s.name,s.address,s.create_time,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks INTO #RuntimeAfter FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
SELECT CONCAT('INV_RUNTIME_AFTER|',name,'|',CONVERT(varchar(34),address,1),'|',CONVERT(varchar(33),create_time,126)) FROM #RuntimeAfter;
-- Inventory acceptance is not continuity acceptance. Native create_time is
-- experimentally unstable (see 04.5A.2); no arbitrary tolerance is applied.
IF (SELECT COUNT(*) FROM #RuntimeAfter)<>1
 OR EXISTS(SELECT name,address,sqlserver_start_time FROM #RuntimeBefore EXCEPT SELECT name,address,sqlserver_start_time FROM #RuntimeAfter)
 OR EXISTS(SELECT name,address,sqlserver_start_time FROM #RuntimeAfter EXCEPT SELECT name,address,sqlserver_start_time FROM #RuntimeBefore)
 OR EXISTS(SELECT 1 FROM #RuntimeBefore b CROSS JOIN #RuntimeAfter a WHERE a.ms_ticks<b.ms_ticks OR a.dropped_event_count<b.dropped_event_count OR a.dropped_buffer_count<b.dropped_buffer_count)
 THROW 52306,'XE runtime observation changed or counters regressed.',1;
SELECT CONCAT('INV_RUNTIME_COUNTERS|EngineStart=',CONVERT(varchar(33),a.sqlserver_start_time,126),'|TicksBefore=',b.ms_ticks,'|TicksAfter=',a.ms_ticks,'|DroppedEventsBefore=',b.dropped_event_count,'|DroppedEventsAfter=',a.dropped_event_count,'|DroppedBuffersBefore=',b.dropped_buffer_count,'|DroppedBuffersAfter=',a.dropped_buffer_count)
FROM #RuntimeBefore b CROSS JOIN #RuntimeAfter a;
IF EXISTS(SELECT create_time FROM #RuntimeBefore EXCEPT SELECT create_time FROM #RuntimeAfter)
 SELECT 'INV_RUNTIME_TIMESTAMP_VARIATION OBSERVED';
ELSE SELECT 'INV_RUNTIME_TIMESTAMP_VARIATION NOT_OBSERVED';
SELECT 'INV_RUNTIME_OBSERVATION PASS';
SELECT 'INV_RUNTIME_CONTINUITY UNCERTAIN';
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @cpBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint)
 THROW 52307,'Repository counts changed during sample.',1;
SELECT 'INV_SQL_READ_ONLY PASS';
GO
