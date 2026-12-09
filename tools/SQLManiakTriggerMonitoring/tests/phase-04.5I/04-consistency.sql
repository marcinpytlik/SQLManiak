USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
IF EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent r WHERE r.BlockId=b.BlockId) q WHERE q.n<>b.EventCount) THROW 53120,'Raw count mismatch.',1;
IF EXISTS(SELECT 1 FROM monitoring.XeStreamGap x JOIN monitoring.MonitoringGap g ON g.GapId=x.GapId WHERE (x.IsOpen=1 AND g.EndedUTC IS NOT NULL) OR (x.IsOpen=0 AND g.EndedUTC IS NULL)) THROW 53121,'Gap state mismatch.',1;
IF EXISTS(SELECT 1 FROM monitoring.AlertHistory a WHERE NOT EXISTS(SELECT 1 FROM monitoring.AlertOutbox o WHERE o.AlertId=a.AlertId)) THROW 53122,'Missing outbox.',1;
IF EXISTS(SELECT 1 FROM monitoring.XeBlockPlan p JOIN monitoring.XeImportedBlock b ON b.SourceId=p.SourceId AND b.StreamGeneration=p.StreamGeneration AND b.FileName=p.FileName AND b.FileOffset=p.FileOffset WHERE b.EventCount<>p.EventCount) THROW 53123,'Plan count mismatch.',1;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE InstanceName=N'SyntheticOnly' AND SourceName LIKE N'BlockWriterLab-%') THROW 53124,'Retained fixture.',1;
SELECT 'IA09_REPOSITORY_CONSISTENCY PASS';
GO
