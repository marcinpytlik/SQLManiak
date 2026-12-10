# Windows FCI Deployment Guide — plan pilotażu (NO-GO)

Nie uruchamiać obecnego instalatora na produkcyjnym FCI. Kod ma jawne guardy TriggerMonitoringLab, ścieżkę Linux XEL, joby LAB z sysadmin owner i importer syntetyczny. Nie usuwać guardów ręcznie. Najpierw przygotować wspierany instalator poza LAB i zaakceptować zakres alertowania.

## 1. Architektura docelowa
```mermaid
flowchart LR
 DBA[DBA] --> VNN[SQL FCI virtual instance]
 VNN --> N1[Node 1 active or passive]
 VNN --> N2[Node 2 active or passive]
 N1 --- D[Shared SQL storage: repository + msdb + XEL]
 N2 --- D
 VNN --> SMTP[Approved SMTP relay]
 W[Independent watchdog] --> VNN
 W --> A[Independent notification channel]
```
Jedna logiczna instancja, nie dwa niezależne pollery na węzłach. SourceName stabilny, InstanceName powiązany z wirtualną nazwą instancji, nie fizycznym hostem. Repozytorium i msdb na wspieranym trwałym storage instancji. Docelowy XEL na ścieżce dostępnej dla usługi SQL po failover; przykładowa litera dysku nie jest założeniem klienta. Potwierdzić dependencies zasobu storage, ACL, wolne miejsce, rollover i retencję. SQL Agent oraz XE STARTUP_STATE ON wymagają weryfikacji po failover. Nie tworzyć drugiej sesji o tej samej roli na innym węźle.

## 2. Preflight
- Inwentaryzacja wirtualnej nazwy, wersji/CU, portu, kont usług, węzłów, storage i profilu SMTP.
- Uzgodnione okno pilotażu, właściciel zmian, testowa baza/trigger (nie trigger biznesowy).
- Wspierany instalator poza LAB i role minimalnych uprawnień, poprawne scope target DB, test rollback, wspierana ścieżka Windows XE i bounded ingestion.
- Niezależny watchdog na oddzielnym hoście oraz osobny kanał alertowania, jeśli SQL/Agent/sieć niedostępne.
- Uzgodniony backup i odtwarzanie repo oraz msdb razem; ocena niejednoznacznych wysyłek po recovery.
- Baseline obciążenia: CPU, I/O, rozmiar i tempo XEL, czas poll, opóźnienie mail, wzrost repo. Nie przenosić wyniku syntetycznego 5389 zd/s na produkcję.

Kontrole tylko do odczytu:
```sql
SELECT @@SERVERNAME,SERVERPROPERTY('ServerName') AS VirtualInstance,SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS PhysicalNode,SERVERPROPERTY('IsClustered') AS IsClustered,@@VERSION;
SELECT sqlserver_start_time FROM sys.dm_os_sys_info;
SELECT name,state_desc FROM sys.databases WHERE name IN(N'msdb',N'SQLManiakTriggerMonitoring');
```

## 3. Jeden zatwierdzony scenariusz pilota
1. Zapisz identyfikator instancji/węzła, stan jobów, XE, repo, checkpoint, kolejkę i czas UTC. W testowej bazie potwierdź wyłączenie triggera i oczekujący alert według zaakceptowanej polityki.
2. Wykonaj planowany failover wyłącznie zgodnie z zatwierdzonym runbookiem WSFC klienta; nie dołączamy polecenia wymuszającego failover. Zewnętrzny watchdog ma odnotować niedostępność niezależnie od SQL.
3. Po przełączeniu sprawdź stabilność wirtualnej tożsamości, zmianę fizycznego węzła, dostęp do repo/msdb/XEL, start Agent i XE. Porównaj historię pollingu oraz luk; brak danych nie może zmienić stanu na ENABLED.
4. Sprawdź utrzymanie incydentu, brak ponownego logicznego alertu, bezpieczną rekoncyliację mail i zachowanie evidence cursor. Jeśli XEL utracony, wymagaj jawnej luki, nie cichego przesunięcia.
5. Przywróć trigger testowy, potwierdź recovery, porównaj narzut z baseline. Zapisz dowody; zatwierdzenie przez DBA i właściciela usługi.
Nieplanowany restart/crash testować tylko w uzgodnionym pilot LAB. Nie wykonywać na produkcji bez osobnej autoryzacji.

## 4. Rollback
Wyłącz dispatch i monitoring jobs (nie przerywa już trwających wykonań), zachowaj XEL i historię, sprawdź msdb pending. Przywróć poprzednią konfigurację tylko według zatwierdzonego planu backup/restore. Nie włączaj automatycznie triggerów biznesowych. Nie kasuj repo ani systemowych metadanych. W razie niejednoznacznego stanu poczty zatrzymaj automatyczną wysyłkę i ręcznie uzgodnij logi.

## 5. Akceptacja
Windows FCI, failover, least privilege, workload overhead, real 60-minute timing, active XE ingestion and watchdog: NOT TESTED / OPEN. Docker Linux potwierdził tylko LAB. Patrz Production Checklist.
