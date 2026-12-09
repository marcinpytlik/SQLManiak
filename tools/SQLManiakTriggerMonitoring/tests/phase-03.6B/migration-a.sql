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
SET LOCK_TIMEOUT 60000;
SET XACT_ABORT ON;
SET CONTEXT_INFO 0xA1;
BEGIN TRANSACTION;
DECLARE @rc int;
EXEC @rc=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
IF @rc<0 THROW 51805,'Cannot acquire migration lock.',1;
-- Publish readiness only after successful acquisition/write.
INSERT tempdb.dbo.Phase036BSignal(SignalName,SessionId) VALUES('READY',@@SPID);
RAISERROR('A_WRITE_READY',0,1) WITH NOWAIT;
DECLARE @deadline datetime2(7)=DATEADD(second,120,SYSUTCDATETIME());
WHILE NOT EXISTS(SELECT 1 FROM tempdb.dbo.Phase036BRelease WITH (READUNCOMMITTED) WHERE SignalName='RELEASE')
BEGIN
 IF SYSUTCDATETIME()>@deadline THROW 51803,'Observer did not release writer A.',1;
 WAITFOR DELAY '00:00:00.200';
END;
COMMIT;
SELECT 'A_COMMIT PASS';
GO
