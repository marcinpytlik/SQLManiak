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
SET XACT_ABORT OFF;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>9 THROW 52830,'Expected version 9.',1;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly') THROW 52831,'Retained fixture; inspect.',1;
:r importer/00-stage.sql
DECLARE @s bigint,@a uniqueidentifier,@b uniqueidentifier,@out uniqueidentifier,@fake uniqueidentifier=NEWID(),@id bigint,@rv binary(8),@newId bigint,@newRv binary(8),@err int,@path nvarchar(260),@file nvarchar(260),@offset bigint,@cp bigint,@version binary(8),@main bigint,@mainGen uniqueidentifier,@name sysname=CONCAT(N'BlockWriterLab-Lifecycle-',NEWID()),@utc datetime2(7)=SYSUTCDATETIME();
SELECT @main=s.SourceId,@mainGen=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @main,@mainGen,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@cp OUTPUT,@version OUTPUT;
IF @cp IS NOT NULL THROW 52832,'Unexpected main cursor.',1;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'LifecycleA',N'/lab/lifecycle-a*.xel',@a OUTPUT;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(N'/lab/lifecycle-a_0_1.xel',4096,N'probe',@utc,N'<event/>'),(N'/lab/lifecycle-b_0_2.xel',4096,N'probe',@utc,N'<event/>');
EXEC monitoring.ImportXeBlock @s,@a,N'/lab/lifecycle-a_0_1.xel',4096,1,NULL,NULL,@id OUTPUT,@rv OUTPUT;
IF @id IS NULL OR @rv IS NULL THROW 52833,'Fixture checkpoint absent.',1;
SELECT 'SG01_BASELINE PASS' TestName,@s SourceId,@a OldGeneration,@id OldBlockId;
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,NULL,NULL,N'LifecycleB',N'/lab/lifecycle-b*.xel',N'Synthetic missing file',@out OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52815 OR @@TRANCOUNT<>0 THROW 52834,'Stale checkpoint accepted.',1;
SELECT 'SG02_STALE_CURSOR_REJECTED PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'LifecycleB',N'/lab/lifecycle-a*.xel',N'Synthetic missing file',@out OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52816 OR @@TRANCOUNT<>0 THROW 52835,'Reused path accepted.',1;
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'LifecycleB',N'/lab/lifecycle-b*.xel',N' ',@out OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52811 OR @@TRANCOUNT<>0 THROW 52836,'Missing reason accepted.',1;
SELECT 'SG03_EXPLICIT_CONFIGURATION PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @main,@mainGen,NULL,NULL,N'Forbidden',N'/lab/forbidden*.xel',N'Not authorized',@out OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52814 OR @@TRANCOUNT<>0 THROW 52837,'Main source guard failed.',1;
SELECT 'SG04_MAIN_SOURCE_PROTECTED PASS';
IF (SELECT COUNT(*) FROM monitoring.XeStream WHERE SourceId=@s)<>1 OR NOT EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@s AND StreamGeneration=@a AND ClosedUTC IS NULL) OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@a AND LastImportedBlockId=@id AND RowVersion=@rv) THROW 52838,'Negative tests changed fixture.',1;
EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'LifecycleB',N'/lab/lifecycle-b*.xel',N'Synthetic missing checkpoint file; operator decision',@b OUTPUT;
IF @b IS NULL OR @b=@a OR (SELECT COUNT(*) FROM monitoring.XeStream WHERE SourceId=@s AND ClosedUTC IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM monitoring.XeStream a JOIN monitoring.XeStream b ON b.SourceId=a.SourceId AND b.CreatedUTC=a.ClosedUTC WHERE a.SourceId=@s AND a.StreamGeneration=@a AND b.StreamGeneration=@b AND a.CloseReason=N'Synthetic missing checkpoint file; operator decision' AND b.ClosedUTC IS NULL) THROW 52839,'Transition state mismatch.',1;
SELECT 'SG05_ATOMIC_TRANSITION PASS' TestName,@a OldGeneration,@b NewGeneration;
IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@a AND LastImportedBlockId=@id AND RowVersion=@rv) OR (SELECT COUNT(*) FROM monitoring.XeRawEvent WHERE BlockId=@id)<>1 THROW 52840,'Old history changed.',1;
SELECT 'SG06_HISTORY_PRESERVED PASS';
EXEC monitoring.ResolveXeCursor @s,@b,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@cp OUTPUT,@version OUTPUT;
IF @path<>N'/lab/lifecycle-b*.xel' OR @file IS NOT NULL OR @offset IS NOT NULL OR @cp IS NOT NULL OR @version IS NOT NULL THROW 52841,'New cursor not empty.',1;
SELECT 'SG07_NEW_CURSOR_EMPTY PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@a,N'/lab/lifecycle-a_0_1.xel',4096,1,NULL,NULL,@newId OUTPUT,@newRv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52020 OR @@TRANCOUNT<>0 THROW 52842,'Closed generation writer accepted.',1;
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'LifecycleC',N'/lab/lifecycle-c*.xel',N'Stale transition retry',@out OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52020 OR @@TRANCOUNT<>0 THROW 52843,'Stale generation accepted.',1;
SELECT 'SG08_CLOSED_GENERATION_REJECTED PASS';
EXEC monitoring.ImportXeBlock @s,@b,N'/lab/lifecycle-b_0_2.xel',4096,1,NULL,NULL,@newId OUTPUT,@newRv OUTPUT;
IF @newId IS NULL OR @newRv IS NULL OR @newId=@id OR (SELECT COUNT(*) FROM monitoring.XeCheckpoint WHERE SourceId=@s)<>2 OR (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>2 THROW 52844,'New bootstrap failed.',1;
SELECT 'SG09_INDEPENDENT_BOOTSTRAP PASS';
EXEC monitoring.ResolveXeCursor @main,@mainGen,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@cp OUTPUT,@version OUTPUT;
IF @cp IS NOT NULL OR @path<>N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel' THROW 52845,'Main stream changed.',1;
SELECT 'SG10_MAIN_CURSOR_UNCHANGED PASS';
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s;
DELETE monitoring.XeStream WHERE SourceId=@s;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName=@name AND InstanceName=N'SyntheticOnly';
COMMIT;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 52846,'Cleanup failed.',1;
SELECT 'SYNTHETIC_FIXTURE_REMOVED PASS';
GO
