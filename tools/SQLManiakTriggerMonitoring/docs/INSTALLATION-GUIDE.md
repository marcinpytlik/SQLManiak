# Installation Guide — SQL Server 2022 LAB

## 1. Zakres i wymagania
Wyłącznie dedykowany Docker LAB. Nie tworzyć fikcyjnej bazy TriggerMonitoringLab na produkcji w celu obejścia guardów. PowerShell 7, Docker Desktop z Linux containers i Compose, SSMS/sqlcmd, wolne porty 15439 i opcjonalnie 8025, zasoby na kontener SQL Developer oraz pliki XEL. Nie przypisujemy gwarantowanego minimum RAM/dysku na podstawie pojedynczego testu. Obraz SQL 2022-latest i Mailpit latest są zmienne; zapisać digest i build.

## 2. Świeża instalacja
W katalogu tools/SQLManiakTriggerMonitoring:
```powershell
$env:TRIGGER_LAB_PASSWORD = Read-Host -Prompt "SQL Server LAB password" -MaskInput
docker compose up -d
docker compose ps
docker compose logs --tail 50 sql
```
Połącz SSMS: 127.0.0.1,15439, SQL Authentication, sa, hasło LAB. Zaufanie certyfikatowi wyłącznie w izolowanym LAB. Sprawdź SELECT @@VERSION i SERVERPROPERTY('ServerName'). Uruchom lab/01-setup.sql (tworzy Orders i trg_Orders), następnie:
```powershell
pwsh -NoProfile -File ./repository/Install-Repository.ps1 -TargetVersion 14
```
Oczekuj INSTALL_REPOSITORY PASS. Instalator stosuje brakujące migracje i kontroluje ledger; nie modyfikuje przyjętych migracji. Sprawdź:
```sql
SELECT * FROM SQLManiakTriggerMonitoring.monitoring.SchemaVersion ORDER BY MigrationVersion;
```
Oczekuj 1–14. Pełny nowy przebieg 0014 nie był dotąd wykonany w jednym świeżym środowisku; wcześniejszy clean install obejmował 0011. Ten runbook jest instrukcją, nie dowodem nowej regresji.

## 3. XE i rejestracja
Na świeżym LAB uruchom lab/02-xe.sql, następnie:
```sql
ALTER EVENT SESSION TriggerMonitoringLabXE ON SERVER WITH (STARTUP_STATE=ON);
GO
USE SQLManiakTriggerMonitoring;
GO
DECLARE @id bigint,@source bigint,@generation uniqueidentifier;
EXEC monitoring.RegisterTrigger N'Phase03Lab',N'TriggerMonitoringLab',N'dbo',N'Orders',N'trg_Orders',@id OUTPUT;
SELECT @source=SourceId FROM monitoring.MonitoredTrigger WHERE TriggerId=@id;
EXEC monitoring.RegisterXeStream @source,N'TriggerMonitoringLabXE',N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',@generation OUTPUT;
EXEC monitoring.PollTrigger @id;
```
Nie uruchamiać lab/03-scenarios.sql ani lab/04-read-xe.sql jako części normalnego startu; to historyczne eksperymenty. Nie zastępować istniejącej sesji bez inspekcji.

## 4. Agent
Uruchom agent/01-install-jobs.sql raz. Wymaga obecności migracji 13 także w schema 14. Oba joby wyłączone, harmonogramy jednominutowe. Sprawdź Agent i metadane:
```sql
SELECT name,enabled FROM msdb.dbo.sysjobs WHERE name IN(N'SQLManiakTriggerMonitoring-Poll',N'SQLManiakTriggerMonitoring-Mail');
```
Nie uruchamiaj instalatora jobów ponownie, jeśli istnieją.

## 5. Mailpit i Database Mail
```powershell
docker network ls
docker run -d --name sqlmaniak-trigger-mailpit --network sqlmaniaktriggermonitoring_default -p 127.0.0.1:8025:8025 axllent/mailpit:latest
docker compose exec -T sql bash -c 'getent hosts sqlmaniak-trigger-mailpit'
docker compose exec -T sql bash -c 'timeout 5 bash -c "cat < /dev/tcp/sqlmaniak-trigger-mailpit/1025"'
```
Użyj faktycznej sieci projektu, jeśli nazwa jest inna. Oczekuj SMTP 220; timeout po powitaniu możliwy. UI http://localhost:8025. Nie publikować SMTP na hoście. Brak TLS/auth dopuszczalny tylko w izolowanym LAB. Przy istniejącym koncie/profilu sprawdzić konfigurację zamiast powtarzać CREATE.

```sql
USE master;
EXEC sp_configure 'show advanced options',1;
RECONFIGURE;
EXEC sp_configure 'Database Mail XPs',1;
RECONFIGURE;
GO
USE msdb;
EXEC dbo.sysmail_add_account_sp @account_name=N'SQLManiakTriggerMailAccount',
 @email_address=N'sqlserver@example.test',@display_name=N'SQLManiak Trigger Monitoring',
 @mailserver_name=N'sqlmaniak-trigger-mailpit',@port=1025,@enable_ssl=0,@use_default_credentials=0;
EXEC dbo.sysmail_add_profile_sp @profile_name=N'SQLManiakTriggerMail';
EXEC dbo.sysmail_add_profileaccount_sp @profile_name=N'SQLManiakTriggerMail',@account_name=N'SQLManiakTriggerMailAccount',@sequence_number=1;
EXEC dbo.sysmail_start_sp;
GO
USE SQLManiakTriggerMonitoring;
INSERT monitoring.MailConfiguration(ConfigurationId,ProfileName,Recipients,IsEnabled)
VALUES(1,N'SQLManiakTriggerMail','dba@example.test',0);
```
INSERT tylko dla pustej konfiguracji; istniejącą zaktualizuj po przeglądzie zgodnie z agent/02-configure-mail.example.sql. Nie włączaj wysyłki do czasu sprawdzenia całej kolejki. Przejdź do [demonstracji](LAB-DEMONSTRATION.md).

## 6. Istniejący LAB / zatrzymanie
Nie odtwarzaj danych testowych ani nie uruchamiaj starych runnerów na schemacie 0014. Sprawdź konfigurację i historię. Zatrzymanie: wyłącz joby i dispatch według Administration Guide, poczekaj na zakończenie aktualnych jobów, zachowaj historię i pliki. docker compose stop zatrzymuje SQL; docker stop sqlmaniak-trigger-mailpit zatrzymuje SMTP. Przed docker compose down odłącz/usuń osobny kontener Mailpit (po zachowaniu dowodów), inaczej sieć może pozostać zajęta. Nie używaj down --volumes ani lab/05-cleanup.sql bez świadomej decyzji o utracie danych. Hasło usuń z bieżącego procesu: Remove-Item Env:TRIGGER_LAB_PASSWORD.
