USE master;
GO
IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name=N'TriggerMonitoringLabXE')
 THROW 51000, 'LAB XE already exists; inspect before replacing.', 1;
GO
CREATE EVENT SESSION TriggerMonitoringLabXE ON SERVER
ADD EVENT sqlserver.sql_statement_completed(
 ACTION(sqlserver.database_name,sqlserver.server_principal_name,sqlserver.session_id,sqlserver.client_hostname,sqlserver.client_app_name,sqlserver.sql_text)
 WHERE ([sqlserver].[like_i_sql_unicode_string]([statement],N'%TRIGGER%'))),
ADD EVENT sqlserver.sp_statement_completed(
 ACTION(sqlserver.database_name,sqlserver.server_principal_name,sqlserver.session_id,sqlserver.client_hostname,sqlserver.client_app_name,sqlserver.sql_text)
 WHERE ([sqlserver].[like_i_sql_unicode_string]([statement],N'%TRIGGER%'))),
ADD EVENT sqlserver.object_altered(
 ACTION(sqlserver.database_name,sqlserver.server_principal_name,sqlserver.session_id,sqlserver.sql_text))
ADD TARGET package0.event_file(SET filename=N'/var/opt/mssql/log/TriggerMonitoringLabXE.xel',max_file_size=20,max_rollover_files=4)
WITH (MAX_DISPATCH_LATENCY=5 SECONDS,STARTUP_STATE=OFF);
GO
ALTER EVENT SESSION TriggerMonitoringLabXE ON SERVER STATE=START;
GO
