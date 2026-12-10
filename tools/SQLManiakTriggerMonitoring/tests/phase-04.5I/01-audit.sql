USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
DECLARE @tables table(Name sysname PRIMARY KEY);
INSERT @tables VALUES(N'SchemaVersion'),(N'Source'),(N'MonitoredTrigger'),(N'ObjectGeneration'),(N'XeImportedBlock'),(N'XeRawEvent'),(N'XeCheckpoint'),(N'TriggerObservation'),(N'TriggerIncident'),(N'TriggerState'),(N'XeClassifiedEvent'),(N'AlertHistory'),(N'AlertOutbox'),(N'MonitoringRun'),(N'MonitoringGap'),(N'MonitoringError'),(N'XeStream'),(N'XeStreamGap'),(N'XeBlockPlan');
IF EXISTS(SELECT Name FROM @tables EXCEPT SELECT name FROM sys.tables WHERE schema_id=SCHEMA_ID(N'monitoring'))
 OR (SELECT COUNT(*) FROM sys.tables WHERE schema_id=SCHEMA_ID(N'monitoring'))<>19
 THROW 51700,'Unexpected table inventory.',1;
IF (SELECT COUNT(*) FROM sys.procedures WHERE schema_id=SCHEMA_ID(N'monitoring'))<>9
 OR EXISTS(SELECT name FROM (VALUES(N'ResolveTrigger'),(N'RegisterTrigger'),(N'ValidateTrigger'),(N'RegisterXeStream'),(N'ResolveXeCursor'),(N'ImportXeBlock'),(N'TransitionXeStream'),(N'RecordMissingXeCheckpoint'),(N'RegisterXeBlockPlan')) v(name) EXCEPT SELECT name FROM sys.procedures WHERE schema_id=SCHEMA_ID(N'monitoring'))
 THROW 51701,'Unexpected procedure inventory.',1;
SELECT 'IA01_SCHEMA_INVENTORY' TestName,'PASS' Result;
DECLARE @ledger table(V int PRIMARY KEY,N nvarchar(200));
INSERT @ledger VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition'),(10,N'XE stream gap integration'),(11,N'Ordered XE block plan');
IF EXISTS(SELECT V,N FROM @ledger EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>11
 THROW 51702,'Unexpected migration ledger.',1;
SELECT 'IA01_MIGRATION_LEDGER' TestName,'PASS' Result;
IF EXISTS(SELECT 1 FROM sys.foreign_keys WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring' AND (is_disabled=1 OR is_not_trusted=1))
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring' AND (is_disabled=1 OR is_not_trusted=1))
 THROW 51703,'Disabled or untrusted constraint.',1;
IF (SELECT COUNT(*) FROM sys.foreign_keys WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring')<>38 OR (SELECT COUNT(*) FROM sys.check_constraints WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring')<>44 THROW 53100,'Unexpected FK/check inventory.',1;
SELECT 'IA02_CONSTRAINT_AUDIT' TestName,'PASS' Result,
 (SELECT COUNT(*) FROM sys.foreign_keys WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring') FKCount,
 (SELECT COUNT(*) FROM sys.check_constraints WHERE OBJECT_SCHEMA_NAME(parent_object_id)=N'monitoring') CheckCount;
DECLARE @indexes table(TableName sysname,IndexName sysname,PRIMARY KEY(TableName,IndexName));
INSERT @indexes VALUES(N'ObjectGeneration',N'UX_ObjectGeneration_Open'),(N'TriggerIncident',N'UX_TriggerIncident_Open'),(N'XeClassifiedEvent',N'UX_XeClassifiedEvent_Target'),(N'XeClassifiedEvent',N'UX_XeClassifiedEvent_Unresolved'),(N'AlertHistory',N'UX_AlertHistory_Incident'),(N'AlertHistory',N'UX_AlertHistory_Gap'),(N'AlertHistory',N'UX_AlertHistory_Error'),(N'XeStream',N'UX_XeStream_Active'),(N'XeStreamGap',N'UX_XeStreamGap_Open');
IF EXISTS(SELECT TableName,IndexName FROM @indexes EXCEPT SELECT OBJECT_NAME(object_id),name FROM sys.indexes WHERE OBJECT_SCHEMA_NAME(object_id)=N'monitoring' AND is_unique=1 AND has_filter=1 AND is_disabled=0)
 OR EXISTS(SELECT 1 FROM sys.indexes WHERE OBJECT_SCHEMA_NAME(object_id)=N'monitoring' AND is_disabled=1)
 THROW 51704,'Required index missing or disabled.',1;
SELECT 'IA02_INDEX_AUDIT' TestName,'PASS' Result;
IF EXISTS(SELECT 1 FROM sys.sql_modules WHERE OBJECT_SCHEMA_NAME(object_id)=N'monitoring' AND (uses_quoted_identifier=0 OR uses_ansi_nulls=0))
 THROW 51705,'Invalid module SET options.',1;
SELECT 'IA02_MODULE_SET_OPTIONS' TestName,'PASS' Result;
GO
