# LAB Demonstration — od DISABLE do e-maila

Scenariusz na **świeżo skonfigurowanym LAB** po Installation Guide, z jednym aktywnym triggerem Orders i pustą kolejką. Nie używa historycznych identyfikatorów 9/8/13 ani runnera Phase 07–08. Nie uruchamiać na istniejącym środowisku z historią bez osobnego przeglądu. Joby i mail mają pozostać wyłączone. Poniższy uproszczony runbook nie był wykonany jako nowy całościowy test; referencją jest zaakceptowany Phase 06.

## 1. Stan początkowy
```sql
USE SQLManiakTriggerMonitoring;
IF EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE DispatchStatus IN('PENDING','RETRY')) THROW 53700,'Fresh queue required.',1;
IF EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE IsEnabled=1) THROW 53701,'Disable dispatch first.',1;
IF EXISTS(SELECT 1 FROM msdb.dbo.sysjobs WHERE name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail') AND enabled=1) THROW 53702,'Disable jobs first.',1;
IF (SELECT COUNT(*) FROM monitoring.MonitoredTrigger WHERE IsEnabled=1)<>1 THROW 53703,'One active LAB registration required.',1;
DECLARE @id bigint=(SELECT TriggerId FROM monitoring.MonitoredTrigger WHERE DatabaseName=N'TriggerMonitoringLab' AND SchemaName=N'dbo' AND TableName=N'Orders' AND TriggerName=N'trg_Orders' AND IsEnabled=1);
IF @id IS NULL THROW 53704,'Fixture missing.',1;
EXEC(N'USE TriggerMonitoringLab; ENABLE TRIGGER dbo.trg_Orders ON dbo.Orders;');
EXEC monitoring.PollTrigger @id;
IF EXISTS(SELECT 1 FROM monitoring.AlertOutbox WHERE DispatchStatus IN('PENDING','RETRY')) THROW 53705,'Unexpected recovery alert; inspect.',1;
EXEC(N'USE TriggerMonitoringLab; DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;');
EXEC monitoring.PollTrigger @id;
SELECT * FROM monitoring.TriggerIncident WHERE TriggerId=@id AND ClosedUTC IS NULL;
```
Oczekuj DISABLED, UNCERTAIN, brak ostrzeżenia progowego.

## 2. Próg 60 minut (symulacja)
Wykonaj tylko na dedykowanej demonstracji; nigdy nie modyfikuj historii produkcyjnej. Alternatywnie poczekaj rzeczywiste 60 minut z działającym pollingiem.
```sql
DECLARE @id bigint=(SELECT TriggerId FROM monitoring.MonitoredTrigger WHERE DatabaseName=N'TriggerMonitoringLab' AND SchemaName=N'dbo' AND TableName=N'Orders' AND TriggerName=N'trg_Orders' AND IsEnabled=1);
DECLARE @incident bigint,@obs bigint,@time datetime2(7)=DATEADD(minute,-61,SYSUTCDATETIME());
SELECT @incident=IncidentId,@obs=OpenedObservationId FROM monitoring.TriggerIncident WHERE TriggerId=@id AND ClosedUTC IS NULL;
IF @incident IS NULL OR EXISTS(SELECT 1 FROM monitoring.AlertHistory WHERE IncidentId=@incident) THROW 53706,'Unexpected incident.',1;
BEGIN TRANSACTION;
UPDATE monitoring.TriggerObservation SET ObservedUTC=@time WHERE ObservationId=@obs;
UPDATE monitoring.TriggerIncident SET FirstObservedDisabledUTC=@time WHERE IncidentId=@incident;
COMMIT;
EXEC msdb.dbo.sp_start_job @job_name=N'SQLManiakTriggerMonitoring-Poll';
```
Sprawdź zakończenie w Job History (Success), następnie:
```sql
SELECT a.AlertId,a.AlertType,a.Subject,o.DispatchStatus,o.AttemptCount FROM monitoring.AlertHistory a JOIN monitoring.AlertOutbox o ON o.AlertId=a.AlertId WHERE o.DispatchStatus IN('PENDING','RETRY');
```
Dokładnie jeden oczekujący CONTINUITY_UNCERTAIN. Ponowny Poll nie powinien tworzyć kolejnego alertu.

## 3. Wysyłka do Mailpit
Weryfikacja adresata, profilu i kolejki przed opt-in:
```sql
IF NOT EXISTS(SELECT 1 FROM monitoring.MailConfiguration WHERE ConfigurationId=1 AND ProfileName=N'SQLManiakTriggerMail' AND Recipients='dba@example.test' AND IsEnabled=0) THROW 53707,'Expected LAB mail configuration.',1;
IF (SELECT COUNT(*) FROM monitoring.AlertOutbox WHERE DispatchStatus IN('PENDING','RETRY'))<>1 OR NOT EXISTS(
 SELECT 1 FROM monitoring.AlertOutbox o JOIN monitoring.AlertHistory a ON a.AlertId=o.AlertId JOIN monitoring.MonitoredTrigger t ON t.TriggerId=a.TriggerId
 WHERE o.DispatchStatus='PENDING' AND o.AttemptCount=0 AND a.AlertType='CONTINUITY_UNCERTAIN' AND t.DatabaseName=N'TriggerMonitoringLab' AND t.TableName=N'Orders' AND t.TriggerName=N'trg_Orders') THROW 53708,'Unexpected queue.',1;
BEGIN TRY
 UPDATE monitoring.MailConfiguration SET IsEnabled=1 WHERE ConfigurationId=1;
 EXEC monitoring.DispatchAlerts @MaxAlerts=1;
 UPDATE monitoring.MailConfiguration SET IsEnabled=0 WHERE ConfigurationId=1;
END TRY
BEGIN CATCH
 UPDATE monitoring.MailConfiguration SET IsEnabled=0 WHERE ConfigurationId=1;
 THROW;
END CATCH;
```
Oczekuj ENQUEUED. Nie powtarzaj dispatch dla tego alertu. Otwórz http://localhost:8025, znajdź [STM #id]. Sprawdź:
```sql
EXEC monitoring.ReconcileMailStatus;
SELECT a.AlertId,a.AlertType,o.DispatchStatus,o.AttemptCount,o.MailItemId,o.LastError
FROM monitoring.AlertHistory a JOIN monitoring.AlertOutbox o ON o.AlertId=a.AlertId;
```
MAIL_SENT, AttemptCount=1, LastError NULL, jedna wiadomość w Mailpit. To dowód dostarczenia do lokalnego SMTP capture, nie firmowej skrzynki ani gwarancja exactly-once.

## 4. Zakończenie
```sql
DECLARE @id bigint=(SELECT TriggerId FROM monitoring.MonitoredTrigger WHERE DatabaseName=N'TriggerMonitoringLab' AND SchemaName=N'dbo' AND TableName=N'Orders' AND TriggerName=N'trg_Orders' AND IsEnabled=1);
EXEC(N'USE TriggerMonitoringLab; ENABLE TRIGGER dbo.trg_Orders ON dbo.Orders;');
EXEC monitoring.PollTrigger @id;
UPDATE monitoring.MonitoredTrigger SET IsEnabled=0 WHERE TriggerId=@id;
SELECT * FROM monitoring.TriggerIncident WHERE TriggerId=@id;
```
Zachowaj dowody. RECOVERY może oczekiwać w kolejce; nie uruchamiaj automatycznie wysyłki. Pozostaw joby wyłączone. Nie usuwaj XEL ani wolumenu.
