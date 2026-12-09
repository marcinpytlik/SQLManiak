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
DECLARE @s bigint,@g uniqueidentifier;
SELECT @s=s.SourceId,@g=x.StreamGeneration FROM monitoring.Source s JOIN monitoring.XeStream x ON x.SourceId=s.SourceId AND x.ClosedUTC IS NULL WHERE s.SourceName=N'BlockWriterLab-Lifecycle-CrossFile-Final' AND s.InstanceName=N'SyntheticOnly';
IF @s IS NULL OR @g IS NULL THROW 53201,'Final fixture missing.',1;
:r importer/00-stage.sql
DECLARE @fileA nvarchar(260)=N'/lab/final-a_0_1.xel',@fileB nvarchar(260)=N'/lab/final-b_0_2.xel',@utc datetime2(7)='2026-01-01T00:00:00',@payload nvarchar(max)=N'<event>'+REPLICATE(CONVERT(nvarchar(max),N'X'),1024)+N'</event>';
DECLARE @id bigint,@rv binary(8),@status varchar(20),@cur bigint,@deadline datetime2(7)=DATEADD(second,60,SYSUTCDATETIME());
INSERT #XeStage(FileName,FileOffset,EventName,EventTimestampUTC,EventData) VALUES(@fileA,4096,N'probe',@utc,N'<event/>');
-- Two independent connections rendezvous with the same bootstrap cursor.
INSERT tempdb.dbo.TriggerFinalBarrier(SessionId) VALUES(@@SPID);
WHILE (SELECT COUNT(*) FROM tempdb.dbo.TriggerFinalBarrier)<2
BEGIN
 IF SYSUTCDATETIME()>=@deadline THROW 53205,'Second worker did not reach barrier.',1;
 WAITFOR DELAY '00:00:00.100';
END;
EXEC monitoring.ImportXeBlock @s,@g,@fileA,4096,1,NULL,NULL,@id OUTPUT,@rv OUTPUT,@status OUTPUT,@cur OUTPUT;
IF ISNULL(@status,'') NOT IN('IMPORTED','ALREADY_IMPORTED') OR @id IS NULL OR @rv IS NULL OR ISNULL(@cur,-1)<>@id THROW 53206,'Unexpected worker outcome.',1;
SELECT CONCAT('FINAL_RACE|',@@SPID,'|',@status,'|',@id,'|',CONVERT(varchar(18),@rv,1));
GO
