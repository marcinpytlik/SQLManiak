-- Synthetic data only. No actual trigger changes.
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
SET XACT_ABORT OFF;
IF @@TRANCOUNT<>0 THROW 51520,'Independent test session required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>4 THROW 51521,'Unexpected ledger.',1;
DECLARE @s bigint,@s2 bigint,@t bigint,@t2 bigint,@t3 bigint,@g bigint,@g2 bigint,@g3 bigint,@gOld bigint,
 @o bigint,@o2 bigint,@oEnabled bigint,@oUnknown bigint,@i bigint,@i2 bigint,@block bigint,@raw bigint,
 @stream uniqueidentifier=NEWID(),@dbguid uniqueidentifier=NEWID(),@suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID()),
 @utc datetime2(7)=SYSUTCDATETIME(),@later datetime2(7),@err int;
SET @later=DATEADD(second,60,@utc);
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'StateTestA-'+@suffix,N'SyntheticOnly'); SET @s=SCOPE_IDENTITY();
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'StateTestB-'+@suffix,N'SyntheticOnly'); SET @s2=SCOPE_IDENTITY();
 INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@s,N'Synthetic',N'dbo',N'T1',N'trg_A'); SET @t=SCOPE_IDENTITY();
 INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@s,N'Synthetic',N'dbo',N'T1',N'trg_B'); SET @t2=SCOPE_IDENTITY();
 INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@s2,N'Synthetic',N'dbo',N'T1',N'trg_C'); SET @t3=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,FirstSeenUTC,LastSeenUTC,ClosedUTC)
 VALUES(@t,5,@dbguid,100,200,CONVERT(datetime,@utc),@utc,@utc,@utc); SET @gOld=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@t,5,@dbguid,101,200,CONVERT(datetime,@utc)); SET @g=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@t2,5,@dbguid,102,200,CONVERT(datetime,@utc)); SET @g2=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@t3,5,@dbguid,103,200,CONVERT(datetime,@utc)); SET @g3=SCOPE_IDENTITY();
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
 VALUES(@t,@g,@utc,'DISABLED','MATCH',5,@dbguid,101,200,CONVERT(datetime,@utc),1); SET @o=SCOPE_IDENTITY();
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
 VALUES(@t2,@g2,@utc,'DISABLED','MATCH',5,@dbguid,102,200,CONVERT(datetime,@utc),1); SET @o2=SCOPE_IDENTITY();
 INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@t,@g,@o,@utc); SET @i=SCOPE_IDENTITY();
 INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@t2,@g2,@o2,@utc); SET @i2=SCOPE_IDENTITY();
 INSERT monitoring.TriggerState(TriggerId,GenerationId,LastObservationId,CurrentIncidentId,CurrentState) VALUES(@t,@g,@o,@i,'DISABLED');
 IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE IncidentId=@i AND ContinuityStatus='UNCERTAIN' AND ConfirmedDisabledSinceUTC IS NULL) THROW 51522,'Initial certainty is unsafe.',1;
 SELECT N'BASELINE_UNCERTAIN' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@t,@g,@o,@utc);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51523,'Second open incident accepted.',1;
 SELECT N'ONE_OPEN_INCIDENT' TestName,N'PASS' Result,@err ErrorNumber;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.TriggerState SET CurrentIncidentId=@i2 WHERE TriggerId=@t;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51524,'Cross-trigger incident accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.TriggerState SET LastObservationId=@o2 WHERE TriggerId=@t;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51525,'Cross-trigger observation accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.TriggerState SET GenerationId=@gOld WHERE TriggerId=@t;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51526,'Cross-generation state accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus) VALUES(@t,@g2,@utc,'UNKNOWN','UNKNOWN');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51527,'Cross-trigger generation accepted.',1;
 SELECT N'OWNER_AND_GENERATION_SCOPE' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.TriggerIncident SET ContinuityStatus='CONFIRMED' WHERE IncidentId=@i;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51528,'Confirmation without evidence bounds accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.TriggerIncident SET ClosedUTC=DATEADD(second,-1,@utc),CloseReason='ADMINISTRATIVE' WHERE IncidentId=@i;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51529,'Invalid close time accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,IsDisabled) VALUES(@t,@g,@utc,'ENABLED','MATCH',1);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51530,'Contradictory observation accepted.',1;
 SELECT N'STATE_AND_CERTAINTY_CHECKS' TestName,N'PASS' Result;
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,ErrorNumber,ErrorMessage)
 VALUES(@t,@g,@later,'UNKNOWN','UNKNOWN',1222,N'Synthetic lock timeout'); SET @oUnknown=SCOPE_IDENTITY();
 UPDATE monitoring.TriggerState SET LastObservationId=@oUnknown,CurrentState='UNKNOWN' WHERE TriggerId=@t;
 IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@t AND CurrentIncidentId=@i AND CurrentState='UNKNOWN') THROW 51531,'Unknown state lost incident.',1;
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus) VALUES(@t,@g,@later,'MISSING','MISSING');
 UPDATE monitoring.TriggerState SET LastObservationId=CONVERT(bigint,SCOPE_IDENTITY()),CurrentState='MISSING' WHERE TriggerId=@t;
 IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@t AND CurrentIncidentId=@i AND CurrentState='MISSING') THROW 51532,'Missing state lost incident.',1;
 SELECT N'UNKNOWN_MISSING_DISTINCT' TestName,N'PASS' Result;
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
 VALUES(@t,@g,@later,'ENABLED','MATCH',5,@dbguid,101,200,CONVERT(datetime,@utc),0); SET @oEnabled=SCOPE_IDENTITY();
 SAVE TRANSACTION StateProbe;
 UPDATE monitoring.TriggerIncident SET ClosedUTC=@later,ClosedObservationId=@oEnabled,CloseReason='ENABLED' WHERE IncidentId=@i;
 UPDATE monitoring.TriggerState SET CurrentState='ENABLED',LastObservationId=@oEnabled,CurrentIncidentId=NULL WHERE TriggerId=@t;
 IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE IncidentId=@i AND ClosedUTC=@later) THROW 51533,'Close failed.',1;
 ROLLBACK TRANSACTION StateProbe;
 IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE IncidentId=@i AND ClosedUTC IS NULL)
 OR NOT EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@t AND CurrentIncidentId=@i AND CurrentState='MISSING') THROW 51534,'State/incident rollback failed.',1;
 SELECT N'ATOMIC_STATE_ROLLBACK' TestName,N'PASS' Result;
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@stream,N'/lab/state_probe.xel',4096,1); SET @block=SCOPE_IDENTITY();
 INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData) VALUES(@block,@utc,N'sql_statement_completed',N'<event name="sql_statement_completed"/>'); SET @raw=SCOPE_IDENTITY();
 INSERT monitoring.XeClassifiedEvent(SourceId,BlockId,StreamGeneration,RawEventId,TriggerId,GenerationId,Operation,ClassificationStatus)
 VALUES(@s,@block,@stream,@raw,@t,@g,'DISABLE','MATCHED'),(@s,@block,@stream,@raw,@t2,@g2,'DISABLE','MATCHED');
 IF (SELECT COUNT(*) FROM monitoring.XeClassifiedEvent WHERE RawEventId=@raw AND TransactionEvidence='UNKNOWN')<>2 THROW 51535,'ALL fanout or default transaction evidence failed.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeClassifiedEvent(SourceId,BlockId,StreamGeneration,RawEventId,TriggerId,GenerationId,Operation,ClassificationStatus)
  VALUES(@s,@block,@stream,@raw,@t3,@g3,'DISABLE','MATCHED');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51536,'Cross-source classification accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeClassifiedEvent(SourceId,BlockId,StreamGeneration,RawEventId,TriggerId,GenerationId,Operation,ClassificationStatus)
  VALUES(@s,@block,@stream,@raw,@t,@g,'DISABLE','MATCHED');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51537,'Duplicate classification accepted.',1;
 SELECT N'CLASSIFICATION_FANOUT_SCOPE' TestName,N'PASS' Result;
 ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.MonitoredTrigger WHERE TriggerId IN(@t,@t2,@t3))
 OR EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE TriggerId IN(@t,@t2,@t3))
 OR EXISTS(SELECT 1 FROM monitoring.TriggerObservation WHERE TriggerId IN(@t,@t2,@t3))
 OR EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE TriggerId IN(@t,@t2,@t3))
 OR EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId IN(@t,@t2,@t3))
 OR EXISTS(SELECT 1 FROM monitoring.XeClassifiedEvent WHERE RawEventId=@raw)
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@block)
 OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE RawEventId=@raw)
 THROW 51538,'Synthetic rows persisted.',1;
SELECT N'TEST_DATA_ROLLBACK' TestName,N'PASS' Result;
GO
