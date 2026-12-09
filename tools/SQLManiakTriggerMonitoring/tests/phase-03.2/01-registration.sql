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
DECLARE @id bigint,@again bigint,@g bigint,@source sysname=N'Phase03Lab';
EXEC monitoring.RegisterTrigger @source,N'TriggerMonitoringLab',N'dbo',N'Orders',N'trg_Orders',@id OUTPUT;
SELECT @g=GenerationId FROM monitoring.ObjectGeneration WHERE TriggerId=@id AND ClosedUTC IS NULL;
EXEC monitoring.RegisterTrigger @source,N'TriggerMonitoringLab',N'dbo',N'Orders',N'trg_Orders',@again OUTPUT;
IF @id IS NULL OR @id<>@again OR @g IS NULL OR NOT EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE GenerationId=@g AND ClosedUTC IS NULL) THROW 51300,'Registration replay failed.',1;
IF NOT EXISTS(SELECT 1 FROM monitoring.MonitoredTrigger WHERE TriggerId=@id AND AlertThresholdMinutes=60 AND PollingIntervalSeconds=60 AND MetadataLockTimeoutMs=3000) THROW 51301,'Unexpected defaults.',1;
SELECT 'REGISTER_REPLAY' TestName,'PASS' Result;
DECLARE @state varchar(20),@identity varchar(20),@error int;
SET LOCK_TIMEOUT 1234;
EXEC monitoring.ValidateTrigger @id,@state OUTPUT,@identity OUTPUT,@error OUTPUT,0;
IF ISNULL(@identity,'')<>'MATCH' OR ISNULL(@state,'') NOT IN('ENABLED','DISABLED') OR @error IS NOT NULL THROW 51302,'Validation failed.',1;
IF @@LOCK_TIMEOUT<>1234 THROW 51304,'Validation leaked lock timeout.',1;
EXEC monitoring.RegisterTrigger @source,N'TriggerMonitoringLab',N'dbo',N'Orders',N'trg_Orders',@again OUTPUT;
IF @@LOCK_TIMEOUT<>1234 THROW 51305,'Registration leaked lock timeout.',1;
SET LOCK_TIMEOUT -1;
SELECT @state ObservedState,@identity IdentityStatus;
SELECT 'LOCK_TIMEOUT_SCOPE' TestName,'PASS' Result;
SELECT 'VALIDATE' TestName,'PASS' Result;
DECLARE @err int=0,@bad bigint;
BEGIN TRY
 EXEC monitoring.RegisterTrigger @source,N'TriggerMonitoringLab',N'dbo',N'Orders',N'__not_existing_phase03',@bad OUTPUT;
END TRY
BEGIN CATCH
 SET @err=ERROR_NUMBER();
END CATCH;
IF @err<>51213 THROW 51303,'Missing trigger test failed.',1;
SELECT 'MISSING_REGISTRATION' TestName,'PASS' Result;
GO
