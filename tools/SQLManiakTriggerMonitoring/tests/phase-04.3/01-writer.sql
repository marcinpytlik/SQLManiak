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
DECLARE @s bigint,@g uniqueidentifier,@id1 bigint,@id2 bigint,@rv1 binary(8),@rv2 binary(8),@id bigint,@rv binary(8),@err int,
 @file nvarchar(260)=N'/lab/blockwriter_0_1.xel',@utc datetime2(7)=SYSUTCDATETIME(),
 @payload nvarchar(max)=N'<event>'+REPLICATE(CONVERT(nvarchar(max),N'Z'),24000)+N'</event>',
 @name sysname=CONCAT(N'BlockWriterLab-',NEWID()),@n int=0;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName LIKE N'BlockWriterLab-%' AND InstanceName=N'SyntheticOnly') THROW 52149,'Prior fixture retained; inspect before retry.',1;
-- This fixture must commit so the actual writer owns its transaction.
INSERT monitoring.Source(SourceName,InstanceName) VALUES(@name,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'BlockWriterProbe',N'/lab/blockwriter*.xel',@g OUTPUT;
SELECT 'FIXTURE_CREATED' TestName,@s SourceId,@g StreamGeneration;
WHILE @n<110
BEGIN
 INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,4096,N'probe',@utc,@payload);
 SET @n+=1;
END;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@file,8192,N'next',@utc,N'<event/>'),(@file,12288,N'failure',@utc,N'<event/>');
EXEC monitoring.ImportXeBlock @s,@g,@file,4096,110,NULL,NULL,@id1 OUTPUT,@rv1 OUTPUT;
IF @id1 IS NULL OR @rv1 IS NULL OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@id1 AND RowVersion=@rv1) THROW 52130,'First checkpoint failed.',1;
SELECT 'TX01_FIRST_BLOCK_IMPORT PASS' TestName,@id1 BlockId;
IF (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent WHERE BlockId=@id1)<>110 OR NOT EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@id1 AND EventCount=110) THROW 52131,'Multi-event count mismatch.',1;
SELECT 'TX02_MULTI_EVENT_BLOCK PASS' TestName;
IF EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE BlockId=@id1 AND (DATALENGTH(EventData)<>DATALENGTH(@payload) OR CONVERT(varbinary(max),EventData)<>CONVERT(varbinary(max),@payload) OR EventTimestampUTC<>@utc OR EventName<>N'probe')) THROW 52132,'Payload mismatch.',1;
SELECT 'TX03_PAYLOAD_PRESERVATION PASS' TestName,DATALENGTH(@payload) PayloadBytes;
IF (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent WHERE BlockId=@id1 AND EventHash=CONVERT(binary(32),HASHBYTES('SHA2_256',@payload)))<>110 THROW 52133,'Identical events lost.',1;
SELECT 'TX04_MULTIPLICITY_PRESERVATION PASS' TestName;
EXEC monitoring.ImportXeBlock @s,@g,@file,8192,1,@id1,@rv1,@id2 OUTPUT,@rv2 OUTPUT;
IF @id2 IS NULL OR @rv2 IS NULL OR @rv2=@rv1 OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@id2 AND RowVersion=@rv2) THROW 52134,'Checkpoint advancement failed.',1;
SELECT 'TX05_CHECKPOINT_ADVANCEMENT PASS' TestName,@id2 BlockId;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,12288,1,@id1,@rv1,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52116 OR @@TRANCOUNT<>0 THROW 52135,'Stale checkpoint not rejected.',1;
-- Same block ID but stale rowversion must also reject.
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,12288,1,@id2,@rv1,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52116 OR @@TRANCOUNT<>0 THROW 52135,'Stale rowversion not rejected.',1;
SELECT 'TX06_CHECKPOINT_CAS PASS' TestName;
SET @err=0;
BEGIN TRY
 EXEC monitoring.ImportXeBlock @s,@g,@file,12288,2,@id2,@rv2,@id OUTPUT,@rv OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52118 OR @@TRANCOUNT<>0 THROW 52136,'Incorrect event count not rejected.',1;
SELECT 'TX07_INVALID_EVENT_COUNT PASS' TestName;
-- Rollback is tested in the next independent connection.
SELECT 'WRITER_BASELINE PASS' TestName;
-- Keep fixture for second test using unique name; no other writer test may run concurrently.
GO
