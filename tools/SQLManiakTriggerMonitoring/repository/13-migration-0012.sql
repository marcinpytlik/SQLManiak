-- Phase 05: conservative metadata state machine, no mail dispatch.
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
IF @@TRANCOUNT<>0 THROW 53300,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53301,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 53302,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 53303,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition'),(10,N'XE stream gap integration'),(11,N'Ordered XE block plan');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9,10,11,12)) THROW 53304,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.ValidateTrigger',N'P') IS NULL OR OBJECT_ID(N'monitoring.TriggerState',N'U') IS NULL OR OBJECT_ID(N'monitoring.AlertOutbox',N'U') IS NULL THROW 53305,'Required schema missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=12)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=12 AND MigrationName=N'Trigger polling state machine') OR OBJECT_ID(N'monitoring.PollTrigger',N'P') IS NULL OR NOT EXISTS(SELECT 1 FROM sys.sql_modules WHERE object_id=OBJECT_ID(N'monitoring.PollTrigger') AND uses_ansi_nulls=1 AND uses_quoted_identifier=1) THROW 53306,'Migration 0012 drift.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.PollTrigger') IS NOT NULL THROW 53307,'Conflicting procedure.',1;
  EXEC(N'CREATE PROCEDURE monitoring.PollTrigger
 @TriggerId bigint
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53310,''Independent autocommit connection required.'',1;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 SET XACT_ABORT ON;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 IF DB_ID(N''TriggerMonitoringLab'') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY(''ProductMajorVersion''))<>16 THROW 53311,''Dedicated SQL 2022 LAB required.'',1;
 DECLARE @lock int,@held bit=0,@source bigint,@generation bigint,@db int,@guid uniqueidentifier,@obj int,@par int,@created datetime,
 @database sysname,@schema sysname,@table sysname,@trigger sysname,@threshold int,@recovery bit,
 @state varchar(20),@identity varchar(20),@error int,@now datetime2(7),@obs bigint,@incident bigint,@incidentGen bigint,@first datetime2(7),@last datetime2(7),@gap bigint,@alert bigint,@queued int=0,@subject nvarchar(255),@body nvarchar(max),@label nvarchar(700);
 BEGIN TRY
  -- Same lock as RegisterTrigger, held across independent metadata read and write.
  EXEC @lock=sys.sp_getapplock @Resource=N''SQLManiakTriggerMonitoring:registration'',@LockMode=N''Exclusive'',@LockOwner=N''Session'',@LockTimeout=10000;
  IF @lock<0 THROW 53312,''Observation lock unavailable.'',1;
  SET @held=1;
  SELECT @source=m.SourceId,@database=m.DatabaseName,@schema=m.SchemaName,@table=m.TableName,@trigger=m.TriggerName,@threshold=m.AlertThresholdMinutes,@recovery=m.RecoveryAlertEnabled,
   @generation=g.GenerationId,@db=g.DatabaseId,@guid=g.DatabaseGuid,@obj=g.ObjectId,@par=g.ParentId,@created=g.ObjectCreateDate
  FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
  JOIN monitoring.ObjectGeneration g ON g.TriggerId=m.TriggerId AND g.ClosedUTC IS NULL
  WHERE m.TriggerId=@TriggerId AND m.IsEnabled=1 AND s.IsEnabled=1 AND s.InstanceName=CONVERT(sysname,SERVERPROPERTY(''ServerName'')) AND m.DatabaseName=N''TriggerMonitoringLab'';
  IF @generation IS NULL THROW 53313,''Enabled local LAB trigger with registered generation required.'',1;
  EXEC monitoring.ValidateTrigger @TriggerId,@state OUTPUT,@identity OUTPUT,@error OUTPUT,0;
  SET @now=SYSUTCDATETIME();
  SET @label=CONCAT(QUOTENAME(@database),N''.'',QUOTENAME(@schema),N''.'',QUOTENAME(@table),N'' / '',QUOTENAME(@trigger));
  BEGIN TRANSACTION;
  SELECT @last=o.ObservedUTC FROM monitoring.TriggerState t JOIN monitoring.TriggerObservation o ON o.ObservationId=t.LastObservationId WHERE t.TriggerId=@TriggerId;
  IF @last>@now OR EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL AND FirstObservedDisabledUTC>@now) THROW 53314,''Clock moved backwards; observation rejected.'',1;
  INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled,ErrorNumber,ErrorMessage)
  VALUES(@TriggerId,@generation,@now,@state,@identity,CASE WHEN @identity=''MATCH'' THEN @db END,CASE WHEN @identity=''MATCH'' THEN @guid END,CASE WHEN @identity=''MATCH'' THEN @obj END,CASE WHEN @identity=''MATCH'' THEN @par END,CASE WHEN @identity=''MATCH'' THEN @created END,CASE WHEN @state=''DISABLED'' THEN 1 WHEN @state=''ENABLED'' THEN 0 END,@error,CASE WHEN @error IS NOT NULL THEN CONCAT(N''Metadata validation error '',@error) END);
  SET @obs=SCOPE_IDENTITY();
  SELECT @incident=IncidentId,@incidentGen=GenerationId,@first=FirstObservedDisabledUTC FROM monitoring.TriggerIncident WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL;
  -- Polling alone never establishes uninterrupted continuity.
  IF @incident IS NOT NULL
   UPDATE monitoring.TriggerIncident SET ContinuityStatus=''UNCERTAIN'',ConfirmedDisabledSinceUTC=NULL,EvidenceWatermarkUTC=NULL WHERE IncidentId=@incident;
  IF @incident IS NOT NULL AND (@incidentGen<>@generation OR @state IN(''ENABLED'',''MISSING''))
  BEGIN
   UPDATE monitoring.TriggerIncident SET ClosedUTC=@now,ClosedObservationId=@obs,CloseReason=CASE WHEN @incidentGen<>@generation THEN ''REPLACED'' WHEN @state=''MISSING'' THEN ''REMOVED'' ELSE ''ENABLED'' END WHERE IncidentId=@incident;
   IF @incidentGen=@generation AND @state=''ENABLED'' AND @recovery=1 AND EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE IncidentId=@incident AND AlertType IN(''CONTINUITY_UNCERTAIN'',''TRIGGER_DISABLED_TOO_LONG''))
   BEGIN
    INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,DecidedUTC,Subject,Body)
    VALUES(@source,@TriggerId,@generation,@incident,''RECOVERY'',@now,LEFT(CONCAT(N''Trigger enabled: '',@label),255),CONCAT(@label,N'' observed enabled at '',CONVERT(nvarchar(33),@now,126),N'' UTC. Prior incident closed; exact enable time unknown.''));
    SET @alert=SCOPE_IDENTITY();
    INSERT monitoring.AlertOutbox(AlertId) VALUES(@alert);
    SET @queued+=1;
   END;
   SET @incident=NULL;SET @first=NULL;
  END;
  IF @state=''DISABLED''
  BEGIN
   IF @incident IS NULL
   BEGIN
    INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC,ContinuityStatus) VALUES(@TriggerId,@generation,@obs,@now,''UNCERTAIN'');
    SET @incident=SCOPE_IDENTITY();SET @first=@now;
   END;
   IF DATEADD(minute,@threshold,@first)<=@now AND NOT EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE IncidentId=@incident AND AlertType IN(''CONTINUITY_UNCERTAIN'',''TRIGGER_DISABLED_TOO_LONG''))
   BEGIN
    INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,DecidedUTC,Subject,Body)
    VALUES(@source,@TriggerId,@generation,@incident,''CONTINUITY_UNCERTAIN'',@now,LEFT(CONCAT(N''Trigger disabled - continuity uncertain: '',@label),255),
      CONCAT(@label,N'' is currently disabled. First observed disabled at '',CONVERT(nvarchar(33),@first,126),N'' UTC; latest observation '',CONVERT(nvarchar(33),@now,126),N'' UTC. At least '',@threshold,N'' minutes elapsed between these observations. Uninterrupted disable duration is NOT confirmed; enable/disable between polls or missing evidence may have occurred.''));
    SET @alert=SCOPE_IDENTITY();
    INSERT monitoring.AlertOutbox(AlertId) VALUES(@alert);
    SET @queued+=1;
   END;
  END;
  -- Technical alert once per unresolved observation episode, independent of disabled threshold.
  SELECT @gap=MIN(GapId) FROM monitoring.MonitoringGap WHERE SourceId=@source AND TriggerId=@TriggerId AND GapType=''OBSERVATION_GAP'' AND EndedUTC IS NULL AND Detail LIKE N''Phase05 metadata:%'';
  IF @state IN(''UNKNOWN'',''MISSING'') AND @gap IS NULL
  BEGIN
   INSERT monitoring.MonitoringGap(SourceId,TriggerId,GapType,StartedUTC,DetectedUTC,Detail) VALUES(@source,@TriggerId,''OBSERVATION_GAP'',@now,@now,CONCAT(N''Phase05 metadata: '',@state,N'' / '',@identity,N''; error='',COALESCE(CONVERT(nvarchar(20),@error),N''none'')));
   SET @gap=SCOPE_IDENTITY();
   INSERT monitoring.AlertHistory(SourceId,GapId,AlertType,DecidedUTC,Subject,Body)
   VALUES(@source,@gap,''MONITORING_GAP'',@now,LEFT(CONCAT(N''Trigger monitoring unavailable: '',@label),255),CONCAT(@label,N'' metadata observation '',@state,N'' / '',@identity,N''. No enabled-state inference. Detected '',CONVERT(nvarchar(33),@now,126),N'' UTC.''));
   SET @alert=SCOPE_IDENTITY();
   INSERT monitoring.AlertOutbox(AlertId) VALUES(@alert);
   SET @queued+=1;
  END;
  IF @state IN(''ENABLED'',''DISABLED'') AND @gap IS NOT NULL
   UPDATE monitoring.MonitoringGap SET EndedUTC=@now WHERE GapId=@gap AND EndedUTC IS NULL;
  IF EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@TriggerId)
   UPDATE monitoring.TriggerState SET GenerationId=@generation,LastObservationId=@obs,CurrentIncidentId=@incident,CurrentState=@state,UpdatedUTC=@now WHERE TriggerId=@TriggerId;
  ELSE
   INSERT monitoring.TriggerState(TriggerId,GenerationId,LastObservationId,CurrentIncidentId,CurrentState,UpdatedUTC) VALUES(@TriggerId,@generation,@obs,@incident,@state,@now);
  COMMIT;
  EXEC sys.sp_releaseapplock @Resource=N''SQLManiakTriggerMonitoring:registration'',@LockOwner=N''Session'';
  SET @held=0;
  SELECT @TriggerId TriggerId,@obs ObservationId,@state ObservedState,@identity IdentityStatus,@incident IncidentId,@first FirstObservedDisabledUTC,@queued AlertsQueued,@now ObservedUTC;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  IF @held=1 EXEC sys.sp_releaseapplock @Resource=N''SQLManiakTriggerMonitoring:registration'',@LockOwner=N''Session'';
  THROW;
 END CATCH;
END;');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(12,N'Trigger polling state machine');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
