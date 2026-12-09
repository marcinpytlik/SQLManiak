-- Phase 03.5, dedicated LAB only. Immutable after acceptance.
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
IF @@TRANCOUNT<>0 THROW 51600,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 51601,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 51602,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 51603,'Migration lock unavailable.',1;
 IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=1 AND MigrationName=N'Repository foundation')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2 AND MigrationName=N'Monitoring configuration and object identity')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=3 AND MigrationName=N'XE blocks raw events and checkpoints')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=4 AND MigrationName=N'Trigger observations state and incidents')
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5))
 THROW 51604,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.TriggerIncident',N'U') IS NULL OR OBJECT_ID(N'monitoring.MonitoredTrigger',N'U') IS NULL OR OBJECT_ID(N'monitoring.Source',N'U') IS NULL THROW 51605,'Prerequisite tables missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=5)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=5 AND MigrationName=N'Alert outbox and monitoring health')
   OR OBJECT_ID(N'monitoring.MonitoringRun',N'U') IS NULL OR OBJECT_ID(N'monitoring.MonitoringGap',N'U') IS NULL
   OR OBJECT_ID(N'monitoring.MonitoringError',N'U') IS NULL OR OBJECT_ID(N'monitoring.AlertHistory',N'U') IS NULL OR OBJECT_ID(N'monitoring.AlertOutbox',N'U') IS NULL
   OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'monitoring.AlertHistory') AND name=N'UX_AlertHistory_Incident' AND is_unique=1 AND has_filter=1 AND is_disabled=0)
   OR NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(N'monitoring.AlertOutbox') AND name=N'FK_AlertOutbox_Alert' AND is_disabled=0 AND is_not_trusted=0)
   THROW 51606,'Migration 0005 drift detected.',1;
 END
 ELSE
 BEGIN
  IF EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'MonitoringRun',N'MonitoringGap',N'MonitoringError',N'AlertHistory',N'AlertOutbox'))
   THROW 51607,'Partial migration or conflicting objects. Inspect before retry.',1;
  EXEC(N'CREATE TABLE monitoring.MonitoringRun
(
 RunId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_MonitoringRun PRIMARY KEY,
 SourceId bigint NOT NULL CONSTRAINT FK_MonitoringRun_Source REFERENCES monitoring.Source(SourceId),
 RunType varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL,
 StartedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 HeartbeatUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 EndedUTC datetime2(7) NULL,
 RunStatus varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL DEFAULT ''RUNNING'',
 Observations bigint NOT NULL DEFAULT 0,
 ImportedEvents bigint NOT NULL DEFAULT 0,
 ErrorCount bigint NOT NULL DEFAULT 0,
 RowVersion rowversion NOT NULL,
 CONSTRAINT UQ_MonitoringRun_Source UNIQUE NONCLUSTERED(SourceId,RunId),
 CONSTRAINT CK_MonitoringRun_Type CHECK(RunType IN(''IMPORT'',''OBSERVE'',''CLASSIFY'',''EVALUATE'',''DISPATCH'',''HEALTH'')),
 CONSTRAINT CK_MonitoringRun_Counters CHECK(Observations>=0 AND ImportedEvents>=0 AND ErrorCount>=0),
 CONSTRAINT CK_MonitoringRun_Times CHECK(HeartbeatUTC>=StartedUTC AND (EndedUTC IS NULL OR EndedUTC>=HeartbeatUTC)),
 CONSTRAINT CK_MonitoringRun_Status CHECK((RunStatus=''RUNNING'' AND EndedUTC IS NULL) OR (RunStatus IN(''SUCCEEDED'',''PARTIAL'',''FAILED'',''ABANDONED'') AND EndedUTC IS NOT NULL))
);
CREATE INDEX IX_MonitoringRun_Health ON monitoring.MonitoringRun(SourceId,RunType,StartedUTC DESC);
CREATE TABLE monitoring.MonitoringGap
(
 GapId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_MonitoringGap PRIMARY KEY,
 SourceId bigint NOT NULL CONSTRAINT FK_MonitoringGap_Source REFERENCES monitoring.Source(SourceId),
 TriggerId bigint NULL,
 DetectedRunId bigint NULL,
 GapType varchar(24) COLLATE Latin1_General_100_BIN2 NOT NULL,
 StartedUTC datetime2(7) NOT NULL,
 DetectedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 EndedUTC datetime2(7) NULL,
 Detail nvarchar(2048) NULL,
 CONSTRAINT UQ_MonitoringGap_Source UNIQUE NONCLUSTERED(SourceId,GapId),
 CONSTRAINT FK_MonitoringGap_Trigger FOREIGN KEY(SourceId,TriggerId) REFERENCES monitoring.MonitoredTrigger(SourceId,TriggerId),
 CONSTRAINT FK_MonitoringGap_Run FOREIGN KEY(SourceId,DetectedRunId) REFERENCES monitoring.MonitoringRun(SourceId,RunId),
 CONSTRAINT CK_MonitoringGap_Type CHECK(GapType IN(''XE_STOPPED'',''XEL_LOST'',''OBSERVATION_GAP'',''IMPORT_GAP'',''ENGINE_RESTART'',''CLOCK_CHANGE'',''OTHER'')),
 CONSTRAINT CK_MonitoringGap_Times CHECK(DetectedUTC>=StartedUTC AND (EndedUTC IS NULL OR EndedUTC>=StartedUTC))
);
CREATE INDEX IX_MonitoringGap_Open ON monitoring.MonitoringGap(SourceId,TriggerId,StartedUTC) WHERE EndedUTC IS NULL;
CREATE TABLE monitoring.MonitoringError
(
 ErrorId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_MonitoringError PRIMARY KEY,
 SourceId bigint NOT NULL CONSTRAINT FK_MonitoringError_Source REFERENCES monitoring.Source(SourceId),
 RunId bigint NULL,
 TriggerId bigint NULL,
 ErrorUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 Stage varchar(32) NOT NULL,
 ErrorNumber int NULL,
 ErrorMessage nvarchar(2048) NOT NULL,
 CONSTRAINT UQ_MonitoringError_Source UNIQUE NONCLUSTERED(SourceId,ErrorId),
 CONSTRAINT FK_MonitoringError_Run FOREIGN KEY(SourceId,RunId) REFERENCES monitoring.MonitoringRun(SourceId,RunId),
 CONSTRAINT FK_MonitoringError_Trigger FOREIGN KEY(SourceId,TriggerId) REFERENCES monitoring.MonitoredTrigger(SourceId,TriggerId),
 CONSTRAINT CK_MonitoringError_Text CHECK(LEN(Stage)>0 AND LEN(ErrorMessage)>0)
);
CREATE INDEX IX_MonitoringError_Time ON monitoring.MonitoringError(SourceId,ErrorUTC DESC);
CREATE TABLE monitoring.AlertHistory
(
 AlertId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_AlertHistory PRIMARY KEY,
 SourceId bigint NOT NULL CONSTRAINT FK_AlertHistory_Source REFERENCES monitoring.Source(SourceId),
 TriggerId bigint NULL,
 GenerationId bigint NULL,
 IncidentId bigint NULL,
 GapId bigint NULL,
 ErrorId bigint NULL,
 AlertType varchar(32) COLLATE Latin1_General_100_BIN2 NOT NULL,
 DecidedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 Subject nvarchar(255) NOT NULL,
 Body nvarchar(max) NOT NULL,
 CONSTRAINT FK_AlertHistory_Trigger FOREIGN KEY(SourceId,TriggerId) REFERENCES monitoring.MonitoredTrigger(SourceId,TriggerId),
 CONSTRAINT FK_AlertHistory_Incident FOREIGN KEY(TriggerId,GenerationId,IncidentId) REFERENCES monitoring.TriggerIncident(TriggerId,GenerationId,IncidentId),
 CONSTRAINT FK_AlertHistory_Gap FOREIGN KEY(SourceId,GapId) REFERENCES monitoring.MonitoringGap(SourceId,GapId),
 CONSTRAINT FK_AlertHistory_Error FOREIGN KEY(SourceId,ErrorId) REFERENCES monitoring.MonitoringError(SourceId,ErrorId),
 CONSTRAINT CK_AlertHistory_Subject CHECK(LEN(Subject)>0 AND DATALENGTH(Body)>0),
 CONSTRAINT CK_AlertHistory_Target CHECK(
 (IncidentId IS NOT NULL AND TriggerId IS NOT NULL AND GenerationId IS NOT NULL AND GapId IS NULL AND ErrorId IS NULL AND AlertType IN(''TRIGGER_DISABLED_TOO_LONG'',''CONTINUITY_UNCERTAIN'',''RECOVERY''))
 OR (IncidentId IS NULL AND TriggerId IS NULL AND GenerationId IS NULL AND GapId IS NOT NULL AND ErrorId IS NULL AND AlertType=''MONITORING_GAP'')
 OR (IncidentId IS NULL AND TriggerId IS NULL AND GenerationId IS NULL AND GapId IS NULL AND ErrorId IS NOT NULL AND AlertType=''MONITORING_ERROR''))
);
CREATE UNIQUE INDEX UX_AlertHistory_Incident ON monitoring.AlertHistory(IncidentId,AlertType) WHERE IncidentId IS NOT NULL;
CREATE UNIQUE INDEX UX_AlertHistory_Gap ON monitoring.AlertHistory(GapId,AlertType) WHERE GapId IS NOT NULL;
CREATE UNIQUE INDEX UX_AlertHistory_Error ON monitoring.AlertHistory(ErrorId,AlertType) WHERE ErrorId IS NOT NULL;
CREATE TABLE monitoring.AlertOutbox
(
 AlertId bigint NOT NULL CONSTRAINT PK_AlertOutbox PRIMARY KEY CONSTRAINT FK_AlertOutbox_Alert REFERENCES monitoring.AlertHistory(AlertId),
 DispatchStatus varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL DEFAULT ''PENDING'',
 AttemptCount int NOT NULL DEFAULT 0,
 NextAttemptUTC datetime2(7) NULL DEFAULT SYSUTCDATETIME(),
 LeaseToken uniqueidentifier NULL,
 LeaseUntilUTC datetime2(7) NULL,
 MailItemId int NULL,
 EnqueuedUTC datetime2(7) NULL,
 LastError nvarchar(2048) NULL,
 UpdatedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 RowVersion rowversion NOT NULL,
 CONSTRAINT CK_AlertOutbox_Attempts CHECK(AttemptCount>=0),
 CONSTRAINT CK_AlertOutbox_MailId CHECK(MailItemId IS NULL OR MailItemId>0),
 CONSTRAINT CK_AlertOutbox_State CHECK(
 (DispatchStatus IN(''PENDING'',''RETRY'') AND NextAttemptUTC IS NOT NULL AND LeaseToken IS NULL AND LeaseUntilUTC IS NULL AND MailItemId IS NULL AND EnqueuedUTC IS NULL)
 OR (DispatchStatus=''LEASED'' AND AttemptCount>0 AND NextAttemptUTC IS NULL AND LeaseToken IS NOT NULL AND LeaseUntilUTC IS NOT NULL AND MailItemId IS NULL AND EnqueuedUTC IS NULL)
 OR (DispatchStatus IN(''ENQUEUED'',''MAIL_SENT'',''MAIL_FAILED'') AND AttemptCount>0 AND NextAttemptUTC IS NULL AND LeaseToken IS NULL AND LeaseUntilUTC IS NULL AND MailItemId IS NOT NULL AND EnqueuedUTC IS NOT NULL)
 OR (DispatchStatus IN(''AMBIGUOUS'',''DEAD_LETTER'') AND AttemptCount>0 AND NextAttemptUTC IS NULL AND LeaseToken IS NULL AND LeaseUntilUTC IS NULL AND ((MailItemId IS NULL AND EnqueuedUTC IS NULL) OR (MailItemId IS NOT NULL AND EnqueuedUTC IS NOT NULL))))
);
CREATE INDEX IX_AlertOutbox_Ready ON monitoring.AlertOutbox(DispatchStatus,NextAttemptUTC,AlertId);
CREATE INDEX IX_AlertOutbox_Lease ON monitoring.AlertOutbox(LeaseUntilUTC) WHERE LeaseToken IS NOT NULL;
');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(5,N'Alert outbox and monitoring health');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
