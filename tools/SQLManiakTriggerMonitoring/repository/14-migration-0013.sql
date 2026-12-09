-- Phase 06: LAB scheduling and atomic mail enqueue.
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
IF @@TRANCOUNT<>0 THROW 53400,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 53401,'SQL Server 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 53402,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 53403,'Migration lock unavailable.',1;
 DECLARE @expected table(V int PRIMARY KEY,N nvarchar(200));
 INSERT @expected VALUES(1,N'Repository foundation'),(2,N'Monitoring configuration and object identity'),(3,N'XE blocks raw events and checkpoints'),(4,N'Trigger observations state and incidents'),(5,N'Alert outbox and monitoring health'),(6,N'XE stream identity and cursor resolution'),(7,N'Transactional XE block writer'),(8,N'XE block replay and idempotency'),(9,N'Explicit XE stream generation transition'),(10,N'XE stream gap integration'),(11,N'Ordered XE block plan'),(12,N'Trigger polling state machine');
 IF EXISTS(SELECT V,N FROM @expected EXCEPT SELECT MigrationVersion,MigrationName FROM monitoring.SchemaVersion)
 OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2,3,4,5,6,7,8,9,10,11,12,13)) THROW 53404,'Unexpected migration history.',1;
 IF OBJECT_ID(N'monitoring.PollTrigger',N'P') IS NULL THROW 53405,'Required schema missing.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=13)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=13 AND MigrationName=N'Agent and mail dispatch') OR OBJECT_ID(N'monitoring.MailConfiguration',N'U') IS NULL OR OBJECT_ID(N'monitoring.PollAllTriggers',N'P') IS NULL OR OBJECT_ID(N'monitoring.DispatchAlerts',N'P') IS NULL OR OBJECT_ID(N'monitoring.ReconcileMailStatus',N'P') IS NULL THROW 53406,'Migration 0013 drift.',1;
 END
 ELSE
 BEGIN
  IF OBJECT_ID(N'monitoring.MailConfiguration') IS NOT NULL OR OBJECT_ID(N'monitoring.PollAllTriggers') IS NOT NULL OR OBJECT_ID(N'monitoring.DispatchAlerts') IS NOT NULL OR OBJECT_ID(N'monitoring.ReconcileMailStatus') IS NOT NULL THROW 53407,'Conflicting objects.',1;
  EXEC(N'CREATE TABLE monitoring.MailConfiguration
(
 ConfigurationId int NOT NULL PRIMARY KEY CHECK(ConfigurationId=1),
 ProfileName sysname NOT NULL CHECK(LEN(ProfileName)>0),
 Recipients varchar(2000) NOT NULL CHECK(LEN(Recipients)>0),
 IsEnabled bit NOT NULL DEFAULT 0
);');
  EXEC(N'CREATE PROCEDURE monitoring.PollAllTriggers
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53410,''Independent connection required.'',1;
 SET IMPLICIT_TRANSACTIONS OFF;
 DECLARE @id bigint,@source bigint,@failed int=0;
 DECLARE c CURSOR LOCAL STATIC READ_ONLY FOR
 SELECT m.TriggerId,m.SourceId FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
 WHERE m.IsEnabled=1 AND s.IsEnabled=1 AND s.InstanceName=CONVERT(sysname,SERVERPROPERTY(''ServerName'')) AND m.DatabaseName=N''TriggerMonitoringLab'' ORDER BY m.TriggerId;
 OPEN c;
 FETCH NEXT FROM c INTO @id,@source;
 WHILE @@FETCH_STATUS=0
 BEGIN
  BEGIN TRY
   EXEC monitoring.PollTrigger @id;
  END TRY
  BEGIN CATCH
   IF @@TRANCOUNT>0 ROLLBACK;
   INSERT monitoring.MonitoringError(SourceId,TriggerId,Stage,ErrorNumber,ErrorMessage) VALUES(@source,@id,''POLL'',ERROR_NUMBER(),LEFT(ERROR_MESSAGE(),2048));
   SET @failed+=1;
  END CATCH;
  FETCH NEXT FROM c INTO @id,@source;
 END;
 CLOSE c; DEALLOCATE c;
 IF @failed>0 THROW 53411,''One or more trigger polls failed; see MonitoringError.'',1;
END;');
  EXEC(N'CREATE PROCEDURE monitoring.DispatchAlerts
 @MaxAlerts int=20
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53420,''Independent connection required.'',1;
 SET IMPLICIT_TRANSACTIONS OFF;
 SET XACT_ABORT ON;
 SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
 SET ANSI_NULLS ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 IF DB_ID(N''TriggerMonitoringLab'') IS NULL OR TRY_CONVERT(int,SERVERPROPERTY(''ProductMajorVersion''))<>16 THROW 53421,''SQL 2022 LAB required.'',1;
 IF @MaxAlerts IS NULL OR @MaxAlerts NOT BETWEEN 1 AND 100 THROW 53422,''Invalid batch size.'',1;
 DECLARE @profile sysname,@recipients varchar(2000),@id bigint,@mail int,@rc int,@lock int,@attempt int,@n int=0,@subject nvarchar(255),@body nvarchar(max),@error nvarchar(2048),@now datetime2(7);
 WHILE @n<@MaxAlerts
 BEGIN
  SET @id=NULL;SET @mail=NULL;SET @profile=NULL;
  BEGIN TRY
   BEGIN TRANSACTION;
   EXEC @lock=sys.sp_getapplock @Resource=N''SQLManiakTriggerMonitoring:dispatch'',@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=10000;
   IF @lock<0 THROW 53423,''Dispatch lock unavailable.'',1;
   SELECT @profile=ProfileName,@recipients=Recipients FROM monitoring.MailConfiguration WITH(UPDLOCK,HOLDLOCK) WHERE ConfigurationId=1 AND IsEnabled=1;
   IF @profile IS NULL
   BEGIN
    COMMIT; SELECT ''DISPATCH_DISABLED'' DispatchResult; RETURN;
   END;
   SELECT TOP(1) @id=o.AlertId,@subject=a.Subject,@body=a.Body,@attempt=o.AttemptCount FROM monitoring.AlertOutbox o WITH(UPDLOCK) JOIN monitoring.AlertHistory a ON a.AlertId=o.AlertId
   WHERE o.DispatchStatus IN(''PENDING'',''RETRY'') AND o.NextAttemptUTC<=SYSUTCDATETIME() ORDER BY o.AlertId;
   IF @id IS NULL BEGIN COMMIT; BREAK; END;
   SET @subject=LEFT(CONCAT(N''[STM #'',@id,N''] '',@subject),255);
   -- sp_send_dbmail joins the caller transaction: msdb enqueue and outbox commit together.
   EXEC @rc=msdb.dbo.sp_send_dbmail @profile_name=@profile,@recipients=@recipients,@subject=@subject,@body=@body,@body_format=''TEXT'',@mailitem_id=@mail OUTPUT;
   IF @rc<>0 OR @mail IS NULL OR @mail<=0 OR @@TRANCOUNT<>1 OR XACT_STATE()<>1 THROW 53424,''Database Mail enqueue not established.'',1;
   SET @now=SYSUTCDATETIME();
   UPDATE monitoring.AlertOutbox SET DispatchStatus=''ENQUEUED'',AttemptCount=AttemptCount+1,NextAttemptUTC=NULL,MailItemId=@mail,EnqueuedUTC=@now,UpdatedUTC=@now,LastError=NULL WHERE AlertId=@id AND DispatchStatus IN(''PENDING'',''RETRY'');
   IF @@ROWCOUNT<>1 THROW 53425,''Outbox state changed.'',1;
   COMMIT;
   SELECT @id AlertId,@mail MailItemId,''ENQUEUED'' DispatchResult;
   SET @n+=1;
  END TRY
  BEGIN CATCH
   SET @error=LEFT(ERROR_MESSAGE(),2048);
   IF @@TRANCOUNT>0 ROLLBACK;
   -- Conservative: do not automatically resend if call/commit outcome is uncertain.
   IF @id IS NOT NULL
    UPDATE monitoring.AlertOutbox SET DispatchStatus=''AMBIGUOUS'',AttemptCount=AttemptCount+1,NextAttemptUTC=NULL,LastError=@error,UpdatedUTC=SYSUTCDATETIME()
    WHERE AlertId=@id AND DispatchStatus IN(''PENDING'',''RETRY'') AND AttemptCount=@attempt;
   THROW;
  END CATCH;
 END;
END;');
  EXEC(N'CREATE PROCEDURE monitoring.ReconcileMailStatus
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT<>0 THROW 53430,''Independent connection required.'',1;
 SET IMPLICIT_TRANSACTIONS OFF;
 UPDATE o SET DispatchStatus=CASE m.sent_status WHEN ''sent'' THEN ''MAIL_SENT'' ELSE ''MAIL_FAILED'' END,UpdatedUTC=SYSUTCDATETIME(),
 LastError=CASE WHEN m.sent_status=''failed'' THEN N''Database Mail reported failure; inspect msdb.dbo.sysmail_event_log.'' END
 FROM monitoring.AlertOutbox o JOIN msdb.dbo.sysmail_allitems m ON m.mailitem_id=o.MailItemId
 WHERE o.DispatchStatus=''ENQUEUED'' AND m.sent_status IN(''sent'',''failed'');
 -- Missing msdb row is not evidence that no mail was sent.
 UPDATE o SET DispatchStatus=''AMBIGUOUS'',LastError=N''Mail item absent from msdb; manual reconciliation required.'',UpdatedUTC=SYSUTCDATETIME()
 FROM monitoring.AlertOutbox o WHERE o.DispatchStatus=''ENQUEUED'' AND NOT EXISTS(SELECT 1 FROM msdb.dbo.sysmail_allitems m WHERE m.mailitem_id=o.MailItemId);
END;');
  INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(13,N'Agent and mail dispatch');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT MigrationVersion,MigrationName,AppliedUTC,AppliedBy FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
