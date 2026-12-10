-- Real metadata observation; all downstream writes are synthetic and rolled back.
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
DECLARE @t bigint,@s bigint,@g bigint,@state varchar(20),@identity varchar(20),@error int;
SELECT @t=m.TriggerId,@s=m.SourceId FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
WHERE s.SourceName=N'Phase03Lab' AND m.DatabaseName=N'TriggerMonitoringLab' AND m.SchemaName=N'dbo' AND m.TableName=N'Orders' AND m.TriggerName=N'trg_Orders';
IF @t IS NULL THROW 51710,'Run registration regression first or register Phase03Lab trg_Orders.',1;
EXEC monitoring.ValidateTrigger @t,@state OUTPUT,@identity OUTPUT,@error OUTPUT,0;
IF ISNULL(@identity,'')<>'MATCH' OR ISNULL(@state,'') NOT IN('ENABLED','DISABLED') OR @error IS NOT NULL THROW 51711,'Live validation failed.',1;
SELECT @g=GenerationId FROM monitoring.ObjectGeneration WHERE TriggerId=@t AND ClosedUTC IS NULL;
IF @g IS NULL THROW 51712,'No active generation.',1;
SELECT 'LIVE_METADATA' TestName,'PASS' Result,@state ObservedState;
-- Use isolated synthetic source and trigger to avoid touching actual monitoring history.
DECLARE @testSource bigint,@testTrigger bigint,@testGen bigint,@block bigint,@raw bigint,@obs bigint,@incident bigint,@alert bigint,@run bigint,@gap bigint,@errId bigint,
 @utc datetime2(7)=SYSUTCDATETIME(),@stream uniqueidentifier=NEWID(),@suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID()),@guid uniqueidentifier=NEWID(),@caught int=0;
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'Integration-'+@suffix,N'SyntheticOnly'); SET @testSource=SCOPE_IDENTITY();
 INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@testSource,N'Synthetic',N'dbo',N'Orders',N'trg_A'); SET @testTrigger=SCOPE_IDENTITY();
 INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@testTrigger,5,@guid,101,200,CONVERT(datetime,@utc)); SET @testGen=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringRun(SourceId,RunType,StartedUTC,HeartbeatUTC) VALUES(@testSource,'OBSERVE',@utc,@utc); SET @run=SCOPE_IDENTITY();
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@testSource,@stream,N'/lab/integration.xel',4096,1); SET @block=SCOPE_IDENTITY();
 INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData) VALUES(@block,@utc,N'sql_statement_completed',N'<event name="sql_statement_completed"/>'); SET @raw=SCOPE_IDENTITY();
 INSERT monitoring.XeCheckpoint(SourceId,StreamGeneration,LastImportedBlockId) VALUES(@testSource,@stream,@block);
 INSERT monitoring.XeClassifiedEvent(SourceId,BlockId,StreamGeneration,RawEventId,TriggerId,GenerationId,Operation,ClassificationStatus)
 VALUES(@testSource,@block,@stream,@raw,@testTrigger,@testGen,'DISABLE','MATCHED');
 INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
 VALUES(@testTrigger,@testGen,@utc,'DISABLED','MATCH',5,@guid,101,200,CONVERT(datetime,@utc),1); SET @obs=SCOPE_IDENTITY();
 INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@testTrigger,@testGen,@obs,@utc); SET @incident=SCOPE_IDENTITY();
 INSERT monitoring.TriggerState(TriggerId,GenerationId,LastObservationId,CurrentIncidentId,CurrentState) VALUES(@testTrigger,@testGen,@obs,@incident,'DISABLED');
 INSERT monitoring.MonitoringGap(SourceId,TriggerId,DetectedRunId,GapType,StartedUTC,DetectedUTC) VALUES(@testSource,@testTrigger,@run,'OBSERVATION_GAP',@utc,@utc); SET @gap=SCOPE_IDENTITY();
 INSERT monitoring.MonitoringError(SourceId,RunId,TriggerId,Stage,ErrorNumber,ErrorMessage) VALUES(@testSource,@run,@testTrigger,'OBSERVE',1222,N'Synthetic'); SET @errId=SCOPE_IDENTITY();
 INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,Subject,Body) VALUES(@testSource,@testTrigger,@testGen,@incident,'CONTINUITY_UNCERTAIN',N'Synthetic',N'Storage test only; not eligible alert evaluation'); SET @alert=SCOPE_IDENTITY();
 INSERT monitoring.AlertOutbox(AlertId) VALUES(@alert);
 IF NOT EXISTS(SELECT 1 FROM monitoring.Source s JOIN monitoring.MonitoredTrigger m ON m.SourceId=s.SourceId
 JOIN monitoring.ObjectGeneration g ON g.TriggerId=m.TriggerId
 JOIN monitoring.TriggerObservation o ON o.TriggerId=m.TriggerId AND o.GenerationId=g.GenerationId
 JOIN monitoring.TriggerIncident i ON i.OpenedObservationId=o.ObservationId AND i.TriggerId=m.TriggerId
 JOIN monitoring.TriggerState st ON st.CurrentIncidentId=i.IncidentId AND st.LastObservationId=o.ObservationId
 JOIN monitoring.AlertHistory a ON a.IncidentId=i.IncidentId JOIN monitoring.AlertOutbox q ON q.AlertId=a.AlertId
 JOIN monitoring.XeClassifiedEvent c ON c.TriggerId=m.TriggerId AND c.GenerationId=g.GenerationId
 JOIN monitoring.XeRawEvent e ON e.RawEventId=c.RawEventId JOIN monitoring.XeImportedBlock b ON b.BlockId=e.BlockId
 JOIN monitoring.XeCheckpoint cp ON cp.LastImportedBlockId=b.BlockId
 JOIN monitoring.MonitoringRun r ON r.SourceId=s.SourceId
 JOIN monitoring.MonitoringGap gap ON gap.DetectedRunId=r.RunId
 JOIN monitoring.MonitoringError er ON er.RunId=r.RunId
 WHERE s.SourceId=@testSource AND i.ContinuityStatus='UNCERTAIN' AND q.DispatchStatus='PENDING' AND c.TransactionEvidence='UNKNOWN')
 THROW 51713,'Integrated chain missing.',1;
 SELECT 'INT06_END_TO_END_REPOSITORY' TestName,'PASS' Result;
 BEGIN TRY
  UPDATE monitoring.AlertHistory SET SourceId=@s WHERE AlertId=@alert;
 END TRY BEGIN CATCH SET @caught=ERROR_NUMBER(); END CATCH;
 IF @caught<>547 OR XACT_STATE()<>1 THROW 51714,'Cross-source update not rejected.',1;
 SELECT 'INT07_CROSS_SOURCE' TestName,'PASS' Result;
 SET @caught=0;
 BEGIN TRY
  UPDATE monitoring.TriggerState SET GenerationId=@g WHERE TriggerId=@testTrigger;
 END TRY BEGIN CATCH SET @caught=ERROR_NUMBER(); END CATCH;
 IF @caught<>547 OR XACT_STATE()<>1 THROW 51715,'Cross-generation update not rejected.',1;
 SELECT 'INT08_CROSS_GENERATION' TestName,'PASS' Result;
 -- Explicit injected failure rolls back the complete transaction.
 THROW 51716,'Intentional integration failure.',1;
END TRY
BEGIN CATCH
 DECLARE @actual int=ERROR_NUMBER();
 IF @@TRANCOUNT>0 ROLLBACK;
 IF @actual<>51716 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@testSource)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoredTrigger WHERE TriggerId=@testTrigger)
 OR EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE GenerationId=@testGen)
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@block)
 OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE RawEventId=@raw)
 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@testSource)
 OR EXISTS(SELECT 1 FROM monitoring.XeClassifiedEvent WHERE SourceId=@testSource)
 OR EXISTS(SELECT 1 FROM monitoring.TriggerObservation WHERE ObservationId=@obs)
 OR EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE IncidentId=@incident)
 OR EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@testTrigger)
 OR EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE AlertId=@alert)
 OR EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@alert)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringRun WHERE RunId=@run)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringGap WHERE GapId=@gap)
 OR EXISTS(SELECT 1 FROM monitoring.MonitoringError WHERE ErrorId=@errId)
 THROW 51717,'Injected failure left rows.',1;
SELECT 'INT12_FAILURE_INJECTION' TestName,'PASS' Result;
GO
