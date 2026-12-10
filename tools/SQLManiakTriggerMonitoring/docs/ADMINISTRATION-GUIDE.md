# Administration Guide

Zakres: schema 0014, dedykowany LAB. Wszystkie polecenia z uprawnieniami administratora LAB; produkcyjny model uprawnień jest otwarty.

## Rejestracja i konfiguracja
```sql
USE SQLManiakTriggerMonitoring;
DECLARE @id bigint;
EXEC monitoring.RegisterTrigger N'Phase03Lab',N'TriggerMonitoringLab',N'dbo',N'Orders',N'trg_Orders',@id OUTPUT;
SELECT @id TriggerId;
SELECT * FROM monitoring.MonitoredTrigger;
```
Źródło jest związane z SERVERPROPERTY('ServerName'); nie zmieniaj ręcznie identyfikatorów ani nazwy instancji. Domyślnie próg 60 min, polling 60 s, timeout metadanych 3000 ms, recovery alert włączony. PollAllTriggers wywołuje wszystkie aktywne lokalne rejestracje LAB za każdym uruchomieniem; indywidualny PollingIntervalSeconds nie steruje harmonogramem, służy m.in. health. Zmiany konfiguracji tylko przy zatrzymanych jobach, bez równoległych operacji administracyjnych. Przykład zmiany progu dla jednoznacznego TriggerId (podstaw właściwy):
```sql
DECLARE @id bigint=1;
UPDATE monitoring.MonitoredTrigger SET AlertThresholdMinutes=60,PollingIntervalSeconds=60,MetadataLockTimeoutMs=3000
WHERE TriggerId=@id AND DatabaseName=N'TriggerMonitoringLab';
```
Wyłączenie rejestracji IsEnabled=0 nie zamyka incydentu; najpierw ustal stan i świadomie rozstrzygnij historię. Zmiana progu dotyczy także otwartego incydentu; nie wysyła ponownie już utworzonego alertu. Rejestracja nowej generacji po drop/recreate wymaga jawnego RegisterTrigger; nie przypisuj historii starego obiektu nowemu.

## Codzienna kontrola
```sql
SELECT * FROM monitoring.vOperationalHealth;
SELECT * FROM monitoring.TriggerIncident WHERE ClosedUTC IS NULL;
SELECT TOP(100) * FROM monitoring.TriggerObservation ORDER BY ObservationId DESC;
SELECT TOP(100) * FROM monitoring.MonitoringError ORDER BY ErrorId DESC;
SELECT * FROM monitoring.MonitoringGap WHERE EndedUTC IS NULL;
SELECT a.AlertId,a.AlertType,a.DecidedUTC,a.Subject,o.DispatchStatus,o.AttemptCount,o.MailItemId,o.LastError
FROM monitoring.AlertHistory a JOIN monitoring.AlertOutbox o ON o.AlertId=a.AlertId ORDER BY a.AlertId DESC;
```
DISABLED jest stanem w chwili obserwacji; UNCERTAIN nie dowodzi ciągłości. UNKNOWN nie oznacza ENABLED. MISSING zamyka incydent jako REMOVED; nie jest potwierdzeniem włączenia. RECENT oznacza świeżą znaną obserwację, nie stan całej instancji. Health gap dla braku obserwacji lub wieku co najmniej 3 interwałów, osobno UNKNOWN/MISSING. Sprawdź ręcznie:
```sql
EXEC monitoring.CheckHealth;
EXEC monitoring.ReconcileMailStatus;
```
ReadXeEvidence tylko na żądanie, może skanować wszystkie XEL; nie umieszczać w harmonogramie minutowym. Przykład:
```sql
DECLARE @s bigint=(SELECT SourceId FROM monitoring.Source WHERE SourceName=N'Phase03Lab');
EXEC monitoring.ReadXeEvidence @s;
```

## Agent i wysyłka
Dwa istniejące joby: SQLManiakTriggerMonitoring-Poll i SQLManiakTriggerMonitoring-Mail. Na LAB po przeglądzie rejestracji uruchom polling:
```sql
EXEC msdb.dbo.sp_update_job @job_name=N'SQLManiakTriggerMonitoring-Poll',@enabled=1;
```
Przed włączeniem Mail sprawdź wszystkie PENDING/RETRY, adresatów i profil. Dopiero po świadomej akceptacji ustaw MailConfiguration.IsEnabled=1 i włącz Mail job analogicznym sp_update_job. Harmonogram nie jest gwarancją wykonania co dokładnie 60 s; długi job może spowodować pominięcie kolejnego uruchomienia. Nie włączaj automatycznie wysyłki po historycznych testach, które zachowują alerty techniczne i RECOVERY.

## Pauza i wznowienie
```sql
USE SQLManiakTriggerMonitoring;
UPDATE monitoring.MailConfiguration SET IsEnabled=0 WHERE ConfigurationId=1;
EXEC msdb.dbo.sp_update_job @job_name=N'SQLManiakTriggerMonitoring-Mail',@enabled=0;
EXEC msdb.dbo.sp_update_job @job_name=N'SQLManiakTriggerMonitoring-Poll',@enabled=0;
```
Wyłączenie joba nie przerywa już uruchomionego wykonania; sprawdź Job Activity Monitor. Wiadomości już w msdb mogą zostać dostarczone mimo wyłączenia dispatch. Nie usuwaj kolejki w celu zatrzymania wysyłki. Po wznowieniu oceniaj stan, historię luk i kolejkę przed włączeniem SMTP.

## Obsługa alertów
PENDING/RETRY: oczekuje; ENQUEUED: zatwierdzony wpis w msdb; MAIL_SENT: status Database Mail sent; MAIL_FAILED: błąd transportu; AMBIGUOUS: wymagana ręczna analiza. Nie resetuj AttemptCount ani statusu na PENDING dla niejednoznacznych wysyłek. Porównaj MailItemId, temat [STM #id], adresata, datę i SMTP logs. Po restore msdb identyfikator może być ponownie użyty; automatyczna rekoncyliacja tylko po zgodnym odtworzeniu i ręcznej kontroli. Nie ma obecnie wspieranej automatycznej retencji ani purge; uzgodnij backup, ograniczenia wzrostu i retencję przed produkcją.
