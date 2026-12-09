USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET ANSI_WARNINGS ON;
SET XACT_ABORT OFF;
:r importer/00-stage.sql
DECLARE @XelPath nvarchar(260)=N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',@InitialFile nvarchar(260)=NULL,@InitialOffset bigint=4096,@caught int=0;
BEGIN TRY
:r importer/01-xel-reader.sql
END TRY
BEGIN CATCH
 SET @caught=ERROR_NUMBER();
END CATCH;
IF @caught<>51902 OR EXISTS(SELECT 1 FROM #XeStage) THROW 51923,'Invalid cursor not rejected.',1;
SELECT 'INVALID_CURSOR_REJECTED PASS' TestName,@caught ErrorNumber;
SET @InitialOffset=NULL; SET @XelPath=NULL; SET @caught=0;
BEGIN TRY
:r importer/01-xel-reader.sql
END TRY
BEGIN CATCH
 SET @caught=ERROR_NUMBER();
END CATCH;
IF @caught<>51901 OR EXISTS(SELECT 1 FROM #XeStage) THROW 51924,'Invalid path not rejected.',1;
SELECT 'INVALID_PATH_REJECTED PASS' TestName,@caught ErrorNumber;
GO
