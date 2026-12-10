-- Phase 04.1 LAB component, no persistent DDL or DML.
-- Contract: caller creates #XeStage with schema in 00-stage.sql.
-- Caller supplies @XelPath, @InitialFile, @InitialOffset.
-- Include within same SQLCMD batch; do not add GO.
IF OBJECT_ID('tempdb..#XeStage') IS NULL THROW 51900,'Caller staging table required.',1;
IF @XelPath IS NULL OR LEN(@XelPath)=0 THROW 51901,'XEL path required.',1;
IF (@InitialFile IS NULL AND @InitialOffset IS NOT NULL)
 OR (@InitialFile IS NOT NULL AND (@InitialOffset IS NULL OR @InitialOffset<0 OR LEN(@InitialFile)=0))
 THROW 51902,'Initial file and offset must be supplied together.',1;
IF EXISTS(SELECT 1 FROM #XeStage) THROW 51903,'Staging must be empty.',1;
-- Materialize all rows first. No WHERE, TOP, DISTINCT or timestamp predicate on TVF.
-- A single insert statement preserves multiplicity. Fail on truncation or invalid required data.
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData)
SELECT file_name,file_offset,object_name,timestamp_utc,event_data
FROM sys.fn_xe_file_target_read_file(@XelPath,NULL,@InitialFile,@InitialOffset);
