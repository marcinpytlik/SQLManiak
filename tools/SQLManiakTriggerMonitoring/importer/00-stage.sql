-- Caller-owned local temp tables. No GO. No persistent object creation.
CREATE TABLE #XeStage
(
 StageId bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
 FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL CHECK(LEN(FileName)>0),
 FileOffset bigint NOT NULL CHECK(FileOffset>=0),
 EventName nvarchar(256) NOT NULL CHECK(LEN(EventName)>0),
 EventTimestampUTC datetime2(7) NOT NULL,
 EventData nvarchar(max) NOT NULL CHECK(DATALENGTH(EventData)>0)
);
CREATE INDEX IX_XeStage_Block ON #XeStage(FileName,FileOffset,StageId);
-- StageId is a local surrogate, never a persisted XE identity or event order.
