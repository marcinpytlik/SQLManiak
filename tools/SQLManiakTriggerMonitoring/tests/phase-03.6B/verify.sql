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
SET LOCK_TIMEOUT 60000;
DECLARE @t bigint=(SELECT t.TriggerId FROM monitoring.MonitoredTrigger t JOIN monitoring.Source s ON s.SourceId=t.SourceId WHERE s.SourceName=N'ConcurrencyProbe');
IF @t IS NULL THROW 51810,'Fixture missing.',1;
IF (SELECT COUNT(*) FROM monitoring.TriggerIncident WHERE TriggerId=@t AND ClosedUTC IS NULL)<>1 THROW 51811,'Expected one open incident.',1;
IF (SELECT COUNT(*) FROM monitoring.AlertHistory WHERE TriggerId=@t AND AlertType='CONTINUITY_UNCERTAIN')<>1 THROW 51812,'Expected one alert.',1;
IF (SELECT COUNT(*) FROM monitoring.AlertOutbox q JOIN monitoring.AlertHistory a ON a.AlertId=q.AlertId WHERE a.TriggerId=@t AND a.AlertType='CONTINUITY_UNCERTAIN' AND q.DispatchStatus='PENDING')<>1 THROW 51813,'Expected one pending outbox.',1;
SELECT 'CONCURRENT_FINAL_COUNTS PASS';
GO
