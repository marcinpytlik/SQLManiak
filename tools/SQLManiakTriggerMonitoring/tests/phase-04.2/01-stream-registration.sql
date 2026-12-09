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
DECLARE @s bigint,@g uniqueidentifier,@again uniqueidentifier,@path nvarchar(260),@file nvarchar(260),@offset bigint,@block bigint,@rv binary(8),@err int=0;
SELECT @s=SourceId FROM monitoring.Source WHERE SourceName=N'Phase03Lab' AND IsEnabled=1;
IF @s IS NULL THROW 52030,'Phase03Lab source missing.',1;
EXEC monitoring.RegisterXeStream @s,N'TriggerMonitoringLabXE',N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',@g OUTPUT;
EXEC monitoring.RegisterXeStream @s,N'TriggerMonitoringLabXE',N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',@again OUTPUT;
IF @g IS NULL OR @again IS NULL OR @g<>@again THROW 52031,'Stream identity changed.',1;
SELECT 'CP02_STREAM_REGISTRATION PASS' TestName,@s SourceId,@g StreamGeneration;
SELECT 'CP03_STREAM_PERSISTENCE PASS' TestName;
EXEC monitoring.ResolveXeCursor @s,@g,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
IF @path IS NULL OR @file IS NOT NULL OR @offset IS NOT NULL OR @block IS NOT NULL OR @rv IS NOT NULL THROW 52032,'Expected empty LAB cursor.',1;
SELECT 'CP01_BOOTSTRAP_CURSOR PASS' TestName,@path XelPath;
BEGIN TRY
 EXEC monitoring.RegisterXeStream @s,N'TriggerMonitoringLabXE',N'/lab/other*.xel',@again OUTPUT;
END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
IF @err<>52014 THROW 52033,'Changed configuration accepted.',1;
SELECT 'STREAM_CONFIGURATION_CHANGE_REJECTED PASS' TestName,@err ErrorNumber;
GO
