USE master;
GO
-- Stop flushes buffered events; restart explicitly for subsequent tests.
ALTER EVENT SESSION TriggerMonitoringLabXE ON SERVER STATE=STOP;
GO
SELECT file_name,file_offset,object_name,timestamp_utc,TRY_CAST(event_data AS xml) AS EventXml
FROM sys.fn_xe_file_target_read_file(N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',NULL,NULL,NULL)
ORDER BY timestamp_utc,file_name,file_offset;
