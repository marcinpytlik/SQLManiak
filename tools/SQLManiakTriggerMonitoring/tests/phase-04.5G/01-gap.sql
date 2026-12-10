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
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>10 THROW 52930,'Expected version 10.',1;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly') THROW 52931,'Retained fixture; inspect.',1;
:r importer/00-stage.sql
DECLARE @s bigint,@a uniqueidentifier,@b uniqueidentifier,@id bigint,@rv binary(8),@newId bigint,@newRv binary(8),@gap bigint,@again bigint,@err int,@name sysname=CONCAT(N'BlockWriterLab-Lifecycle-Gap-',NEWID()),@utc datetime2(7)=SYSUTCDATETIME(),@main bigint,@mainGen uniqueidentifier;
SELECT @main=s.SourceId,@mainGen=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
IF @main IS NULL OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@main) THROW 52932,'Unexpected main source.',1;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'GapA',N'/lab/gap-a*.xel',@a OUTPUT;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(N'/lab/gap-a_0_1.xel',4096,N'probe',@utc,N'<event/>'),(N'/lab/gap-a_0_1.xel',8192,N'next',@utc,N'<event/>'),(N'/lab/gap-b_0_2.xel',4096,N'probe',@utc,N'<event/>');
EXEC monitoring.ImportXeBlock @s,@a,N'/lab/gap-a_0_1.xel',4096,1,NULL,NULL,@id OUTPUT,@rv OUTPUT;
IF @id IS NULL OR @rv IS NULL THROW 52933,'Fixture checkpoint absent.',1;
SELECT 'MG01_BASELINE PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.RecordMissingXeCheckpoint @main,@mainGen,@id,@rv,N'Synthetic evidence',@gap OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52913 OR @@TRANCOUNT<>0 THROW 52934,'Main guard failed.',1;
SET @err=0;
DECLARE @bad binary(8)=0x0000000000000000;
BEGIN TRY
 EXEC monitoring.RecordMissingXeCheckpoint @s,@a,@id,@bad,N'Synthetic evidence',@gap OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52914 OR @@TRANCOUNT<>0 OR EXISTS(SELECT 1 FROM monitoring.MonitoringGap WHERE SourceId=@s) THROW 52935,'Stale evidence accepted.',1;
SELECT 'MG02_STALE_AND_MAIN_REJECTED PASS';
EXEC monitoring.RecordMissingXeCheckpoint @s,@a,@id,@rv,N'Synthetic missing checkpoint file; OS error 2',@gap OUTPUT;
EXEC monitoring.RecordMissingXeCheckpoint @s,@a,@id,@rv,N'Repeated detection',@again OUTPUT;
IF @gap IS NULL OR @again IS NULL OR @gap<>@again OR (SELECT COUNT(*) FROM monitoring.MonitoringGap WHERE SourceId=@s)<>1 OR NOT EXISTS(SELECT 1 FROM monitoring.XeStreamGap x JOIN monitoring.MonitoringGap g ON x.GapId=g.GapId WHERE x.GapId=@gap AND x.IsOpen=1 AND x.CheckpointBlockId=@id AND x.CheckpointVersion=@rv AND g.GapType='XEL_LOST' AND g.EndedUTC IS NULL) THROW 52936,'Gap registration mismatch.',1;
SELECT 'MG03_GAP_RECORDED PASS' TestName,@gap GapId;
SELECT 'MG04_DUPLICATE_DETECTION PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@a,N'/lab/gap-a_0_1.xel',8192,1,@id,@rv,@newId OUTPUT,@newRv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52918 OR @@TRANCOUNT<>0 THROW 52937,'Writer not blocked.',1;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@a,N'/lab/gap-a_0_1.xel',4096,1,NULL,NULL,@newId OUTPUT,@newRv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52918 OR @@TRANCOUNT<>0 THROW 52938,'Replay not blocked.',1;
SELECT 'MG05_IMPORT_AND_REPLAY_BLOCKED PASS';
SET @err=0;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'GapB',N'/lab/gap-b*.xel',N'Operator recovery',@b OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52916 OR @@TRANCOUNT<>0 THROW 52939,'Transition bypassed gap.',1;
SET @err=0;
DECLARE @wrong bigint=-1;
BEGIN TRY
 EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'GapB',N'/lab/gap-b*.xel',N'Operator recovery',@b OUTPUT,@wrong;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52916 OR @@TRANCOUNT<>0 THROW 52940,'Wrong gap accepted.',1;
IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@a AND LastImportedBlockId=@id AND RowVersion=@rv) OR (SELECT COUNT(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s)<>1 OR (SELECT COUNT(*) FROM monitoring.XeStream WHERE SourceId=@s)<>1 THROW 52941,'Blocked operation changed history.',1;
SELECT 'MG06_EXPLICIT_GAP_REQUIRED PASS';
EXEC monitoring.TransitionXeStream @s,@a,@id,@rv,N'GapB',N'/lab/gap-b*.xel',N'Operator recovery',@b OUTPUT,@gap;
IF @b IS NULL OR NOT EXISTS(SELECT 1 FROM monitoring.XeStreamGap x JOIN monitoring.MonitoringGap g ON x.GapId=g.GapId JOIN monitoring.XeStream a ON a.SourceId=x.SourceId AND a.StreamGeneration=x.StreamGeneration JOIN monitoring.XeStream b ON b.SourceId=x.SourceId AND b.StreamGeneration=x.RecoveryGeneration WHERE x.GapId=@gap AND x.IsOpen=0 AND x.RecoveryGeneration=@b AND x.RecoveryBy=ORIGINAL_LOGIN() AND g.EndedUTC=a.ClosedUTC AND b.CreatedUTC=a.ClosedUTC AND b.ClosedUTC IS NULL) THROW 52942,'Recovery mismatch.',1;
SELECT 'MG07_ATOMIC_RECOVERY_LINK PASS' TestName,@b RecoveryGeneration;
IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@a AND LastImportedBlockId=@id AND RowVersion=@rv) OR (SELECT COUNT(*) FROM monitoring.XeRawEvent WHERE BlockId=@id)<>1 THROW 52943,'History lost.',1;
EXEC monitoring.ImportXeBlock @s,@b,N'/lab/gap-b_0_2.xel',4096,1,NULL,NULL,@newId OUTPUT,@newRv OUTPUT;
IF @newId IS NULL OR @newRv IS NULL OR (SELECT COUNT(*) FROM monitoring.XeCheckpoint WHERE SourceId=@s)<>2 OR (SELECT COUNT(*) FROM monitoring.MonitoringGap WHERE SourceId=@s)<>1 THROW 52944,'New bootstrap or gap history failed.',1;
SELECT 'MG08_HISTORY_AND_NEW_BOOTSTRAP PASS';
IF EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@main) OR EXISTS(SELECT 1 FROM monitoring.XeStreamGap WHERE SourceId=@main) OR NOT EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId=@main AND StreamGeneration=@mainGen AND ClosedUTC IS NULL) THROW 52945,'Main changed.',1;
SELECT 'MG09_MAIN_UNCHANGED PASS';
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeStreamGap WHERE SourceId=@s;
DELETE monitoring.MonitoringGap WHERE SourceId=@s;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s;
DELETE monitoring.XeStream WHERE SourceId=@s;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName=@name AND InstanceName=N'SyntheticOnly';
COMMIT;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 52946,'Cleanup failed.',1;
SELECT 'SYNTHETIC_FIXTURE_REMOVED PASS';
GO
