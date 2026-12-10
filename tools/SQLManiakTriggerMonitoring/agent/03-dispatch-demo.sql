-- Explicit opt-in only after approved SMTP profile/recipient configured.
USE SQLManiakTriggerMonitoring;
GO
IF DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53470,'LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE ConfigurationId=1 AND IsEnabled=1) THROW 53471,'Explicitly enable configured mail first.',1;
IF EXISTS(SELECT 1 FROM monitoring.AlertOutbox o JOIN monitoring.AlertHistory a ON a.AlertId=o.AlertId LEFT JOIN monitoring.MonitoredTrigger t ON t.TriggerId=a.TriggerId WHERE o.DispatchStatus IN('PENDING','RETRY') AND (t.TriggerId IS NULL OR t.TableName<>N'Phase06Orders')) THROW 53472,'Unrelated pending alerts exist; review before smoke test.',1;
EXEC monitoring.DispatchAlerts @MaxAlerts=1;
EXEC monitoring.ReconcileMailStatus;
SELECT a.AlertId,a.AlertType,o.DispatchStatus,o.MailItemId,o.AttemptCount,o.LastError FROM monitoring.AlertHistory a JOIN monitoring.AlertOutbox o ON o.AlertId=a.AlertId JOIN monitoring.MonitoredTrigger t ON t.TriggerId=a.TriggerId WHERE t.TableName=N'Phase06Orders';
GO
