USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52320,'Dedicated LAB required.',1;
-- Separate observational experiment. No event target query (which may flush buffers).
SELECT TOP(0) CONVERT(int,0) SampleNo, SYSUTCDATETIME() SampleUTC,
 s.name,s.address,s.create_time,s.pending_buffers,s.dropped_event_count,s.dropped_buffer_count,
 i.sqlserver_start_time,i.ms_ticks
INTO #Samples FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i;
DECLARE @n int=1;
WHILE @n<=40
BEGIN
 INSERT #Samples
 SELECT @n,SYSUTCDATETIME(),s.name,s.address,s.create_time,s.pending_buffers,s.dropped_event_count,s.dropped_buffer_count,i.sqlserver_start_time,i.ms_ticks
 FROM sys.dm_xe_sessions s CROSS JOIN sys.dm_os_sys_info i WHERE s.name=N'TriggerMonitoringLabXE';
 SET @n+=1;
 WAITFOR DELAY '00:00:00.250';
END;
SELECT SampleNo,SampleUTC,CONVERT(varchar(34),address,1) Address,create_time,sqlserver_start_time,ms_ticks,pending_buffers,dropped_event_count,dropped_buffer_count FROM #Samples ORDER BY SampleNo;
SELECT COUNT(*) Samples,COUNT(DISTINCT SampleNo) SampleNumbers,COUNT(DISTINCT address) Addresses,COUNT(DISTINCT create_time) ReportedCreateTimes,
 MIN(create_time) MinCreateTime,MAX(create_time) MaxCreateTime,
 DATEDIFF_BIG(microsecond,CONVERT(datetime2(7),MIN(create_time)),CONVERT(datetime2(7),MAX(create_time))) SpreadMicroseconds,
 COUNT(DISTINCT sqlserver_start_time) EngineStartValues
FROM #Samples;
SELECT create_time,COUNT(*) Occurrences FROM #Samples GROUP BY create_time ORDER BY create_time;
IF (SELECT COUNT(*) FROM #Samples)<>40 THROW 52321,'Session missing or duplicate in samples.',1;
SELECT 'RUNTIME_PROBE_COLLECTED' TestName;
GO
