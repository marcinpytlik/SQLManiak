-- Phase 04.5F: explicit synthetic-only generation transition.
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
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 52800,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 52801,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 52802,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 52803,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9)) THROW 52804,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.XeStream',N'U') IS NULL OR OBJECT_ID(N'monitoring.ResolveXeCursor',N'P') IS NULL THROW 52805,'Stream schema missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=9)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=9 AND MigrationName=N'Explicit XE stream generation transition') OR OBJECT_ID(N'monitoring.TransitionXeStream',N'P') IS NULL OR NOT EXISTS(SELECT 1 FROM sys.sql_modules WHERE object_id=OBJECT_ID(N'monitoring.TransitionXeStream') AND uses_ansi_nulls=1 AND uses_quoted_identifier=1) THROW 52806,'Migration 0009 drift detected.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.TransitionXeStream') IS NOT NULL THROW 52807,'Conflicting procedure.',1;
  EXEC(N'CREATE PROCEDURE monitoring.TransitionXeStream
 @SourceId bigint,
 @ExpectedGeneration uniqueidentifier,
 @ExpectedBlockId bigint,
 @ExpectedCheckpointVersion binary(8),
 @NewSessionName sysname,
 @NewXelPath nvarchar(260),
 @CloseReason nvarchar(2048),
 @NewGeneration uniqueidentifier OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 52810,''Independent transaction required.'',1;
 SET XACT_ABORT ON;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET @NewGeneration=NULL;
 IF @SourceId IS NULL OR @ExpectedGeneration IS NULL OR NULLIF(LTRIM(RTRIM(@NewSessionName)),N'''') IS NULL OR NULLIF(LTRIM(RTRIM(@NewXelPath)),N'''') IS NULL OR NULLIF(LTRIM(RTRIM(@CloseReason)),N'''') IS NULL THROW 52811,''Explicit generation, configuration and reason required.'',1;
 IF (@ExpectedBlockId IS NULL AND @ExpectedCheckpointVersion IS NOT NULL) OR (@ExpectedBlockId IS NOT NULL AND @ExpectedCheckpointVersion IS NULL) THROW 52812,''Expected checkpoint pair required.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @rc int,@resource nvarchar(255)=CONCAT(N''SQLManiakTriggerMonitoring:stream:'',@SourceId),@path nvarchar(260),@file nvarchar(260),@offset bigint,@oldBlock bigint,@oldVersion binary(8),@now datetime2(7),@next uniqueidentifier=NEWID();
  EXEC @rc=sys.sp_getapplock @Resource=@resource,@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
  IF @rc<0 THROW 52813,''Source lock unavailable.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@SourceId AND InstanceName=N''SyntheticOnly'' AND SourceName LIKE N''BlockWriterLab-Lifecycle-%'' AND IsEnabled=1) THROW 52814,''Lifecycle restricted to synthetic LAB sources.'',1;
  EXEC monitoring.ResolveXeCursor @SourceId,@ExpectedGeneration,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@oldBlock OUTPUT,@oldVersion OUTPUT;
  IF (@oldBlock IS NULL AND @ExpectedBlockId IS NOT NULL) OR (@oldBlock IS NOT NULL AND @ExpectedBlockId IS NULL) OR @oldBlock<>@ExpectedBlockId OR @oldVersion<>@ExpectedCheckpointVersion THROW 52815,''Stale checkpoint.'',1;
  -- Require a distinct configured path, not proof of disjoint file membership.
  IF EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@SourceId AND XelPath=@NewXelPath COLLATE Latin1_General_100_BIN2) THROW 52816,''New generation requires unused configured path.'',1;
  SET @now=SYSUTCDATETIME();
  UPDATE monitoring.XeStream SET ClosedUTC=@now,CloseReason=@CloseReason WHERE SourceId=@SourceId AND StreamGeneration=@ExpectedGeneration AND ClosedUTC IS NULL;
  IF @@ROWCOUNT<>1 THROW 52817,''Expected active generation changed.'',1;
  INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath,CreatedUTC) VALUES(@SourceId,@next,@NewSessionName,@NewXelPath,@now);
  COMMIT;
  SET @NewGeneration=@next;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(9,N'Explicit XE stream generation transition');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
