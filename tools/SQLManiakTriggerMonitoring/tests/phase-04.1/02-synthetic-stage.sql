USE SQLManiakTriggerMonitoring;
GO
SET ANSI_WARNINGS ON;
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
:r importer/00-stage.sql
DECLARE @payload nvarchar(max)=N'<event name="synthetic"><data>'+REPLICATE(CONVERT(nvarchar(max),N'X'),12000)+N'</data></event>',
 @utc datetime2(7)=SYSUTCDATETIME(),@n int=0;
WHILE @n<61
BEGIN
 INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(N'/lab/a.xel',4096,N'synthetic',@utc,@payload);
 SET @n+=1;
END;
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES
(N'/lab/a.xel',8192,N'synthetic',@utc,@payload),
(N'/lab/b.xel',4096,N'synthetic',@utc,@payload);
:r importer/02-block-summary.sql
IF (SELECT COUNT_BIG(*) FROM #XeStage)<>63 OR (SELECT COUNT_BIG(*) FROM #XeBlocks)<>3
 OR NOT EXISTS(SELECT 1 FROM #XeBlocks WHERE FileName=N'/lab/a.xel' AND FileOffset=4096 AND EventCount=61 AND PayloadBytes=61*CONVERT(bigint,DATALENGTH(@payload)))
 THROW 51920,'Synthetic multiplicity or block separation failed.',1;
IF EXISTS(SELECT 1 FROM #XeStage WHERE DATALENGTH(EventData)<>DATALENGTH(@payload) OR CONVERT(varbinary(max),EventData)<>CONVERT(varbinary(max),@payload))
 THROW 51921,'Payload changed.',1;
SELECT 'MULTIPLICITY_AND_LONG_PAYLOAD PASS' TestName,COUNT_BIG(*) Events,MAX(DATALENGTH(EventData)) PayloadBytes FROM #XeStage;
SELECT 'FILE_OFFSET_NAMESPACE PASS' TestName,COUNT_BIG(*) Blocks FROM #XeBlocks;
-- Select blocks first, never TOP events. Largest block has 61 events, budget 1 block.
DECLARE @blockBudget int=1;
SELECT TOP(@blockBudget) FileName,FileOffset INTO #Chosen FROM #XeBlocks ORDER BY EventCount DESC,FileName,FileOffset;
IF (SELECT COUNT_BIG(*) FROM #XeStage s JOIN #Chosen c ON c.FileName=s.FileName AND c.FileOffset=s.FileOffset)<>61
 THROW 51922,'Block selection split events.',1;
SELECT 'WHOLE_BLOCK_SELECTION PASS' TestName;
GO
