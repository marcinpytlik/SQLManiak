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
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52400,'Dedicated LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>8 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=8 AND MigrationName=N'XE block replay and idempotency') THROW 52401,'Expected repository version 8.',1;
DECLARE @s bigint,@g uniqueidentifier,@XelPath nvarchar(260),@InitialFile nvarchar(260),@InitialOffset bigint,@block bigint,@rv binary(8);
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL OR @XelPath<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52402,'Unexpected LAB cursor or path.',1;
DECLARE @blocksBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),@rawBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),@cpBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
-- Record session counters independently before reading target DMV.
SELECT TOP(0) CONVERT(int,0) SampleNo,CONVERT(varchar(6),'BEFORE') Moment,SYSUTCDATETIME() SampleUTC,
 s.address,s.create_time,s.pending_buffers,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks
INTO #Runtime FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i;
CREATE TABLE #Target(SampleNo int NOT NULL,SampleUTC datetime2(7) NOT NULL,SessionAddress varbinary(8) NOT NULL,TargetName nvarchar(256) NOT NULL,ExecutionCount bigint NOT NULL,TargetData nvarchar(max) NULL);
CREATE TABLE #Active(SampleNo int NOT NULL PRIMARY KEY,FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL);
DECLARE @n int=1,@xml xml,@path nvarchar(4000);
WHILE @n<=3
BEGIN
 INSERT #Runtime SELECT @n,'BEFORE',SYSUTCDATETIME(),s.address,s.create_time,s.pending_buffers,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
 IF @@ROWCOUNT<>1 THROW 52403,'Session missing before target sample.',1;
 -- A single materialized target read per sample. Reading this DMV can flush XE buffers.
 INSERT #Target SELECT @n,SYSUTCDATETIME(),s.address,t.target_name,t.execution_count,t.target_data FROM sys.dm_xe_sessions s JOIN sys.dm_xe_session_targets t ON t.event_session_address=s.address WHERE s.name=N'TriggerMonitoringLabXE' AND t.target_name=N'event_file';
 IF @@ROWCOUNT<>1 THROW 52404,'Expected exactly one event_file target.',1;
 INSERT #Runtime SELECT @n,'AFTER',SYSUTCDATETIME(),s.address,s.create_time,s.pending_buffers,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
 IF @@ROWCOUNT<>1 THROW 52405,'Session missing after target sample.',1;
 SELECT CONCAT('AF_TARGET_XML|',SampleNo,'|',TargetData) FROM #Target WHERE SampleNo=@n;
 SET @xml=NULL;SET @path=NULL;
 SELECT @xml=TRY_CONVERT(xml,TargetData) FROM #Target WHERE SampleNo=@n;
 IF @xml IS NULL THROW 52406,'Target XML unavailable or invalid.',1;
 IF @xml.value('count(/EventFileTarget/File/@name)','int')<>1 THROW 52407,'Unexpected target XML shape; inspect evidence.',1;
 SET @path=@xml.value('(/EventFileTarget/File/@name)[1]','nvarchar(4000)');
 IF @path IS NULL OR LEN(@path)=0 OR DATALENGTH(@path)>520 OR @path COLLATE Latin1_General_100_BIN2 NOT LIKE N'/var/opt/mssql/log/TriggerMonitoringLabXE[_]%.xel' OR CHARINDEX(N'/',SUBSTRING(@path,LEN(N'/var/opt/mssql/log/')+1,4000))>0 THROW 52408,'Unexpected active file path.',1;
 INSERT #Active VALUES(@n,@path);
 SELECT CONCAT('AF_ACTIVE|',@n,'|',@path);
 IF @n<3 WAITFOR DELAY '00:00:01';
 SET @n+=1;
END;
SELECT 'AF01_TARGET_DISCOVERY PASS';
SELECT 'AF02_TARGET_XML_INSPECTION PASS';
SELECT 'AF03_ACTIVE_FILE_EXTRACTION PASS';
-- Do not use create_time equality as runtime identity after 04.5A.
SELECT CONCAT('AF_RUNTIME|',SampleNo,'|',Moment,'|',CONVERT(varchar(33),SampleUTC,126),'|',CONVERT(varchar(34),address,1),'|',CONVERT(varchar(33),create_time,126),'|',CONVERT(varchar(33),sqlserver_start_time,126),'|',ms_ticks,'|',pending_buffers,'|',dropped_event_count,'|',dropped_buffer_count) FROM #Runtime ORDER BY SampleNo,CASE Moment WHEN 'BEFORE' THEN 0 ELSE 1 END;
SELECT CONCAT('AF_TARGET_COUNTER|',SampleNo,'|',ExecutionCount) FROM #Target ORDER BY SampleNo;
IF (SELECT COUNT(DISTINCT address) FROM #Runtime)<>1 OR (SELECT COUNT(DISTINCT sqlserver_start_time) FROM #Runtime)<>1
 OR EXISTS(SELECT 1 FROM #Target t JOIN #Runtime r ON r.SampleNo=t.SampleNo WHERE t.SessionAddress<>r.address)
 THROW 52409,'Runtime observations changed.',1;
IF EXISTS(SELECT 1 FROM (SELECT ms_ticks,dropped_event_count,dropped_buffer_count,LAG(ms_ticks) OVER(ORDER BY SampleNo,CASE Moment WHEN 'BEFORE' THEN 0 ELSE 1 END) prevTicks,LAG(dropped_event_count) OVER(ORDER BY SampleNo,CASE Moment WHEN 'BEFORE' THEN 0 ELSE 1 END) prevEvents,LAG(dropped_buffer_count) OVER(ORDER BY SampleNo,CASE Moment WHEN 'BEFORE' THEN 0 ELSE 1 END) prevBuffers FROM #Runtime) q WHERE ms_ticks<prevTicks OR dropped_event_count<prevEvents OR dropped_buffer_count<prevBuffers) THROW 52410,'Runtime counters regressed.',1;
IF (SELECT COUNT(DISTINCT FileName) FROM #Active)<>1 THROW 52411,'Active file changed during samples; rollover evidence requires separate review.',1;
SELECT 'AF06_REPEATED_OBSERVATION PASS';
SELECT 'AF_RUNTIME_CONTINUITY UNCERTAIN';
:r importer/00-stage.sql
:r importer/01-xel-reader.sql
:r importer/02-block-summary.sql
SELECT CONCAT('AF_SQL_FILE|',FileName,'|',COUNT_BIG(*),'|',SUM(EventCount),'|',MIN(FileOffset),'|',MAX(FileOffset)) FROM #XeBlocks GROUP BY FileName ORDER BY FileName;
IF NOT EXISTS(SELECT 1 FROM #XeBlocks b JOIN #Active a ON a.FileName=b.FileName) THROW 52412,'Observed target file returned no events; inspect before accepting.',1;
SELECT 'AF05_SQL_INVENTORY_CORRELATION PASS';
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @cpBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint) THROW 52413,'Repository counts changed.',1;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL THROW 52414,'Unexpected durable checkpoint.',1;
SELECT 'AF08_REPOSITORY_PROTECTION PASS';
GO
