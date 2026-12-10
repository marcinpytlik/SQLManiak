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

SET CONTEXT_INFO 0xA1;
BEGIN TRANSACTION;
DECLARE @i bigint=(SELECT IncidentId FROM monitoring.TriggerIncident WHERE TriggerId=@t AND ClosedUTC IS NULL),@a bigint;
IF @i IS NULL THROW 51802,'Incident missing.',1;
INSERT monitoring.AlertHistory(SourceId,TriggerId,GenerationId,IncidentId,AlertType,Subject,Body)
VALUES(@s,@t,@g,@i,'CONTINUITY_UNCERTAIN',N'Synthetic concurrency test',N'No real mail');
SET @a=SCOPE_IDENTITY();
INSERT monitoring.AlertOutbox(AlertId) VALUES(@a);
-- Publish readiness only after successful acquisition/write.
INSERT tempdb.dbo.Phase036BSignal(SignalName,SessionId) VALUES('READY',@@SPID);
RAISERROR('A_WRITE_READY',0,1) WITH NOWAIT;
DECLARE @deadline datetime2(7)=DATEADD(second,120,SYSUTCDATETIME());
WHILE NOT EXISTS(SELECT 1 FROM tempdb.dbo.Phase036BRelease WITH (READUNCOMMITTED) WHERE SignalName='RELEASE')
BEGIN
 IF SYSUTCDATETIME()>@deadline THROW 51803,'Observer did not release writer A.',1;
 WAITFOR DELAY '00:00:00.200';
END;
COMMIT;
SELECT 'A_COMMIT PASS';
GO
