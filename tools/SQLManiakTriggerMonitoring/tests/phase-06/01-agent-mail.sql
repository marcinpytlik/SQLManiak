USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>13 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53460,'Expected schema 0013 LAB.',1;
IF EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE IsEnabled=1) OR EXISTS(SELECT 1 FROM msdb.dbo.sysjobs WHERE name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail') AND enabled=1) THROW 53461,'Disable dispatch and both jobs before test.',1;
IF (SELECT COUNT(*) FROM msdb.dbo.sysjobs j JOIN msdb.dbo.sysjobschedules js ON js.job_id=j.job_id JOIN msdb.dbo.sysschedules s ON s.schedule_id=js.schedule_id WHERE j.name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail') AND j.enabled=0 AND s.enabled=1 AND s.freq_type=4 AND s.freq_interval=1 AND s.freq_subday_type=4 AND s.freq_subday_interval=1)<>2 THROW 53462,'Job schedule mismatch.',1;
SELECT 'AM01_JOBS_DISABLED_MINUTE PASS';
IF OBJECT_ID(N'TriggerMonitoringLab.dbo.Phase06Orders') IS NOT NULL OR EXISTS(SELECT 1 FROM monitoring.MonitoredTrigger WHERE TableName=N'Phase06Orders') THROW 53463,'Retained fixture; inspect.',1;
DECLARE @id bigint,@incident bigint,@obs bigint,@first datetime2(7),@alert bigint,@job uniqueidentifier,@history int,@deadline datetime2(7),@runStatus int;
EXEC(N'USE TriggerMonitoringLab; CREATE TABLE dbo.Phase06Orders(Id int PRIMARY KEY);');
EXEC(N'USE TriggerMonitoringLab; EXEC(N''CREATE TRIGGER dbo.trg_Phase06Orders ON dbo.Phase06Orders AFTER INSERT AS BEGIN SET NOCOUNT ON; END;'');');
EXEC monitoring.RegisterTrigger N'Phase03Lab',N'TriggerMonitoringLab',N'dbo',N'Phase06Orders',N'trg_Phase06Orders',@id OUTPUT;
EXEC(N'USE TriggerMonitoringLab; DISABLE TRIGGER dbo.trg_Phase06Orders ON dbo.Phase06Orders;');
EXEC monitoring.PollTrigger @id;
SELECT @incident=IncidentId,@obs=OpenedObservationId FROM monitoring.TriggerIncident WHERE TriggerId=@id AND ClosedUTC IS NULL;
IF @incident IS NULL THROW 53464,'Incident absent.',1;
SET @first=DATEADD(minute,-61,SYSUTCDATETIME());
UPDATE monitoring.TriggerObservation SET ObservedUTC=@first WHERE ObservationId=@obs;
UPDATE monitoring.TriggerIncident SET FirstObservedDisabledUTC=@first WHERE IncidentId=@incident;
SELECT @job=job_id FROM msdb.dbo.sysjobs WHERE name=N'SQLManiakTriggerMonitoring-Poll';
-- Run actual job manually while schedule remains disabled; no mail job started.
SELECT @history=ISNULL(MAX(instance_id),0) FROM msdb.dbo.sysjobhistory WHERE job_id=@job AND step_id=0;
EXEC msdb.dbo.sp_start_job @job_id=@job;
SET @deadline=DATEADD(second,90,SYSUTCDATETIME());
WHILE SYSUTCDATETIME()<@deadline
BEGIN
 SELECT TOP(1) @runStatus=run_status FROM msdb.dbo.sysjobhistory WHERE job_id=@job AND step_id=0 AND instance_id>@history ORDER BY instance_id DESC;
 IF @runStatus IS NOT NULL BREAK;
 WAITFOR DELAY '00:00:01';
END;
IF ISNULL(@runStatus,-1)<>1 THROW 53465,'Actual Agent job did not succeed.',1;
SELECT 'AM02_AGENT_POLL PASS';
SELECT @alert=AlertId FROM monitoring.AlertHistory WHERE IncidentId=@incident AND AlertType='CONTINUITY_UNCERTAIN';
IF @alert IS NULL OR NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@alert AND DispatchStatus='PENDING' AND AttemptCount=0) THROW 53466,'Alert missing.',1;
EXEC monitoring.DispatchAlerts;
IF NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=@alert AND DispatchStatus='PENDING' AND AttemptCount=0 AND MailItemId IS NULL) THROW 53467,'Disabled dispatch changed outbox.',1;
SELECT 'AM03_ALERT_QUEUED_DISPATCH_DISABLED PASS';
-- Keep fixture and alert for optional real SMTP smoke test. Do not send anything automatically.
SELECT @id TriggerId,@incident IncidentId,@alert AlertId,'PENDING' DispatchStatus;
SELECT 'PHASE06_AGENT_OUTBOX PASS';
GO
