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
SET XACT_ABORT ON;
DECLARE @t bigint,@s bigint,@g bigint,@o bigint,@utc datetime2(7);
SELECT @s=s.SourceId,@t=t.TriggerId,@g=g.GenerationId,@o=o.ObservationId,@utc=o.ObservedUTC
FROM monitoring.Source s JOIN monitoring.MonitoredTrigger t ON t.SourceId=s.SourceId
JOIN monitoring.ObjectGeneration g ON g.TriggerId=t.TriggerId
JOIN monitoring.TriggerObservation o ON o.TriggerId=t.TriggerId AND o.GenerationId=g.GenerationId
WHERE s.SourceName=N'ConcurrencyProbe';
IF @o IS NULL THROW 51801,'Fixture missing.',1;

SET CONTEXT_INFO 0xB1;
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.TriggerIncident(TriggerId,GenerationId,OpenedObservationId,FirstObservedDisabledUTC) VALUES(@t,@g,@o,@utc);
 COMMIT;
 THROW 51804,'Duplicate committed unexpectedly.',1;
END TRY
BEGIN CATCH
 DECLARE @err int=ERROR_NUMBER();
 IF @@TRANCOUNT>0 ROLLBACK;
 IF @err NOT IN(2601,2627) THROW;
 SELECT 'B_DUPLICATE_REJECTED PASS',@err ErrorNumber;
END CATCH;
GO
