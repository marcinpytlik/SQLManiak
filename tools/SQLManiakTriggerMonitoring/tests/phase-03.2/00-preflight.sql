USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
SELECT name,type_desc FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'Source',N'MonitoredTrigger',N'ObjectGeneration',N'ResolveTrigger',N'RegisterTrigger',N'ValidateTrigger');
IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2)
AND EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'Source',N'MonitoredTrigger',N'ObjectGeneration',N'ResolveTrigger',N'RegisterTrigger',N'ValidateTrigger'))
 THROW 51320,'Partial migration detected. Inspect before retry; no automatic cleanup.',1;
SELECT 'PREFLIGHT' TestName,'PASS' Result;
GO
