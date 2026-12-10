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
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52500,'Dedicated LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>8 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=8 AND MigrationName=N'XE block replay and idempotency') THROW 52501,'Expected repository version 8.',1;
DECLARE @s bigint,@g uniqueidentifier,@XelPath nvarchar(260),@InitialFile nvarchar(260),@InitialOffset bigint,@block bigint,@rv binary(8);
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL OR @XelPath<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52502,'Unexpected LAB cursor or path.',1;
DECLARE @blocksBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),@rawBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),@cpBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
:r importer/00-stage.sql
CREATE TABLE #Observed(SampleNo int NOT NULL,FileOffset bigint NOT NULL,EventName nvarchar(256) NOT NULL,EventTimestampUTC datetime2(7) NOT NULL,EventData nvarchar(max) NOT NULL);
CREATE INDEX IX_Observed ON #Observed(SampleNo,FileOffset);
CREATE TABLE #Target(SampleNo int NOT NULL,SessionAddress varbinary(8) NOT NULL,TargetData nvarchar(max) NULL);
SELECT TOP(0) CONVERT(int,0) SampleNo,s.address,s.create_time,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks INTO #Runtime FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i;
DECLARE @n int=1,@xml xml,@path nvarchar(4000),@active nvarchar(260),@readNo int=1;
-- Four target observations bracket three independent, unfiltered materializations.
WHILE @n<=4
BEGIN
 INSERT #Runtime SELECT @n,s.address,s.create_time,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
 IF @@ROWCOUNT<>1 THROW 52503,'Expected running XE session.',1;
 INSERT #Target SELECT @n,s.address,t.target_data FROM sys.dm_xe_sessions s JOIN sys.dm_xe_session_targets t ON t.event_session_address=s.address WHERE s.name=N'TriggerMonitoringLabXE' AND t.target_name=N'event_file';
 IF @@ROWCOUNT<>1 THROW 52504,'Expected one target.',1;
 SELECT CONCAT('BC_TARGET|',SampleNo,'|',TargetData) FROM #Target WHERE SampleNo=@n;
 SET @xml=NULL;SET @path=NULL;
 SELECT @xml=TRY_CONVERT(xml,TargetData) FROM #Target WHERE SampleNo=@n;
 IF @xml IS NULL OR @xml.value('count(/EventFileTarget/File/@name)','int')<>1 THROW 52505,'Unexpected target XML.',1;
 SET @path=@xml.value('(/EventFileTarget/File/@name)[1]','nvarchar(4000)');
 IF @path IS NULL OR DATALENGTH(@path)>520 OR @path COLLATE Latin1_General_100_BIN2 NOT LIKE N'/var/opt/mssql/log/TriggerMonitoringLabXE[_]%.xel' OR CHARINDEX(N'/',SUBSTRING(@path,LEN(N'/var/opt/mssql/log/')+1,4000))>0 OR CHARINDEX(N'*',@path)>0 OR CHARINDEX(N'?',@path)>0 THROW 52506,'Unexpected target path.',1;
 IF @n=1 SET @active=@path;
 IF @active COLLATE Latin1_General_100_BIN2<>@path COLLATE Latin1_General_100_BIN2 THROW 52507,'Target file changed; preserve evidence.',1;
 IF @n<=3
 BEGIN
  TRUNCATE TABLE #XeStage;
  SET @XelPath=@active;
:r importer/01-xel-reader.sql
  IF NOT EXISTS(SELECT 1 FROM #XeStage) OR EXISTS(SELECT 1 FROM #XeStage WHERE FileName<>@active COLLATE Latin1_General_100_BIN2) THROW 52508,'Exact file read did not return expected rows.',1;
  INSERT #Observed SELECT @n,FileOffset,EventName,EventTimestampUTC,EventData FROM #XeStage;
  SELECT CONCAT('BC_READ|',@n,'|',COUNT_BIG(*),'|',COUNT(DISTINCT FileOffset),'|',MAX(FileOffset),'|',SUM(CONVERT(bigint,DATALENGTH(EventData)))) FROM #XeStage;
  IF @n<3 WAITFOR DELAY '00:00:06';
 END;
 SET @n+=1;
END;
SELECT CONCAT('BC_ACTIVE|',@active);
SELECT CONCAT('BC_RUNTIME|',SampleNo,'|',CONVERT(varchar(34),address,1),'|',CONVERT(varchar(33),create_time,126),'|',CONVERT(varchar(33),sqlserver_start_time,126),'|',ms_ticks,'|',dropped_event_count,'|',dropped_buffer_count) FROM #Runtime ORDER BY SampleNo;
IF (SELECT COUNT(DISTINCT address) FROM #Runtime)<>1 OR (SELECT COUNT(DISTINCT sqlserver_start_time) FROM #Runtime)<>1 OR EXISTS(SELECT 1 FROM #Target t JOIN #Runtime r ON r.SampleNo=t.SampleNo WHERE t.SessionAddress<>r.address) THROW 52509,'Runtime observation changed.',1;
IF EXISTS(SELECT 1 FROM (SELECT ms_ticks,dropped_event_count,dropped_buffer_count,LAG(ms_ticks) OVER(ORDER BY SampleNo) pt,LAG(dropped_event_count) OVER(ORDER BY SampleNo) pe,LAG(dropped_buffer_count) OVER(ORDER BY SampleNo) pb FROM #Runtime) q WHERE ms_ticks<pt OR dropped_event_count<pe OR dropped_buffer_count<pb) THROW 52510,'Runtime counters regressed.',1;
SELECT 'BC01_ACTIVE_PATH_STABLE PASS';
SELECT 'BC02_THREE_MATERIALIZED_READS PASS';
-- Full binary multiset, including length and multiplicity. No hash-only identity.
SELECT SampleNo,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName) NameBytes,DATALENGTH(EventName) NameLength,CONVERT(varbinary(max),EventData) PayloadBytes,DATALENGTH(EventData) PayloadLength,COUNT_BIG(*) Multiplicity
INTO #Multiset FROM #Observed
GROUP BY SampleNo,FileOffset,EventTimestampUTC,CONVERT(varbinary(512),EventName),DATALENGTH(EventName),CONVERT(varbinary(max),EventData),DATALENGTH(EventData);
SELECT SampleNo,FileOffset,COUNT_BIG(*) Events,SUM(CONVERT(bigint,DATALENGTH(EventData))) Bytes INTO #Summary FROM #Observed GROUP BY SampleNo,FileOffset;
SELECT FileOffset,MAX(CASE WHEN SampleNo=1 THEN Events END) Events1,MAX(CASE WHEN SampleNo=2 THEN Events END) Events2,MAX(CASE WHEN SampleNo=3 THEN Events END) Events3 INTO #Compare FROM #Summary GROUP BY FileOffset;
-- EXCEPT both directions, including offset, for successive sample pairs.
SELECT FileOffset INTO #Changed12 FROM (
 SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=1
 EXCEPT SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=2
) d
UNION
SELECT FileOffset FROM (
 SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=2
 EXCEPT SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=1
) d;
SELECT FileOffset INTO #Changed23 FROM (
 SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=2
 EXCEPT SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=3
) d
UNION
SELECT FileOffset FROM (
 SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=3
 EXCEPT SELECT FileOffset,EventTimestampUTC,NameBytes,NameLength,PayloadBytes,PayloadLength,Multiplicity FROM #Multiset WHERE SampleNo=2
) d;
DECLARE @max1 bigint=(SELECT MAX(FileOffset) FROM #Summary WHERE SampleNo=1),@max2 bigint=(SELECT MAX(FileOffset) FROM #Summary WHERE SampleNo=2),@max3 bigint=(SELECT MAX(FileOffset) FROM #Summary WHERE SampleNo=3);
SELECT c.*,CASE WHEN d.FileOffset IS NULL THEN 0 ELSE 1 END Changed12,CASE WHEN e.FileOffset IS NULL THEN 0 ELSE 1 END Changed23,
 CASE WHEN c.Events1 IS NOT NULL AND c.Events2 IS NOT NULL AND c.Events3 IS NOT NULL AND d.FileOffset IS NULL AND e.FileOffset IS NULL AND c.FileOffset<@max1 AND c.FileOffset<@max2 AND c.FileOffset<@max3 THEN 'STABLE_NON_TAIL_CANDIDATE'
 WHEN c.FileOffset=@max3 THEN 'DEFER_ACTIVE_TAIL' ELSE 'DEFER_UNVERIFIED' END Classification
INTO #Decision FROM #Compare c LEFT JOIN #Changed12 d ON d.FileOffset=c.FileOffset LEFT JOIN #Changed23 e ON e.FileOffset=c.FileOffset;
SELECT CONCAT('BC_BLOCK|',FileOffset,'|',COALESCE(CONVERT(varchar(20),Events1),'ABSENT'),'|',COALESCE(CONVERT(varchar(20),Events2),'ABSENT'),'|',COALESCE(CONVERT(varchar(20),Events3),'ABSENT'),'|',Changed12,'|',Changed23,'|',Classification) FROM #Decision ORDER BY FileOffset;
SELECT CONCAT('BC_SUMMARY|',Classification,'|',COUNT_BIG(*)) FROM #Decision GROUP BY Classification;
SELECT CONCAT('BC_TAILS|',@max1,'|',@max2,'|',@max3);
IF NOT EXISTS(SELECT 1 FROM #Decision WHERE FileOffset=@max3 AND Classification='DEFER_ACTIVE_TAIL') THROW 52511,'Latest tail not deferred.',1;
IF EXISTS(SELECT 1 FROM #Decision WHERE Classification='STABLE_NON_TAIL_CANDIDATE' AND (Changed12=1 OR Changed23=1 OR Events1 IS NULL OR Events2 IS NULL OR Events3 IS NULL OR FileOffset>=@max1 OR FileOffset>=@max2 OR FileOffset>=@max3)) THROW 52512,'Unsafe candidate classification.',1;
SELECT 'BC03_EXACT_MULTISET_COMPARISON PASS';
SELECT 'BC04_ACTIVE_TAIL_DEFERRED PASS';
SELECT 'BC05_CANDIDATE_POLICY PASS';
-- Any previously observed non-tail mutation is important contrary evidence.
IF EXISTS(SELECT 1 FROM #Decision WHERE (FileOffset<@max1 AND Changed12=1 AND Events1 IS NOT NULL) OR (FileOffset<@max2 AND Changed23=1 AND Events2 IS NOT NULL))
 SELECT 'BC_NON_TAIL_MUTATION OBSERVED';
ELSE SELECT 'BC_NON_TAIL_MUTATION NOT_OBSERVED';
SELECT 'BC_COMPLETENESS UNPROVEN';
SELECT 'BC_RUNTIME_CONTINUITY UNCERTAIN';
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @cpBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint) THROW 52513,'Repository counts changed.',1;
SET @XelPath=NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL THROW 52514,'Unexpected durable checkpoint.',1;
SELECT 'BC06_REPOSITORY_PROTECTION PASS';
GO
