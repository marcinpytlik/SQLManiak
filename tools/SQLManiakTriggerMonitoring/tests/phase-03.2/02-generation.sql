-- Dedicated test objects only; never modify trg_Orders.
USE TriggerMonitoringLab;
GO
IF OBJECT_ID(N'dbo.Phase032Probe',N'U') IS NOT NULL THROW 51310,'Probe exists; inspect before running.',1;
CREATE TABLE dbo.Phase032Probe(Id int NOT NULL);
EXEC(N'CREATE TRIGGER dbo.trg_Phase032Probe ON dbo.Phase032Probe AFTER INSERT AS BEGIN SET NOCOUNT ON; END;');
GO
USE SQLManiakTriggerMonitoring;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
DECLARE @id bigint,@again bigint,@g bigint,@new bigint;
BEGIN TRY
 EXEC monitoring.RegisterTrigger N'Phase03Lab',N'TriggerMonitoringLab',N'dbo',N'Phase032Probe',N'trg_Phase032Probe',@id OUTPUT;
 SELECT @g=GenerationId FROM monitoring.ObjectGeneration WHERE TriggerId=@id AND ClosedUTC IS NULL;
 EXEC TriggerMonitoringLab.sys.sp_executesql N'DROP TRIGGER dbo.trg_Phase032Probe;';
 DECLARE @v table(TriggerId bigint,GenerationId bigint,ObservedState varchar(20),IdentityStatus varchar(20),DatabaseId int,DatabaseGuid uniqueidentifier,ObjectId int,ParentId int,ObjectCreateDate datetime,IsDisabled bit,ObservationUTC datetime2(7),ErrorNumber int,ErrorMessage nvarchar(2048));
 INSERT @v EXEC monitoring.ValidateTrigger @id;
 IF NOT EXISTS(SELECT 1 FROM @v WHERE ObservedState='MISSING') THROW 51311,'Missing observation failed.',1;
 WAITFOR DELAY '00:00:01';
 EXEC TriggerMonitoringLab.sys.sp_executesql N'CREATE TRIGGER dbo.trg_Phase032Probe ON dbo.Phase032Probe AFTER INSERT AS BEGIN SET NOCOUNT ON; END;';
 DELETE @v;
 INSERT @v EXEC monitoring.ValidateTrigger @id;
 IF NOT EXISTS(SELECT 1 FROM @v WHERE IdentityStatus='CHANGED' AND ObservedState='UNKNOWN') THROW 51312,'Replacement not recognized.',1;
 EXEC monitoring.RegisterTrigger N'Phase03Lab',N'TriggerMonitoringLab',N'dbo',N'Phase032Probe',N'trg_Phase032Probe',@again OUTPUT;
 SELECT @new=GenerationId FROM monitoring.ObjectGeneration WHERE TriggerId=@id AND ClosedUTC IS NULL;
 IF @id<>@again OR @new IS NULL OR @new=@g OR NOT EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE GenerationId=@g AND ClosedUTC IS NOT NULL) THROW 51313,'Generation rollover failed.',1;
 SELECT 'GENERATION_ROLLOVER' TestName,'PASS' Result;
 -- Remove only test configuration; no production data at this stage.
 DELETE monitoring.ObjectGeneration WHERE TriggerId=@id;
 DELETE monitoring.MonitoredTrigger WHERE TriggerId=@id;
 EXEC TriggerMonitoringLab.sys.sp_executesql N'DROP TABLE dbo.Phase032Probe;';
END TRY
BEGIN CATCH
 -- Leave evidence for inspection on failure.
 THROW;
END CATCH;
GO
