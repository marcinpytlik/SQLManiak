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
DECLARE @XelPath nvarchar(260),@InitialFile nvarchar(260),@InitialOffset bigint,@block bigint,@rv binary(8),@s bigint,@g uniqueidentifier;
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL;
EXEC monitoring.ResolveXeCursor @s,@g,@XelPath OUTPUT,@InitialFile OUTPUT,@InitialOffset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @block IS NOT NULL THROW 52050,'Expected no durable checkpoint before importer.',1;
:r importer/00-stage.sql
:r importer/01-xel-reader.sql
:r importer/02-block-summary.sql
-- Choose an earlier file with at least two blocks and a later file. LAB names share prefix and numeric suffix length.
DECLARE @oldFile nvarchar(260),@newFile nvarchar(260);
SELECT @oldFile=MIN(FileName),@newFile=MAX(FileName) FROM #XeBlocks;
IF @oldFile IS NULL OR @oldFile=@newFile THROW 52051,'Cross-file evidence requires at least two XEL files.',1;
SELECT @InitialFile=@oldFile,@InitialOffset=MIN(FileOffset) FROM #XeBlocks WHERE FileName=@oldFile;
IF NOT EXISTS(SELECT 1 FROM #XeBlocks WHERE FileName=@oldFile AND FileOffset>@InitialOffset) THROW 52052,'Earlier file has no next block.',1;
-- Freeze baseline and reuse the reader against the actual cursor (no persistent checkpoint).
SELECT FileName,FileOffset,EventName,EventTimestampUTC,EventData INTO #Baseline FROM #XeStage;
TRUNCATE TABLE #XeStage;
:r importer/01-xel-reader.sql
IF EXISTS(SELECT 1 FROM #XeStage WHERE FileName COLLATE Latin1_General_100_BIN2=@InitialFile COLLATE Latin1_General_100_BIN2 AND FileOffset<=@InitialOffset)
 OR NOT EXISTS(SELECT 1 FROM #XeStage WHERE FileName COLLATE Latin1_General_100_BIN2=@InitialFile COLLATE Latin1_General_100_BIN2 AND FileOffset>@InitialOffset)
 THROW 52053,'Exclusive cursor semantics failed.',1;
-- Exact per-block multiplicity on the earlier file; active later file may grow.
IF EXISTS(
 SELECT FileOffset,COUNT_BIG(*) n,SUM(CONVERT(bigint,DATALENGTH(EventData))) bytes FROM #Baseline WHERE FileName COLLATE Latin1_General_100_BIN2=@InitialFile COLLATE Latin1_General_100_BIN2 AND FileOffset>@InitialOffset GROUP BY FileOffset
 EXCEPT
 SELECT FileOffset,COUNT_BIG(*),SUM(CONVERT(bigint,DATALENGTH(EventData))) FROM #XeStage WHERE FileName COLLATE Latin1_General_100_BIN2=@InitialFile COLLATE Latin1_General_100_BIN2 GROUP BY FileOffset
) THROW 52054,'Earlier file resume lost block evidence.',1;
SELECT 'CP05_EXCLUSIVE_OFFSET PASS' TestName,@InitialFile InitialFile,@InitialOffset InitialOffset,MIN(FileOffset) NextOffset FROM #XeStage WHERE FileName COLLATE Latin1_General_100_BIN2=@InitialFile COLLATE Latin1_General_100_BIN2;
IF NOT EXISTS(SELECT 1 FROM #XeStage WHERE FileName COLLATE Latin1_General_100_BIN2=@newFile COLLATE Latin1_General_100_BIN2) THROW 52055,'Later file not returned.',1;
SELECT 'CP06_CROSS_FILE_RESUME PASS' TestName,COUNT_BIG(*) ResumedEvents,COUNT(DISTINCT FileName) Files FROM #XeStage;
IF EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g) THROW 52056,'Unexpected durable checkpoint.',1;
SELECT 'LIVE_CURSOR_READ_ONLY PASS' TestName;
GO
