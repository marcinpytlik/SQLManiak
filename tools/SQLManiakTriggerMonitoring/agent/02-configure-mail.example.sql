-- Run manually on dedicated LAB, after configuring an approved SMTP relay/profile.
-- Replace placeholders locally; never commit credentials or personal addresses.
USE SQLManiakTriggerMonitoring;
GO
DECLARE @profile sysname=N'REPLACE_WITH_EXISTING_PROFILE',@recipients varchar(2000)='REPLACE_WITH_APPROVED_RECIPIENT';
IF DB_ID(N'TriggerMonitoringLab') IS NULL OR @profile=N'REPLACE_WITH_EXISTING_PROFILE' OR @recipients='REPLACE_WITH_APPROVED_RECIPIENT' THROW 53450,'Explicit LAB profile and recipient required.',1;
IF NOT EXISTS(SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name=@profile) THROW 53451,'Database Mail profile not found.',1;
IF EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE ConfigurationId=1)
 UPDATE monitoring.MailConfiguration SET ProfileName=@profile,Recipients=@recipients,IsEnabled=0 WHERE ConfigurationId=1;
ELSE INSERT monitoring.MailConfiguration(ConfigurationId,ProfileName,Recipients,IsEnabled) VALUES(1,@profile,@recipients,0);
-- Review queued alerts before enabling dispatch. Enable only when ready.
SELECT ConfigurationId,ProfileName,IsEnabled FROM monitoring.MailConfiguration;
GO
