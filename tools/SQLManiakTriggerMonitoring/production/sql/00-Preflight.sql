-- Read-only inventory. Execute against master. No DDL, no configuration changes.
SET NOCOUNT ON;
SELECT CONVERT(nvarchar(128),SERVERPROPERTY('ServerName')) AS ServerName,
 CONVERT(nvarchar(128),SERVERPROPERTY('ComputerNamePhysicalNetBIOS')) AS PhysicalNode,
 CONVERT(int,SERVERPROPERTY('IsClustered')) AS IsClustered,
 CONVERT(int,SERVERPROPERTY('ProductMajorVersion')) AS MajorVersion,
 CONVERT(nvarchar(128),SERVERPROPERTY('ProductVersion')) AS ProductVersion,
 CONVERT(nvarchar(128),SERVERPROPERTY('Edition')) AS Edition,
 CONVERT(int,SERVERPROPERTY('EngineEdition')) AS EngineEdition,
 CONVERT(nvarchar(128),SERVERPROPERTY('Collation')) AS ServerCollation,
 SYSUTCDATETIME() AS ObservedUTC;
SELECT host_platform,host_distribution,host_release FROM sys.dm_os_host_info;
SELECT servicename,status_desc,startup_type_desc FROM sys.dm_server_services;
SELECT name,value_in_use FROM sys.configurations WHERE name='Database Mail XPs';
SELECT name,state_desc,is_read_only FROM sys.databases WHERE name IN(N'msdb',N'SQLManiakTriggerMonitoring',N'TriggerMonitoringLab');
SELECT name,enabled FROM msdb.dbo.sysjobs WHERE name LIKE N'SQLManiakTriggerMonitoring-%';
SELECT name FROM msdb.dbo.sysmail_profile;
SELECT name,startup_state FROM sys.server_event_sessions WHERE name LIKE N'SQLManiakTriggerMonitoring%';
