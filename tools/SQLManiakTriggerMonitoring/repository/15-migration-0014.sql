-- Phase 07/08: operational health and read-only XE evidence; LAB only.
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
IF @@TRANCOUNT<>0 THROW 53600,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53601,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 53602,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 53603,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition'),(10,N'XE stream gap integration'),(11,N'Ordered XE block plan'),(12,N'Trigger polling state machine'),(13,N'Agent and mail dispatch');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9,10,11,12,13,14)) THROW 53604,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.PollTrigger',N'P') IS NULL OR OBJECT_ID(N'monitoring.DispatchAlerts',N'P') IS NULL THROW 53605,'Required schema missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=14)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=14 AND MigrationName=N'Operational health and XE evidence') OR OBJECT_ID(N'monitoring.CheckHealth',N'P') IS NULL OR OBJECT_ID(N'monitoring.vOperationalHealth',N'V') IS NULL OR OBJECT_ID(N'monitoring.ReadXeEvidence',N'P') IS NULL THROW 53606,'Migration 0014 drift.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.CheckHealth') IS NOT NULL OR OBJECT_ID(N'monitoring.vOperationalHealth') IS NOT NULL OR OBJECT_ID(N'monitoring.ReadXeEvidence') IS NOT NULL THROW 53607,'Conflicting objects.',1;
  EXEC(N'CREATE PROCEDURE monitoring.CheckHealth
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53610,''Independent connection required.'',1;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 SET XACT_ABORT ON;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 DECLARE @now datetime2(7)=SYSUTCDATETIME(),@lock int,@source bigint,@trigger bigint,@last datetime2(7),@interval int,@gap bigint,@alert bigint,@started datetime2(7);
 BEGIN TRY
  BEGIN TRANSACTION;
  -- Serialize against PollTrigger and RegisterTrigger. No inference of continuous disable.
  EXEC @lock=sys.sp_getapplock @Resource=N''SQLManiakTriggerMonitoring:registration'',@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @lock<0 THROW 53611,''Health lock unavailable.'',1;
  DECLARE c CURSOR LOCAL STATIC READ_ONLY FOR
  SELECT m.SourceId,m.TriggerId,o.ObservedUTC,m.PollingIntervalSeconds
  FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
  LEFT JOIN monitoring.TriggerState t ON t.TriggerId=m.TriggerId LEFT JOIN monitoring.TriggerObservation o ON o.ObservationId=t.LastObservationId
  WHERE m.IsEnabled=1 AND s.IsEnabled=1 AND s.InstanceName=CONVERT(sysname,SERVERPROPERTY(''ServerName'')) AND m.DatabaseName=N''TriggerMonitoringLab'';
  OPEN c; FETCH NEXT FROM c INTO @source,@trigger,@last,@interval;
  WHILE @@FETCH_STATUS=0
  BEGIN
   SET @gap=NULL;
   SELECT @gap=MIN(GapId) FROM monitoring.MonitoringGap WHERE SourceId=@source AND TriggerId=@trigger AND GapType=''OBSERVATION_GAP'' AND EndedUTC IS NULL AND Detail=N''Phase07-08 stale polling'';
   IF @last IS NULL OR @last> @now OR DATEADD(second,3*@interval,@last)<=@now
   BEGIN
    IF @gap IS NULL
    BEGIN
     SET @started=CASE WHEN @last IS NOT NULL AND @last<=@now THEN @last ELSE @now END;
     INSERT monitoring.MonitoringGap(SourceId,TriggerId,GapType,StartedUTC,DetectedUTC,Detail) VALUES(@source,@trigger,''OBSERVATION_GAP'',@started,@now,N''Phase07-08 stale polling'');
     SET @gap=SCOPE_IDENTITY();
     INSERT monitoring.AlertHistory(SourceId,GapId,AlertType,DecidedUTC,Subject,Body)
     VALUES(@source,@gap,''MONITORING_GAP'',@now,N''Trigger monitoring: stale observations'',CONCAT(N''TriggerId '',@trigger,N''; no recent reliable polling record. Last observation UTC: '',COALESCE(CONVERT(nvarchar(33),@last,126),N''none''),N''. Verify SQL Agent and repository. No inference of trigger state.''));
     SET @alert=SCOPE_IDENTITY();
     INSERT monitoring.AlertOutbox(AlertId) VALUES(@alert);
    END;
   END
   ELSE IF @gap IS NOT NULL
    UPDATE monitoring.MonitoringGap SET EndedUTC=@now WHERE GapId=@gap AND EndedUTC IS NULL;
   FETCH NEXT FROM c INTO @source,@trigger,@last,@interval;
  END;
  CLOSE c; DEALLOCATE c;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;');
  EXEC(N'CREATE VIEW monitoring.vOperationalHealth AS
SELECT m.TriggerId,m.DatabaseName,m.SchemaName,m.TableName,m.TriggerName,s.SourceName,s.InstanceName,m.IsEnabled,
 t.CurrentState,o.ObservedUTC LastObservationUTC,i.IncidentId,i.FirstObservedDisabledUTC,i.ContinuityStatus,
 CASE WHEN s.InstanceName<>CONVERT(sysname,SERVERPROPERTY(''ServerName'')) THEN ''SOURCE_MISMATCH''
 WHEN o.ObservedUTC IS NULL THEN ''NO_OBSERVATION''
 WHEN o.ObservedUTC>SYSUTCDATETIME() THEN ''CLOCK_CHANGE''
 WHEN DATEADD(second,3*m.PollingIntervalSeconds,o.ObservedUTC)<=SYSUTCDATETIME() THEN ''STALE''
 WHEN t.CurrentState IN(''UNKNOWN'',''MISSING'') THEN t.CurrentState ELSE ''RECENT'' END HealthStatus
FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
LEFT JOIN monitoring.TriggerState t ON t.TriggerId=m.TriggerId LEFT JOIN monitoring.TriggerObservation o ON o.ObservationId=t.LastObservationId
LEFT JOIN monitoring.TriggerIncident i ON i.IncidentId=t.CurrentIncidentId
WHERE m.IsEnabled=1 AND s.IsEnabled=1;');
  EXEC(N'CREATE PROCEDURE monitoring.ReadXeEvidence
 @SourceId bigint
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53620,''Independent connection required.'',1;
 DECLARE @path nvarchar(260),@session sysname;
 SELECT @path=x.XelPath,@session=x.SessionName FROM monitoring.XeStream x JOIN monitoring.Source s ON s.SourceId=x.SourceId
 WHERE x.SourceId=@SourceId AND x.ClosedUTC IS NULL AND s.IsEnabled=1 AND s.InstanceName=CONVERT(sysname,SERVERPROPERTY(''ServerName''));
 IF @path IS NULL THROW 53621,''Registered local XE stream required.'',1;
 -- Read-only diagnostic evidence; no checkpoint advancement, no continuity proof.
 SELECT @session SessionName,@path XelPath,CASE WHEN EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=@session) THEN ''RUNNING'' ELSE ''NOT_RUNNING'' END SessionStatus;
 SELECT object_name,timestamp_utc,file_name,file_offset,event_data INTO #Evidence FROM sys.fn_xe_file_target_read_file(@path,NULL,NULL,NULL);
 SELECT TOP(100) object_name,timestamp_utc,file_name,file_offset FROM #Evidence
 ORDER BY timestamp_utc DESC,file_name DESC,file_offset DESC;
END;');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(14,N'Operational health and XE evidence');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
