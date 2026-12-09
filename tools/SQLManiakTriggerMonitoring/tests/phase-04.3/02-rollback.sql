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
:r importer/00-stage.sql
DECLARE @s bigint,@g uniqueidentifier,@id2 bigint,@rv2 binary(8),@id bigint,@rv binary(8),@err int=0,@bad uniqueidentifier=NEWID(),@file nvarchar(260)=N'/lab/blockwriter_0_1.xel';
IF (SELECT COUNT(*) FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly')<>1 THROW 52140,'Expected exactly one writer fixture.',1;
SELECT @s=s.SourceId,@g=x.StreamGeneration,@id2=c.LastImportedBlockId,@rv2=c.RowVersion
FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId JOIN monitoring.XeCheckpoint c ON c.SourceId=x.SourceId AND c.StreamGeneration=x.StreamGeneration
WHERE s.SourceName LIKE N'BlockWriterLab-%' AND s.InstanceName=N'SyntheticOnly';
IF @id2 IS NULL THROW 52141,'Fixture checkpoint missing.',1;
-- Deliberate incompatible staging schema in a separate test: allow NULL EventData.
-- Writer inserts block then raw insert violates NOT NULL, rolling back both.
-- Drop only the local payload CHECK via metadata, then permit NULL.
DECLARE @drop nvarchar(max)=N'';
SELECT @drop=@drop+N'ALTER TABLE #XeStage DROP CONSTRAINT '+QUOTENAME(name)+N';' FROM tempdb.sys.check_constraints WHERE parent_object_id=OBJECT_ID('tempdb..#XeStage');
EXEC sys.sp_executesql @drop;
ALTER TABLE #XeStage ALTER COLUMN EventData nvarchar(max) NULL;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,12288,N'fault',SYSUTCDATETIME(),NULL);
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,12288,1,@id2,@rv2,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>515 OR @@TRANCOUNT<>0 THROW 52142,'Expected raw insert constraint failure.',1;
IF EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g AND FileOffset=12288)
 OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@id2 AND RowVersion=@rv2)
 THROW 52143,'Failed transaction left block or changed checkpoint.',1;
SELECT 'TX08_TRANSACTION_ROLLBACK PASS' TestName,@err ErrorNumber;
UPDATE #XeStage SET EventData=N'<event/>';
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@bad,@file,12288,1,@id2,@rv2,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52020 OR @@TRANCOUNT<>0 THROW 52144,'Unknown stream accepted.',1;
DECLARE @liveSource bigint,@liveGen uniqueidentifier;
SELECT @liveSource=s.SourceId,@liveGen=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
IF @liveGen IS NULL THROW 52145,'Live stream missing.',1;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @liveSource,@liveGen,@file,12288,1,NULL,NULL,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52115 OR @@TRANCOUNT<>0 THROW 52146,'Live stream guard failed.',1;
SELECT 'TX09_SOURCE_STREAM_VALIDATION PASS' TestName;
IF (SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g)<>2
 OR (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g)<>111
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock b OUTER APPLY(SELECT COUNT_BIG(*) n FROM monitoring.XeRawEvent r WHERE r.BlockId=b.BlockId) c WHERE b.SourceId=@s AND b.StreamGeneration=@g AND c.n<>b.EventCount)
 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@liveSource)
 THROW 52147,'Repository consistency failed.',1;
SELECT 'TX10_REPOSITORY_CONSISTENCY PASS' TestName;
-- Explicitly remove only synthetic fixture after all checks.
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DELETE monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g;
DELETE r FROM monitoring.XeRawEvent r JOIN monitoring.XeImportedBlock b ON b.BlockId=r.BlockId WHERE b.SourceId=@s AND b.StreamGeneration=@g;
DELETE monitoring.XeImportedBlock WHERE SourceId=@s AND StreamGeneration=@g;
DELETE monitoring.XeStream WHERE SourceId=@s AND StreamGeneration=@g;
DELETE monitoring.Source WHERE SourceId=@s AND SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly';
COMMIT;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId=@s) THROW 52148,'Cleanup failed.',1;
SELECT 'SYNTHETIC_FIXTURE_REMOVED PASS' TestName;
GO
