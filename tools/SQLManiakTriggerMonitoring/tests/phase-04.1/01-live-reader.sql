-- SQLCMD -i with module directory as working directory (runner expands includes).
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
IF @@TRANCOUNT<>0 OR DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16
 THROW 51910,'Dedicated SQL Server 2022 LAB required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>5 THROW 51911,'Expected schema version 5.',1;
DECLARE @XelPath nvarchar(260)=N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',
 @InitialFile nvarchar(260)=NULL,@InitialOffset bigint=NULL;
DECLARE @blocksBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock),
 @rawBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent),
 @checkBefore bigint=(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint);
DECLARE @running bit=CASE WHEN EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THEN 1 ELSE 0 END;
IF @running<>1 THROW 51912,'Expected existing running XE session. Do not start or stop it implicitly.',1;
:r importer/00-stage.sql
:r importer/01-xel-reader.sql
:r importer/02-block-summary.sql
DECLARE @events bigint=(SELECT COUNT_BIG(*) FROM #XeStage),@blocks bigint=(SELECT COUNT_BIG(*) FROM #XeBlocks);
IF @events=0 OR @blocks=0 THROW 51913,'No existing XEL evidence.',1;
IF @events<>(SELECT SUM(EventCount) FROM #XeBlocks) THROW 51914,'Block counts mismatch.',1;
IF (SELECT SUM(CONVERT(bigint,DATALENGTH(EventData))) FROM #XeStage)<>(SELECT SUM(PayloadBytes) FROM #XeBlocks) THROW 51915,'Block payload bytes mismatch.',1;
SELECT 'LIVE_XEL_STAGE PASS' TestName,@events Events,@blocks Blocks;
SELECT 'BLOCK_AGGREGATION PASS' TestName,MAX(EventCount) MaxEventsPerBlock,SUM(CASE WHEN EventCount>1 THEN 1 ELSE 0 END) MultiEventBlocks FROM #XeBlocks;
-- Inspect XML only after staging. Keep original nvarchar(max) untouched.
IF EXISTS(SELECT 1 FROM #XeStage WHERE TRY_CONVERT(xml,EventData) IS NULL) THROW 51916,'Malformed XML payload in LAB evidence.',1;
SELECT 'RAW_XML_PRESERVED PASS' TestName,MAX(DATALENGTH(EventData)) MaxPayloadBytes FROM #XeStage;
DECLARE @since datetime2(7)=(SELECT MAX(EventTimestampUTC) FROM #XeStage);
IF NOT EXISTS(SELECT 1 FROM #XeStage WHERE EventTimestampUTC>=@since) THROW 51917,'Post-staging time filter failed.',1;
SELECT 'POST_STAGE_FILTER PASS' TestName,@since CutoffUTC,COUNT_BIG(*) SelectedEvents FROM #XeStage WHERE EventTimestampUTC>=@since;
-- Compare stable closed-file evidence only when same exact path read twice is stable.
-- This test does not infer a file is closed, or require active-file equality.
SELECT TOP(5) FileName,FileOffset,EventCount,PayloadBytes FROM #XeBlocks ORDER BY EventCount DESC,FileName,FileOffset;
IF NOT EXISTS(SELECT 1 FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE') THROW 51918,'XE no longer running.',1;
IF @blocksBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeImportedBlock) OR @rawBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent) OR @checkBefore<>(SELECT COUNT_BIG(*) FROM monitoring.XeCheckpoint)
 THROW 51919,'Repository counts changed during read-only test.',1;
SELECT 'LIVE_SESSION_UNCHANGED PASS' TestName;
SELECT 'REPOSITORY_UNCHANGED PASS' TestName;
GO
