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
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName=N'ConcurrencyProbe') THROW 51800,'Fixture already exists.',1;
BEGIN TRANSACTION;
DECLARE @s bigint,@t bigint,@g bigint,@utc datetime2(7)=SYSUTCDATETIME(),@guid uniqueidentifier=NEWID();
INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'ConcurrencyProbe',N'SyntheticOnly'); SET @s=SCOPE_IDENTITY();
INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@s,N'Synthetic',N'dbo',N'T1',N'trg_A'); SET @t=SCOPE_IDENTITY();
INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate) VALUES(@t,5,@guid,101,200,CONVERT(datetime,@utc)); SET @g=SCOPE_IDENTITY();
INSERT monitoring.TriggerObservation(TriggerId,GenerationId,ObservedUTC,ObservedState,IdentityStatus,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,IsDisabled)
VALUES(@t,@g,@utc,'DISABLED','MATCH',5,@guid,101,200,CONVERT(datetime,@utc),1);
COMMIT;
SELECT 'FIXTURE PASS';
GO
