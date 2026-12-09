USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>14 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53640,'Expected schema 0014 LAB.',1;
IF EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE IsEnabled=1) OR EXISTS(SELECT 1 FROM msdb.dbo.sysjobs WHERE name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail') AND enabled=1) THROW 53641,'Disable jobs and dispatch before test.',1;
IF NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE AlertId=13 AND DispatchStatus='MAIL_SENT' AND AttemptCount=1 AND MailItemId=1) THROW 53642,'Phase06 acceptance evidence missing.',1;
DECLARE @id bigint,@source bigint,@obs bigint,@last datetime2(7),@gap bigint;
SELECT @id=TriggerId,@source=SourceId FROM monitoring.MonitoredTrigger WHERE DatabaseName=N'TriggerMonitoringLab' AND TableName=N'Phase06Orders' AND TriggerName=N'trg_Phase06Orders';
IF @id IS NULL THROW 53643,'Phase06 fixture missing.',1;
-- Real metadata rollback, existing disabled fixture must remain disabled.
EXEC(N'USE TriggerMonitoringLab; BEGIN TRANSACTION; ENABLE TRIGGER dbo.trg_Phase06Orders ON dbo.Phase06Orders; ROLLBACK;');
EXEC monitoring.PollTrigger @id;
IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@id AND CurrentState='DISABLED' AND CurrentIncidentId=8) THROW 53644,'Rollback changed observed state.',1;
SELECT 'PR01_ROLLBACK PASS';
-- Health check may record gaps for other enabled LAB registrations; keep actual test confined to this fixture.
-- Temporarily age only the fixture last observation, without changing server clock.
SELECT @obs=LastObservationId FROM monitoring.TriggerState WHERE TriggerId=@id;
SELECT @last=ObservedUTC FROM monitoring.TriggerObservation WHERE ObservationId=@obs;
UPDATE monitoring.TriggerObservation SET ObservedUTC=DATEADD(minute,-5,SYSUTCDATETIME()) WHERE ObservationId=@obs;
EXEC monitoring.CheckHealth;
EXEC monitoring.CheckHealth;
SELECT @gap=GapId FROM monitoring.MonitoringGap WHERE TriggerId=@id AND Detail=N'Phase07-08 stale polling' AND EndedUTC IS NULL;
IF @gap IS NULL OR (SELECT COUNT(*) FROM monitoring.AlertHistory WHERE GapId=@gap AND AlertType='MONITORING_GAP')<>1 OR NOT EXISTS(SELECT 1 FROM monitoring.vOperationalHealth WHERE TriggerId=@id AND HealthStatus='STALE') THROW 53645,'Health gap/dedup failed.',1;
UPDATE monitoring.TriggerObservation SET ObservedUTC=@last WHERE ObservationId=@obs;
EXEC monitoring.PollTrigger @id;
EXEC monitoring.CheckHealth;
IF NOT EXISTS(SELECT 1 FROM monitoring.MonitoringGap WHERE GapId=@gap AND EndedUTC IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM monitoring.vOperationalHealth WHERE TriggerId=@id AND HealthStatus='RECENT') THROW 53646,'Health recovery failed.',1;
SELECT 'PR02_HEALTH_GAP_RECOVERY PASS';
-- XE evidence is read only, does not alter the accepted writer or continuity policy.
EXEC monitoring.ReadXeEvidence @source;
IF EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@source) OR EXISTS(SELECT 1 FROM monitoring.TriggerIncident WHERE TriggerId=@id AND ContinuityStatus='CONFIRMED') THROW 53647,'Unexpected live checkpoint or continuity assertion.',1;
SELECT 'PR03_XE_EVIDENCE PASS';
-- Return the dedicated demo trigger to enabled and disable only its registration; preserve mail evidence.
EXEC(N'USE TriggerMonitoringLab; ENABLE TRIGGER dbo.trg_Phase06Orders ON dbo.Phase06Orders;');
EXEC monitoring.PollTrigger @id;
UPDATE monitoring.MonitoredTrigger SET IsEnabled=0 WHERE TriggerId=@id AND TableName=N'Phase06Orders';
IF NOT EXISTS(SELECT 1 FROM monitoring.TriggerState WHERE TriggerId=@id AND CurrentState='ENABLED' AND CurrentIncidentId IS NULL) THROW 53648,'Fixture recovery failed.',1;
SELECT 'PR04_SAFE_DEMO_CLOSE PASS';
SELECT 'PHASE 07-08 LAB PASS - PRODUCTION GATES OPEN';
GO
