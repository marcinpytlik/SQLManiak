-- Phase 03.4; immutable after LAB acceptance.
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
IF @@TRANCOUNT<>0 THROW 51500,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 51501,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 51502,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 51503,'Migration lock unavailable.',1;
 IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=1 AND MigrationName=N'Repository foundation')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2 AND MigrationName=N'Monitoring configuration and object identity')
 OR NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=3 AND MigrationName=N'XE blocks raw events and checkpoints')
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4))
 THROW 51504,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.ObjectGeneration',N'U') IS NULL OR OBJECT_ID(N'monitoring.MonitoredTrigger',N'U') IS NULL OR OBJECT_ID(N'monitoring.XeRawEvent',N'U') IS NULL OR OBJECT_ID(N'monitoring.XeImportedBlock',N'U') IS NULL
 THROW 51505,'Prerequisite tables missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=4)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=4 AND MigrationName=N'Trigger observations state and incidents')
   OR OBJECT_ID(N'monitoring.TriggerObservation',N'U') IS NULL OR OBJECT_ID(N'monitoring.TriggerIncident',N'U') IS NULL
   OR OBJECT_ID(N'monitoring.TriggerState',N'U') IS NULL OR OBJECT_ID(N'monitoring.XeClassifiedEvent',N'U') IS NULL
   OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'monitoring.TriggerIncident') AND name=N'UX_TriggerIncident_Open' AND is_unique=1 AND has_filter=1 AND is_disabled=0)
   OR NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(N'monitoring.TriggerState') AND name=N'FK_TriggerState_Incident' AND is_disabled=0 AND is_not_trusted=0)
   THROW 51506,'Migration 0004 drift detected.',1;
 END
 ELSE
 BEGIN
  IF EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'monitoring') AND name IN(N'TriggerObservation',N'TriggerIncident',N'TriggerState',N'XeClassifiedEvent',N'UQ_ObjectGeneration_Trigger',N'UQ_MonitoredTrigger_Source',N'UQ_XeRawEvent_Block'))
   THROW 51507,'Partial migration or conflicting objects. Inspect before retry.',1;
  EXEC(N'ALTER TABLE monitoring.ObjectGeneration ADD CONSTRAINT UQ_ObjectGeneration_Trigger UNIQUE NONCLUSTERED(TriggerId,GenerationId);
ALTER TABLE monitoring.MonitoredTrigger ADD CONSTRAINT UQ_MonitoredTrigger_Source UNIQUE NONCLUSTERED(SourceId,TriggerId);
ALTER TABLE monitoring.XeRawEvent ADD CONSTRAINT UQ_XeRawEvent_Block UNIQUE NONCLUSTERED(BlockId,RawEventId);

CREATE TABLE monitoring.TriggerObservation
(
 ObservationId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TriggerObservation PRIMARY KEY,
 TriggerId bigint NOT NULL CONSTRAINT FK_TriggerObservation_Trigger REFERENCES monitoring.MonitoredTrigger(TriggerId),
 GenerationId bigint NULL,
 ObservedUTC datetime2(7) NOT NULL,
 ObservedState varchar(10) COLLATE Latin1_General_100_BIN2 NOT NULL,
 IdentityStatus varchar(10) COLLATE Latin1_General_100_BIN2 NOT NULL,
 DatabaseId int NULL,
 DatabaseGuid uniqueidentifier NULL,
 ObjectId int NULL,
 ParentId int NULL,
 ObjectCreateDate datetime NULL,
 IsDisabled bit NULL,
 ErrorNumber int NULL,
 ErrorMessage nvarchar(2048) NULL,
 RecordedUTC datetime2(7) NOT NULL CONSTRAINT DF_TriggerObservation_UTC DEFAULT SYSUTCDATETIME(),
 CONSTRAINT FK_TriggerObservation_Generation FOREIGN KEY(TriggerId,GenerationId) REFERENCES monitoring.ObjectGeneration(TriggerId,GenerationId),
 CONSTRAINT UQ_TriggerObservation_Owner UNIQUE NONCLUSTERED(TriggerId,ObservationId),
 CONSTRAINT UQ_TriggerObservation_Generation UNIQUE NONCLUSTERED(TriggerId,GenerationId,ObservationId),
 CONSTRAINT CK_TriggerObservation_State CHECK(
   (ObservedState IN(''ENABLED'',''DISABLED'') AND IdentityStatus=''MATCH'' AND GenerationId IS NOT NULL AND ErrorNumber IS NULL
    AND DatabaseId IS NOT NULL AND DatabaseId>0 AND DatabaseGuid IS NOT NULL AND ObjectId IS NOT NULL AND ObjectId>0 AND ParentId IS NOT NULL AND ParentId>0 AND ObjectCreateDate IS NOT NULL AND IsDisabled IS NOT NULL
    AND ((ObservedState=''ENABLED'' AND IsDisabled=0) OR (ObservedState=''DISABLED'' AND IsDisabled=1)))
   OR (ObservedState=''MISSING'' AND IdentityStatus=''MISSING'' AND ErrorNumber IS NULL AND ObjectId IS NULL AND IsDisabled IS NULL)
   OR (ObservedState=''UNKNOWN'' AND IdentityStatus IN(''UNKNOWN'',''CHANGED''))),
 CONSTRAINT CK_TriggerObservation_Error CHECK(ErrorNumber IS NULL OR ObservedState=''UNKNOWN'')
);
CREATE INDEX IX_TriggerObservation_Time ON monitoring.TriggerObservation(TriggerId,ObservedUTC DESC,ObservationId DESC);

CREATE TABLE monitoring.TriggerIncident
(
 IncidentId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TriggerIncident PRIMARY KEY,
 TriggerId bigint NOT NULL,
 GenerationId bigint NOT NULL,
 OpenedObservationId bigint NOT NULL,
 FirstObservedDisabledUTC datetime2(7) NOT NULL,
 ConfirmedDisabledSinceUTC datetime2(7) NULL,
 EvidenceWatermarkUTC datetime2(7) NULL,
 ContinuityStatus varchar(10) COLLATE Latin1_General_100_BIN2 NOT NULL CONSTRAINT DF_TriggerIncident_Certainty DEFAULT ''UNCERTAIN'',
 ClosedUTC datetime2(7) NULL,
 ClosedObservationId bigint NULL,
 CloseReason varchar(24) COLLATE Latin1_General_100_BIN2 NULL,
 RecordedUTC datetime2(7) NOT NULL CONSTRAINT DF_TriggerIncident_UTC DEFAULT SYSUTCDATETIME(),
 CONSTRAINT FK_TriggerIncident_Generation FOREIGN KEY(TriggerId,GenerationId) REFERENCES monitoring.ObjectGeneration(TriggerId,GenerationId),
 CONSTRAINT FK_TriggerIncident_OpenObservation FOREIGN KEY(TriggerId,GenerationId,OpenedObservationId) REFERENCES monitoring.TriggerObservation(TriggerId,GenerationId,ObservationId),
 CONSTRAINT FK_TriggerIncident_CloseObservation FOREIGN KEY(TriggerId,ClosedObservationId) REFERENCES monitoring.TriggerObservation(TriggerId,ObservationId),
 CONSTRAINT UQ_TriggerIncident_Owner UNIQUE NONCLUSTERED(TriggerId,GenerationId,IncidentId),
 CONSTRAINT CK_TriggerIncident_Certainty CHECK(
  (ContinuityStatus=''UNCERTAIN'' AND ConfirmedDisabledSinceUTC IS NULL)
  OR (ContinuityStatus=''CONFIRMED'' AND ConfirmedDisabledSinceUTC IS NOT NULL AND EvidenceWatermarkUTC IS NOT NULL AND ConfirmedDisabledSinceUTC<=EvidenceWatermarkUTC)),
 CONSTRAINT CK_TriggerIncident_Close CHECK(
  (ClosedUTC IS NULL AND ClosedObservationId IS NULL AND CloseReason IS NULL)
  OR (ClosedUTC IS NOT NULL AND ClosedUTC>=FirstObservedDisabledUTC AND CloseReason IS NOT NULL AND CloseReason IN(''ENABLED'',''REPLACED'',''REMOVED'',''ADMINISTRATIVE'')
      AND (CloseReason<>''ENABLED'' OR ClosedObservationId IS NOT NULL))),
 CONSTRAINT CK_TriggerIncident_Watermark CHECK(ClosedUTC IS NULL OR EvidenceWatermarkUTC IS NULL OR EvidenceWatermarkUTC<=ClosedUTC)
);
CREATE UNIQUE INDEX UX_TriggerIncident_Open ON monitoring.TriggerIncident(TriggerId) WHERE ClosedUTC IS NULL;
CREATE INDEX IX_TriggerIncident_History ON monitoring.TriggerIncident(TriggerId,FirstObservedDisabledUTC DESC);

CREATE TABLE monitoring.TriggerState
(
 TriggerId bigint NOT NULL CONSTRAINT PK_TriggerState PRIMARY KEY CONSTRAINT FK_TriggerState_Trigger REFERENCES monitoring.MonitoredTrigger(TriggerId),
 GenerationId bigint NULL,
 LastObservationId bigint NOT NULL,
 CurrentIncidentId bigint NULL,
 CurrentState varchar(10) COLLATE Latin1_General_100_BIN2 NOT NULL,
 UpdatedUTC datetime2(7) NOT NULL CONSTRAINT DF_TriggerState_UTC DEFAULT SYSUTCDATETIME(),
 RowVersion rowversion NOT NULL,
 CONSTRAINT FK_TriggerState_Generation FOREIGN KEY(TriggerId,GenerationId) REFERENCES monitoring.ObjectGeneration(TriggerId,GenerationId),
 CONSTRAINT FK_TriggerState_Observation FOREIGN KEY(TriggerId,LastObservationId) REFERENCES monitoring.TriggerObservation(TriggerId,ObservationId),
 CONSTRAINT FK_TriggerState_ObservationGeneration FOREIGN KEY(TriggerId,GenerationId,LastObservationId) REFERENCES monitoring.TriggerObservation(TriggerId,GenerationId,ObservationId),
 CONSTRAINT FK_TriggerState_Incident FOREIGN KEY(TriggerId,GenerationId,CurrentIncidentId) REFERENCES monitoring.TriggerIncident(TriggerId,GenerationId,IncidentId),
 CONSTRAINT CK_TriggerState_State CHECK(CurrentState IN(''ENABLED'',''DISABLED'',''UNKNOWN'',''MISSING'')),
 CONSTRAINT CK_TriggerState_Identity CHECK(CurrentState NOT IN(''ENABLED'',''DISABLED'') OR GenerationId IS NOT NULL),
 CONSTRAINT CK_TriggerState_Incident CHECK(
   (CurrentIncidentId IS NULL OR GenerationId IS NOT NULL)
   AND (CurrentState<>''DISABLED'' OR CurrentIncidentId IS NOT NULL)
   AND (CurrentState<>''ENABLED'' OR CurrentIncidentId IS NULL))
);

CREATE TABLE monitoring.XeClassifiedEvent
(
 ClassifiedId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_XeClassifiedEvent PRIMARY KEY,
 SourceId bigint NOT NULL,
 BlockId bigint NOT NULL,
 StreamGeneration uniqueidentifier NOT NULL,
 RawEventId bigint NOT NULL,
 TriggerId bigint NULL,
 GenerationId bigint NULL,
 Operation varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL,
 ClassificationStatus varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL,
 TransactionEvidence varchar(16) COLLATE Latin1_General_100_BIN2 NOT NULL CONSTRAINT DF_XeClassifiedEvent_Transaction DEFAULT ''UNKNOWN'',
 TransactionId bigint NULL,
 Detail nvarchar(2048) NULL,
 ClassifiedUTC datetime2(7) NOT NULL CONSTRAINT DF_XeClassifiedEvent_UTC DEFAULT SYSUTCDATETIME(),
 CONSTRAINT FK_XeClassifiedEvent_Block FOREIGN KEY(SourceId,StreamGeneration,BlockId) REFERENCES monitoring.XeImportedBlock(SourceId,StreamGeneration,BlockId),
 CONSTRAINT FK_XeClassifiedEvent_Raw FOREIGN KEY(BlockId,RawEventId) REFERENCES monitoring.XeRawEvent(BlockId,RawEventId),
 CONSTRAINT FK_XeClassifiedEvent_Trigger FOREIGN KEY(SourceId,TriggerId) REFERENCES monitoring.MonitoredTrigger(SourceId,TriggerId),
 CONSTRAINT FK_XeClassifiedEvent_Generation FOREIGN KEY(TriggerId,GenerationId) REFERENCES monitoring.ObjectGeneration(TriggerId,GenerationId),
 CONSTRAINT CK_XeClassifiedEvent_Operation CHECK(Operation IN(''DISABLE'',''ENABLE'',''ALTER'',''CREATE'',''DROP'',''OTHER'',''UNKNOWN'')),
 CONSTRAINT CK_XeClassifiedEvent_Status CHECK(ClassificationStatus IN(''MATCHED'',''AMBIGUOUS'',''UNMATCHED'',''IGNORED'',''ERROR'')),
 CONSTRAINT CK_XeClassifiedEvent_Identity CHECK((GenerationId IS NULL OR TriggerId IS NOT NULL) AND (ClassificationStatus<>''MATCHED'' OR (TriggerId IS NOT NULL AND GenerationId IS NOT NULL))),
 CONSTRAINT CK_XeClassifiedEvent_Transaction CHECK(TransactionEvidence IN(''UNKNOWN'',''CANDIDATE'',''COMMITTED'',''ROLLED_BACK''))
);
-- One current classification per raw/target; ALL may expand to many targets.
CREATE UNIQUE INDEX UX_XeClassifiedEvent_Target ON monitoring.XeClassifiedEvent(RawEventId,TriggerId) WHERE TriggerId IS NOT NULL;
CREATE UNIQUE INDEX UX_XeClassifiedEvent_Unresolved ON monitoring.XeClassifiedEvent(RawEventId) WHERE TriggerId IS NULL;
CREATE INDEX IX_XeClassifiedEvent_Trigger ON monitoring.XeClassifiedEvent(TriggerId,ClassifiedId);
');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(4,N'Trigger observations state and incidents');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
