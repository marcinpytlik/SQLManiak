-- Synthetic data; no Database Mail calls, all test rows rolled back.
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
IF @@TRANCOUNT<>0 THROW 51620,'Independent test session required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>5 THROW 51621,'Unexpected ledger.',1;
DECLARE @s bigint,@s2 bigint,@t bigint,@g bigint,@o bigint,@i bigint,@r bigint,@r2 bigint,@gap bigint,@error bigint,@a bigint,@ag bigint,@ae bigint,@ar bigint,
 @utc datetime2(7)=SYSUTCDATETIME(),@later datetime2(7),@suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID()),@guid uniqueidentifier=NEWID(),@lease uniqueidentifier=NEWID(),@err int;
SET @later=DATEADD(minute,1,@utc);
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'OutboxA-'+@suffix,N'SyntheticOnly'); SET @s=SCOPE_IDENTITY();
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'OutboxB-'+@suffix,N'SyntheticOnly'); SET @s2=SCOPE_IDENTITY();
 INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@s,N'Synthetic',N'dbo',N'T1',N'trg_A'); SET @t=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@t,5,@guid,101,200,CONVERT(datetime,@utc)); SET @g=SCOPE_IDENTITY();
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
 VALUES(@t,@g,@utc,'DISABLED','MATCH',5,@guid,101,200,CONVERT(datetime,@utc),1); SET @o=SCOPE_IDENTITY();
 INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@t,@g,@o,@utc); SET @i=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringRun(SourceId,RunType,StartedUTC,HeartbeatUTC) VALUES(@s,'OBSERVE',@utc,@utc); SET @r=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringRun(SourceId,RunType,StartedUTC,HeartbeatUTC) VALUES(@s2,'IMPORT',@utc,@utc); SET @r2=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringGap(SourceId,TriggerId,DetectedRunId,GapType,StartedUTC,DetectedUTC) VALUES(@s,@t,@r,'OBSERVATION_GAP',@utc,@later); SET @gap=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringError(SourceId,RunId,TriggerId,Stage,ErrorNumber,ErrorMessage) VALUES(@s,@r,@t,'OBSERVE',1222,N'Synthetic lock timeout'); SET @error=SCOPE_IDENTITY();
 UPDATE monitoring.MonitoringRun SET RunStatus='PARTIAL',EndedUTC=@later,HeartbeatUTC=@later,ErrorCount=1 WHERE RunId=@r;
 IF NOT EXISTS(SELECT 1 FROM monitoring.MonitoringRun WHERE RunId=@r AND RunStatus='PARTIAL' AND EndedUTC=@later) THROW 51622,'Run completion failed.',1;
 SELECT N'HEALTH_RUN_GAP_ERROR' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.MonitoringRun SET EndedUTC=NULL WHERE RunId=@r;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51623,'Invalid run completion accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.MonitoringGap SET DetectedRunId=@r2 WHERE GapId=@gap;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51624,'Cross-source gap accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.MonitoringError SET RunId=@r2 WHERE ErrorId=@error;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51625,'Cross-source error accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.MonitoringGap SET EndedUTC=DATEADD(second,-1,@utc) WHERE GapId=@gap;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51626,'Invalid gap interval accepted.',1;
 SELECT N'HEALTH_SCOPE_AND_TIMES' TestName,N'PASS' Result;
 -- Synthetic decisions illustrate persistence, not proof of alert eligibility.
 INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,Subject,Body)
 VALUES(@s,@t,@g,@i,'CONTINUITY_UNCERTAIN',N'Synthetic alert',N'Uncertain observation'); SET @a=SCOPE_IDENTITY();
 INSERT monitoring.AlertOutbox(AlertId) VALUES(@a);
 INSERT monitoring.AlertHistory(SourceId,GapId,AlertType,Subject,Body) VALUES(@s,@gap,'MONITORING_GAP',N'Gap',N'Synthetic gap'); SET @ag=SCOPE_IDENTITY();
 INSERT monitoring.AlertHistory(SourceId,ErrorId,AlertType,Subject,Body) VALUES(@s,@error,'MONITORING_ERROR',N'Error',N'Synthetic error'); SET @ae=SCOPE_IDENTITY();
 INSERT monitoring.AlertOutbox(AlertId) VALUES(@ag),(@ae);
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,Subject,Body)
  VALUES(@s,@t,@g,@i,'CONTINUITY_UNCERTAIN',N'Duplicate',N'Duplicate');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51627,'Duplicate incident decision accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertHistory(SourceId,GapId,AlertType,Subject,Body) VALUES(@s,@gap,'MONITORING_GAP',N'Duplicate',N'Duplicate');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51628,'Duplicate gap decision accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertHistory(SourceId,ErrorId,AlertType,Subject,Body) VALUES(@s,@error,'MONITORING_ERROR',N'Duplicate',N'Duplicate');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51629,'Duplicate error decision accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertOutbox(AlertId) VALUES(@a);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51630,'Duplicate outbox row accepted.',1;
 SELECT N'ALERT_DEDUPLICATION' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.AlertHistory SET SourceId=@s2 WHERE AlertId=@ag;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51631,'Cross-source alert accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertHistory(SourceId,AlertType,Subject,Body) VALUES(@s,'RECOVERY',N'No target',N'No target');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51632,'Alert without target accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.AlertOutbox(AlertId) VALUES(-1);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51633,'Orphan outbox accepted.',1;
 SELECT N'ALERT_TARGET_SCOPE' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.AlertOutbox SET DispatchStatus='LEASED',NextAttemptUTC=NULL WHERE AlertId=@a;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51634,'Lease without token accepted.',1;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='LEASED',NextAttemptUTC=NULL,AttemptCount=1,LeaseToken=@lease,LeaseUntilUTC=@later WHERE AlertId=@a;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='RETRY',NextAttemptUTC=@later,LeaseToken=NULL,LeaseUntilUTC=NULL,LastError=N'Pre-enqueue failure' WHERE AlertId=@a;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='LEASED',NextAttemptUTC=NULL,AttemptCount=2,LeaseToken=NEWID(),LeaseUntilUTC=@later WHERE AlertId=@a;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='ENQUEUED',LeaseToken=NULL,LeaseUntilUTC=NULL,MailItemId=987654,EnqueuedUTC=@utc WHERE AlertId=@a;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='MAIL_SENT' WHERE AlertId=@a;
 IF NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@a AND AttemptCount=2 AND DispatchStatus='MAIL_SENT' AND MailItemId=987654) THROW 51635,'Dispatch lifecycle persistence failed.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.AlertOutbox SET DispatchStatus='MAIL_SENT',NextAttemptUTC=NULL WHERE AlertId=@ag;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51636,'Mail sent without mail item accepted.',1;
 UPDATE monitoring.AlertOutbox SET DispatchStatus='AMBIGUOUS',AttemptCount=1,NextAttemptUTC=NULL,LastError=N'Unknown enqueue result' WHERE AlertId=@ag;
 IF NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@ag AND DispatchStatus='AMBIGUOUS' AND NextAttemptUTC IS NULL) THROW 51637,'Ambiguous result not retained.',1;
 SELECT N'OUTBOX_STATE_AND_RETRY' TestName,N'PASS' Result;
 SAVE TRANSACTION AlertProbe;
 INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,Subject,Body) VALUES(@s,@t,@g,@i,'RECOVERY',N'Synthetic recovery',N'Synthetic only'); SET @ar=SCOPE_IDENTITY();
 INSERT monitoring.AlertOutbox(AlertId) VALUES(@ar);
 ROLLBACK TRANSACTION AlertProbe;
 IF EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE AlertId=@ar) OR EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@ar) THROW 51638,'Alert atomic rollback failed.',1;
 SELECT N'ATOMIC_ALERT_ROLLBACK' TestName,N'PASS' Result;
 ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.MonitoredTrigger WHERE TriggerId=@t)
 OR EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE GenerationId=@g)
 OR EXISTS(SELECT 1 FROM monitoring.TriggerObservation WHERE ObservationId=@o)
 OR EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE IncidentId=@i)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringRun WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringGap WHERE GapId=@gap)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringError WHERE ErrorId=@error)
 OR EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId IN(@a,@ag,@ae,@ar))
 THROW 51639,'Synthetic data persisted.',1;
SELECT N'TEST_DATA_ROLLBACK' TestName,N'PASS' Result;
GO
