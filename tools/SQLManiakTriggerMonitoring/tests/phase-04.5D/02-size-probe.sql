USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 THROW 52620,'Dedicated LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THROW 52621,'Main XE not running.',1;
IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name IN(N'TriggerMonitoringRolloverLabXE',N'TriggerMonitoringSizeProbeXE')) THROW 52622,'Retained probe definition; inspect before retry.',1;
SELECT p.name PackageName,o.name TargetName,c.name ParameterName,c.type_name,c.column_value,c.description
FROM sys.dm_xe_objects o JOIN sys.dm_xe_packages p ON p.guid=o.package_guid
JOIN sys.dm_xe_object_columns c ON c.object_name=o.name AND c.object_package_guid=o.package_guid
WHERE p.name=N'package0' AND o.object_type=N'target' AND o.name=N'event_file' AND c.name IN(N'max_file_size',N'max_rollover_files');
DECLARE @run varchar(32)=REPLACE(CONVERT(varchar(36),NEWID()),'-',''),@size int=1,@ddl nvarchar(max),@ok int=0,@err int,@msg nvarchar(4000);
WHILE @size<=20
BEGIN
 SET @ddl=N'CREATE EVENT SESSION TriggerMonitoringSizeProbeXE ON SERVER
 ADD EVENT sqlserver.sql_statement_completed
 ADD TARGET package0.event_file(SET filename=N''/var/opt/mssql/log/SizeProbe_'+@run+N'_'+CONVERT(nvarchar(12),@size)+N'.xel'',max_file_size='+CONVERT(nvarchar(12),@size)+N',max_rollover_files=4)
 WITH (MAX_DISPATCH_LATENCY=1 SECONDS,STARTUP_STATE=OFF);';
 SET @err=NULL;SET @msg=NULL;
 BEGIN TRY
  EXEC sys.sp_executesql @ddl;
 END TRY
 BEGIN CATCH
  SET @err=ERROR_NUMBER();SET @msg=ERROR_MESSAGE();
 END CATCH;
 IF @err IS NULL
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringSizeProbeXE') THROW 52623,'Expected probe definition missing.',1;
  IF EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringSizeProbeXE') THROW 52624,'Unexpected running probe.',1;
  SELECT CONCAT('SIZE_PROBE|',@size,'|ACCEPTED');
  DROP EVENT SESSION TriggerMonitoringSizeProbeXE ON SERVER;
  SET @ok+=1;
 END
 ELSE
 BEGIN
  SELECT CONCAT('SIZE_PROBE|',@size,'|REJECTED|',@err,'|',@msg);
  IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringSizeProbeXE') THROW 52625,'Unexpected retained definition.',1;
  IF @err<>25641 OR @msg NOT LIKE N'%max_file_size%' THROW 52626,'Unexpected rejection; inspect evidence.',1;
 END;
 SET @size+=1;
END;
IF @ok=0 THROW 52627,'No accepted values in range.',1;
IF EXISTS(SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringSizeProbeXE') THROW 52628,'Probe cleanup failed.',1;
SELECT CONCAT('SIZE_PROBE_ACCEPTED_COUNT|',@ok);
SELECT 'SIZE_PROBE_COLLECTED';
GO
