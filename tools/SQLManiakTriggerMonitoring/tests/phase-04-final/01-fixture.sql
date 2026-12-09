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
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>11 THROW 53200,'Dedicated version 0011 LAB required.',1;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE InstanceName=N'SyntheticOnly' AND SourceName LIKE N'BlockWriterLab-%') OR OBJECT_ID(N'tempdb.dbo.TriggerFinalBarrier') IS NOT NULL THROW 53202,'Retained test fixture/barrier; inspect before retry.',1;
IF NOT EXISTS(SELECT 1 FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab' AND x.ClosedUTC IS NULL) OR EXISTS(SELECT 1 FROM monitoring.Source s JOIN monitoring.XeCheckpoint c ON c.SourceId=s.SourceId WHERE s.SourceName=N'Phase03Lab') THROW 53203,'Unexpected main LAB source.',1;
CREATE TABLE tempdb.dbo.TriggerFinalBarrier(SessionId int NOT NULL PRIMARY KEY);
DECLARE @s bigint,@g uniqueidentifier;
INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'BlockWriterLab-Lifecycle-CrossFile-Final',N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
EXEC monitoring.RegisterXeStream @s,N'FinalSynthetic',N'/lab/final-*.xel',@g OUTPUT;
:r importer/00-stage.sql
DECLARE @fileA nvarchar(260)=N'/lab/final-a_0_1.xel',@fileB nvarchar(260)=N'/lab/final-b_0_2.xel',@utc datetime2(7)='2026-01-01T00:00:00',@payload nvarchar(max)=N'<event>'+REPLICATE(CONVERT(nvarchar(max),N'X'),1024)+N'</event>';
CREATE TABLE #XeFileOrder(FileOrdinal int NOT NULL PRIMARY KEY,FileName nvarchar(260) COLLATE Latin1_General_100_BIN2 NOT NULL UNIQUE);
INSERT #XeFileOrder VALUES(1,@fileA),(2,@fileB);
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@fileA,4096,N'probe',@utc,N'<event/>');
DECLARE @i int=1,@j int;
WHILE @i<=10
BEGIN
 SET @j=1;
 WHILE @j<=100
 BEGIN
  INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@fileB,CONVERT(bigint,@i)*4096,N'probe',@utc,@payload);
  SET @j+=1;
 END;
 SET @i+=1;
END;
EXEC monitoring.RegisterXeBlockPlan @s,@g;
IF (SELECT COUNT(*) FROM monitoring.XeBlockPlan WHERE SourceId=@s AND StreamGeneration=@g)<>11 THROW 53204,'Plan count mismatch.',1;
SELECT 'FINAL_FIXTURE_READY PASS' TestName,@s SourceId,@g StreamGeneration;
GO
