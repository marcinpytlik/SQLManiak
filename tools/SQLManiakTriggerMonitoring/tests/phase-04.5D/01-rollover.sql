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
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52600,'Dedicated LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>8 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=8 AND MigrationName=N'XE block replay and idempotency') THROW 52601,'Expected repository version 8.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THROW 52602,'Main LAB XE not running.',1;
IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringRolloverLabXE') THROW 52603,'Prior rollover session retained; inspect before retry.',1;
DECLARE @s bigint,@g uniqueidentifier,@XelPath nvarchar(260),@InitialFile nvarchar(260),@InitialOffset bigint,@block bigint,@rv binary(8);
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL OR @XelPath<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52604,'Unexpected main cursor.',1;
DECLARE @blocksBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),@rawBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),@cpBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
SELECT address,dropped_event_count,dropped_buffer_count INTO #MainBefore FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE';
DECLARE @run varchar(32)=REPLACE(CONVERT(varchar(36),NEWID()),'-',''),@prefix nvarchar(260),@ddl nvarchar(max);
SET @prefix=N'/var/opt/mssql/log/RolloverProbe_'+@run;
-- Filter only this connection AND an intentional marker in the statement.
-- Workload marker deliberately contains no word TRIGGER; main statement filter
-- may still capture diagnostic statements/DDL. Do not promise zero main events.
SET @ddl=N'CREATE EVENT SESSION TriggerMonitoringRolloverLabXE ON SERVER
ADD EVENT sqlserver.sql_statement_completed(WHERE ([sqlserver].[session_id]=('+CONVERT(nvarchar(12),@@SPID)+N') AND [sqlserver].[like_i_sql_unicode_string]([statement],N''%RO_PAYLOAD_MARKER%''))),
ADD EVENT sqlserver.sp_statement_completed(WHERE ([sqlserver].[session_id]=('+CONVERT(nvarchar(12),@@SPID)+N') AND [sqlserver].[like_i_sql_unicode_string]([statement],N''%RO_PAYLOAD_MARKER%'')))
ADD TARGET package0.event_file(SET filename=N'''+@prefix+N'.xel'',max_file_size=2,max_rollover_files=4)
WITH (MAX_DISPATCH_LATENCY=1 SECONDS,STARTUP_STATE=OFF,EVENT_RETENTION_MODE=ALLOW_SINGLE_EVENT_LOSS);';
SELECT CONCAT('RO_DDL|',@ddl);
EXEC sys.sp_executesql @ddl;
ALTER EVENT SESSION TriggerMonitoringRolloverLabXE ON SERVER STATE=START;
SELECT CONCAT('RO_RUN|',@run,'|',@prefix,'|SPID=',@@SPID);
SELECT 'RO01_ISOLATED_SESSION PASS';
CREATE TABLE #Target(SampleNo int NOT NULL,Address varbinary(8) NOT NULL,TargetData nvarchar(max) NULL,DroppedEvents bigint NOT NULL,DroppedBuffers bigint NOT NULL);
CREATE TABLE #Sequence(Ordinal int IDENTITY(1,1) PRIMARY KEY,FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL UNIQUE,FirstSample int NOT NULL);
DECLARE @i int=0,@j int,@xml xml,@path nvarchar(4000),@last nvarchar(260),@work nvarchar(max),@sink int,@first nvarchar(260),@second nvarchar(260),@third nvarchar(260);
-- Bounded workload: at most 60 rounds x 12 statements of about 16KB text.
-- Payload is a SQL comment with unique round/item suffix, no user data.
WHILE @i<=60
BEGIN
 INSERT #Target SELECT @i,s.address,t.target_data,s.dropped_event_count,s.dropped_buffer_count
 FROM sys.dm_xe_sessions s JOIN sys.dm_xe_session_targets t ON s.address=t.event_session_address
 WHERE s.name=N'TriggerMonitoringRolloverLabXE' AND t.target_name=N'event_file';
 IF @@ROWCOUNT<>1 THROW 52605,'Rollover target missing.',1;
 SELECT CONCAT('RO_TARGET|',SampleNo,'|',TargetData) FROM #Target WHERE SampleNo=@i;
 SELECT @xml=TRY_CONVERT(xml,TargetData) FROM #Target WHERE SampleNo=@i;
 IF @xml IS NULL OR @xml.value('count(/EventFileTarget)','int')<>1 THROW 52606,'Unexpected target XML.',1;
 IF @i=0 AND @xml.value('count(/EventFileTarget/File)','int')=0
 BEGIN
  SELECT 'RO_INITIAL_FILE_NOT_YET_OBSERVED';
 END
 ELSE
 BEGIN
 IF @xml.value('count(/EventFileTarget/File/@name)','int')<>1 THROW 52606,'Unexpected target file XML.',1;
 SET @path=@xml.value('(/EventFileTarget/File/@name)[1]','nvarchar(4000)');
 IF @path IS NULL OR DATALENGTH(@path)>520 OR LEFT(@path,LEN(@prefix)+1) COLLATE Latin1_General_100_BIN2<>(@prefix+N'_') COLLATE Latin1_General_100_BIN2 OR RIGHT(@path,4)<>N'.xel' THROW 52607,'Unexpected isolated path.',1;
 IF @last IS NULL OR @last COLLATE Latin1_General_100_BIN2<>@path COLLATE Latin1_General_100_BIN2
 BEGIN
  IF EXISTS(SELECT 1 FROM #Sequence WHERE FileName=@path COLLATE Latin1_General_100_BIN2) THROW 52608,'Previously observed path reappeared.',1;
  INSERT #Sequence(FileName,FirstSample) VALUES(@path,@i);
  SELECT CONCAT('RO_SWITCH|',SCOPE_IDENTITY(),'|',@i,'|',@path);
  SET @last=@path;
 END;
 END; -- file observation
 IF (SELECT COUNT(*) FROM #Sequence)>=3 BREAK;
 IF @i=60 BREAK;
 SET @j=1;
 WHILE @j<=12
 BEGIN
  SET @work=N'SET @sink=1 /* RO_PAYLOAD_MARKER '+CONVERT(nvarchar(12),@i)+N':'+CONVERT(nvarchar(12),@j)+N' '+REPLICATE(CONVERT(nvarchar(max),N'X'),8000)+N' */;';
  EXEC sys.sp_executesql @work,N'@sink int OUTPUT',@sink OUTPUT;
  SET @j+=1;
 END;
 SET @i+=1;
 WAITFOR DELAY '00:00:01.100';
END;
SELECT CONCAT('RO_WORKLOAD|Rounds=',@i,'|Statements=',@i*12);
IF (SELECT COUNT(*) FROM #Sequence)<>3 THROW 52609,'Two observed rollovers not achieved within bound; retain session and files.',1;
IF (SELECT COUNT(DISTINCT Address) FROM #Target)<>1 OR EXISTS(SELECT 1 FROM #Target WHERE DroppedEvents<>0 OR DroppedBuffers<>0) THROW 52610,'Runtime address changed or loss reported.',1;
SELECT 'RO02_BOUNDED_WORKLOAD PASS';
SELECT 'RO03_NATURAL_ROLLOVER PASS';
SELECT 'RO04_ACTIVE_FILE_TRANSITIONS PASS';
SELECT @first=FileName FROM #Sequence WHERE Ordinal=1;
SELECT @second=FileName FROM #Sequence WHERE Ordinal=2;
SELECT @third=FileName FROM #Sequence WHERE Ordinal=3;
SELECT CONCAT('RO_ORDER|',Ordinal,'|',FirstSample,'|',FileName) FROM #Sequence ORDER BY Ordinal;
:r importer/00-stage.sql
SET @XelPath=@first;
:r importer/01-xel-reader.sql
IF NOT EXISTS(SELECT 1 FROM #XeStage) OR EXISTS(SELECT 1 FROM #XeStage WHERE FileName<>@first COLLATE Latin1_General_100_BIN2) THROW 52611,'First closed candidate unavailable.',1;
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Closed1 FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
WAITFOR DELAY '00:00:02';
TRUNCATE TABLE #XeStage;
:r importer/01-xel-reader.sql
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Closed2 FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
IF EXISTS(SELECT * FROM #Closed1 EXCEPT SELECT * FROM #Closed2) OR EXISTS(SELECT * FROM #Closed2 EXCEPT SELECT * FROM #Closed1) THROW 52612,'Closed candidate changed.',1;
SELECT 'RO07_CLOSED_FILE_STABILITY PASS';
-- Stop only the dedicated probe to freeze its evidence for cursor testing.
ALTER EVENT SESSION TriggerMonitoringRolloverLabXE ON SERVER STATE=STOP;
TRUNCATE TABLE #XeStage;
SET @XelPath=@prefix+N'*.xel';
:r importer/01-xel-reader.sql
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #All FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
SELECT CONCAT('RO_FILE|',FileName,'|',COUNT_BIG(*),'|',COUNT(DISTINCT FileOffset),'|',MIN(FileOffset),'|',MAX(FileOffset),'|',CONVERT(varchar(33),MIN(EventTimestampUTC),126),'|',CONVERT(varchar(33),MAX(EventTimestampUTC),126)) FROM #XeStage GROUP BY FileName ORDER BY FileName;
IF (SELECT COUNT(DISTINCT FileName) FROM #All)<>3 OR EXISTS(SELECT 1 FROM #Sequence s WHERE NOT EXISTS(SELECT 1 FROM #All a WHERE a.FileName=s.FileName)) THROW 52613,'Unexpected retained file membership.',1;
IF EXISTS(SELECT * FROM #Closed1 EXCEPT SELECT * FROM #All WHERE FileName=@first COLLATE Latin1_General_100_BIN2) OR EXISTS(SELECT * FROM #All WHERE FileName=@first COLLATE Latin1_General_100_BIN2 EXCEPT SELECT * FROM #Closed1) THROW 52614,'Closed candidate changed after stop.',1;
SELECT @InitialFile=@first,@InitialOffset=MAX(FileOffset) FROM #All WHERE FileName=@first COLLATE Latin1_General_100_BIN2;
TRUNCATE TABLE #XeStage;
:r importer/01-xel-reader.sql
SELECT FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity INTO #Resume FROM #XeStage GROUP BY FileName,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
IF EXISTS(SELECT * FROM #Resume EXCEPT SELECT * FROM #All WHERE FileName<>@first COLLATE Latin1_General_100_BIN2) OR EXISTS(SELECT * FROM #All WHERE FileName<>@first COLLATE Latin1_General_100_BIN2 EXCEPT SELECT * FROM #Resume) THROW 52615,'Cross-file resume mismatch.',1;
SELECT CONCAT('RO_RESUME|',@InitialFile,'|',@InitialOffset,'|',COUNT_BIG(*),'|',COUNT(DISTINCT FileName)) FROM #XeStage;
SELECT 'RO08_CROSS_FILE_RESUME PASS';
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @cpBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint) THROW 52616,'Repository counts changed.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions s JOIN #MainBefore b ON b.address=s.address WHERE s.name=N'TriggerMonitoringLabXE' AND s.dropped_event_count>=b.dropped_event_count AND s.dropped_buffer_count>=b.dropped_buffer_count) THROW 52617,'Main XE observation changed.',1;
SELECT 'RO10_MAIN_LAB_PROTECTION PASS';
SELECT 'RO_COMPLETENESS UNPROVEN';
-- Remove only the test definition, retain its uniquely named files as evidence.
DROP EVENT SESSION TriggerMonitoringRolloverLabXE ON SERVER;
SELECT 'RO_TEST_SESSION_REMOVED PASS';
GO
