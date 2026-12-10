# Troubleshooting

Najpierw zapisz UTC, build SQL, ServerName, wersję migracji, job history, stan triggera i kolejki. Nie powtarzaj automatycznie runnerów ze stanem pośrednim.

| Objaw | Diagnostyka | Działanie |
|---|---|---|
| 14274 podczas sp_add_job | Sprawdź czy @job_id input-output nadal ma GUID poprzedniego joba; sprawdź sysjobs i sys.servers | W naszym LAB przyczyną był ponownie użyty GUID, poprawka 1c1dd07: SET @job=NULL przed drugim sp_add_job. Nie zmieniaj nazwy serwera bez dowodu |
| Job istnieje / 53441 | msdb.dbo.sysjobs | Instalator odmawia nadpisania; sprawdź obie definicje i historię |
| 25717 przy XEL | Ścieżka, dostęp konta usługi, retencja, obecność pliku checkpointu | Nie przeskakuj cicho checkpointu. Udokumentuj lukę, nie deklaruj ciągłości |
| 53313 / 51220 | Lokalny Source.InstanceName, IsEnabled, aktywna generacja, baza LAB | Nie obchodź guardów; sprawdź rejestrację i tożsamość |
| UNKNOWN / CHANGED | ValidateTrigger, dostęp do bazy, timeout, generacja | Nie uznawaj za ENABLED; po potwierdzonym replacement jawna rejestracja |
| STALE | vOperationalHealth i Job Activity | Sprawdź Agent i ostatnie wykonanie; CheckHealth ręcznie |
| Brak e-maila | konfiguracja, PENDING, ENQUEUED, sysmail_allitems | Włącz wysyłkę tylko po przeglądzie. Nie wysyłaj ponownie ENQUEUED |
| AMBIGUOUS / MAIL_FAILED | msdb event log, MailItemId, SMTP, historia restore | Ręczne rozstrzygnięcie; bez automatycznego retry |
| Brak połączenia z SMTP | DNS, TCP 1025, greeting 220 | Sprawdź sieć kontenerów i profil; greeting nie dowodzi dostarczenia |

## Zapytania kontrolne
```sql
SELECT @@SERVERNAME,SERVERPROPERTY('ServerName'),SERVERPROPERTY('MachineName');
SELECT server_id,name FROM sys.servers;
SELECT name,enabled,originating_server_id FROM msdb.dbo.sysjobs;
SELECT TOP(30) j.name,h.run_status,h.run_date,h.run_time,h.message
FROM msdb.dbo.sysjobhistory h JOIN msdb.dbo.sysjobs j ON j.job_id=h.job_id
WHERE j.name LIKE N'SQLManiakTriggerMonitoring-%' ORDER BY h.instance_id DESC;
EXEC msdb.dbo.sysmail_help_status_sp;
SELECT TOP(30) mailitem_id,subject,sent_status,send_request_date,sent_date FROM msdb.dbo.sysmail_allitems ORDER BY mailitem_id DESC;
SELECT TOP(30) log_date,event_type,description,mailitem_id FROM msdb.dbo.sysmail_event_log ORDER BY log_id DESC;
SELECT name,dropped_event_count,dropped_buffer_count FROM sys.dm_xe_sessions WHERE name=N'TriggerMonitoringLabXE';
```
Mail status sent nie jest dowodem dostarczenia do skrzynki końcowej. W LAB niezależny dowód daje Mailpit. Zero reported drops nie dowodzi kompletności XEL. Po awarii instancji zewnętrzny monitoring jest konieczny; procedury wewnętrzne nie działają przy niedostępnej instancji.

## Błąd 14274 — wniosek z projektu
W naszym przypadku wszystkie nazwy hosta/instancji były identyczne, brak jobów i MSX targetów. sp_helptext sp_add_job wykazał warunek: przekazany @job_id różny od NULL jest przewidziany dla SQLAgent. Drugie wywołanie z poprzednim GUID powodowało 14274, transakcja wycofała oba joby. Nie była to awaria sieci ani MSX.
