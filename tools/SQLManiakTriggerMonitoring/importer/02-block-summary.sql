-- Group only materialized rows, not the TVF. No ordering claim across files.
SELECT FileName,FileOffset,COUNT_BIG(*) EventCount,
 SUM(CONVERT(bigint,DATALENGTH(EventData))) PayloadBytes,
 MIN(EventTimestampUTC) MinEventUTC,MAX(EventTimestampUTC) MaxEventUTC
INTO #XeBlocks
FROM #XeStage GROUP BY FileName,FileOffset;
CREATE UNIQUE CLUSTERED INDEX CX_XeBlocks ON #XeBlocks(FileName,FileOffset);
-- This describes returned blocks, not proof of completeness of an actively written block.
