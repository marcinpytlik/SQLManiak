USE msdb;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR NOT EXISTS(SELECT 1 FROM SQLManiakTriggerMonitoring.monitoring.SchemaVersion WHERE MigrationVersion=13) THROW 53440,'Dedicated LAB schema 0013 required.',1;
IF EXISTS(SELECT 1 FROM dbo.sysjobs WHERE name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail')) THROW 53441,'Job already exists; inspect instead of overwrite.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @job uniqueidentifier,@owner sysname;
 SELECT @owner=name FROM master.sys.server_principals WHERE sid=0x01;
 EXEC dbo.sp_add_job @job_name=N'SQLManiakTriggerMonitoring-Poll',@enabled=0,@description=N'LAB: SQLManiak trigger polling',@owner_login_name=@owner,@job_id=@job OUTPUT;
 EXEC dbo.sp_add_jobstep @job_id=@job,@step_name=N'Poll local triggers',@subsystem=N'TSQL',@database_name=N'SQLManiakTriggerMonitoring',@command=N'EXEC monitoring.PollAllTriggers;',@retry_attempts=0;
 EXEC dbo.sp_add_jobschedule @job_id=@job,@name=N'SQLManiakTriggerMonitoring-Poll-Minute',@enabled=1,@freq_type=4,@freq_interval=1,@freq_subday_type=4,@freq_subday_interval=1,@active_start_time=0;
 EXEC dbo.sp_add_jobserver @job_id=@job;
 -- sp_add_job treats a non-NULL input job_id as an MSX insertion.
 SET @job=NULL;
 EXEC dbo.sp_add_job @job_name=N'SQLManiakTriggerMonitoring-Mail',@enabled=0,@description=N'LAB: SQLManiak outbox dispatch',@owner_login_name=@owner,@job_id=@job OUTPUT;
 EXEC dbo.sp_add_jobstep @job_id=@job,@step_name=N'Reconcile and dispatch',@subsystem=N'TSQL',@database_name=N'SQLManiakTriggerMonitoring',@command=N'EXEC monitoring.ReconcileMailStatus; EXEC monitoring.DispatchAlerts;',@retry_attempts=0;
 EXEC dbo.sp_add_jobschedule @job_id=@job,@name=N'SQLManiakTriggerMonitoring-Mail-Minute',@enabled=1,@freq_type=4,@freq_interval=1,@freq_subday_type=4,@freq_subday_interval=1,@active_start_time=0;
 EXEC dbo.sp_add_jobserver @job_id=@job;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT j.name,j.enabled,s.freq_subday_interval FROM dbo.sysjobs j JOIN dbo.sysjobschedules js ON js.job_id=j.job_id JOIN dbo.sysschedules s ON s.schedule_id=js.schedule_id WHERE j.name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail');
GO
