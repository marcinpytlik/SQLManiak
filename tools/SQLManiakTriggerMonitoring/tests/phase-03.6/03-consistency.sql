USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
IF EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent e WHERE e.BlockId=b.BlockId) c WHERE b.EventCount<>c.n)
 THROW 51720,'Incomplete stored XE block.',1;
IF EXISTS(SELECT 1 FROM monitoring.AlertHistory a LEFT JOIN monitoring.AlertOutbox q ON q.AlertId=a.AlertId WHERE q.AlertId IS NULL)
 THROW 51721,'Alert without outbox.',1;
IF EXISTS(SELECT 1 FROM monitoring.TriggerState s JOIN monitoring.TriggerObservation o ON o.ObservationId=s.LastObservationId
 LEFT JOIN monitoring.TriggerIncident i ON i.IncidentId=s.CurrentIncidentId
 WHERE s.CurrentState<>o.ObservedState OR (s.CurrentIncidentId IS NOT NULL AND i.ClosedUTC IS NOT NULL))
 THROW 51722,'State pointer mismatch.',1;
SELECT 'INT13_REPOSITORY_CONSISTENCY' TestName,'PASS' Result;
GO
