USE master;
GO
IF EXISTS (SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE')
 ALTER EVENT SESSION TriggerMonitoringLabXE ON SERVER STATE=STOP;
IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringLabXE')
 DROP EVENT SESSION TriggerMonitoringLabXE ON SERVER;
GO
-- Retain lab database and XEL for inspection; remove manually only on dedicated LAB.
