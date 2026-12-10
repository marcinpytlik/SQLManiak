# Production Checklist

**Decyzja: NO-GO.** Phase 09 kończy dokumentację POC, nie wdrożenie. Nie wolno traktować listy wymagań jako zaliczonych testów.

| Bramka | Warunek GO | Status |
|---|---|---|
| Zakres biznesowy | Akceptacja, czy ostrzeżenie o obserwowanym wyłączeniu wystarcza, czy wymagana nieprzerwana ciągłość | OPEN |
| Instalator | Wspierana instalacja bez markerów LAB, walidacja konfiguracji Windows i rollback | OPEN |
| XE live | Bezpieczny bounded importer, dynamiczny plan, retencja, wykrycie luk i recovery | OPEN |
| State evidence | Klasyfikacja/commit correlation i konserwatywna integracja z maszyną stanów; brak fałszywych twierdzeń o ciągłości | OPEN |
| Scheduler | Rzeczywiste cykliczne wykonanie, 60 min bez symulacji, timeout i restart | OPEN |
| Health | Oddzielny harmonogram i watchdog poza instancją; niezależna ścieżka alarmowania | OPEN |
| FCI | Pilot Windows, przełączenie, trwałość repo/msdb/XEL, tożsamość, wznowienie i kontrola duplikacji | OPEN |
| Security | Zatwierdzony model minimalnych uprawnień, secret management, TLS SMTP i ACL | OPEN |
| DR | Backup/restore repo i msdb, uzgodnienie niejednoznacznych maili i cursor | OPEN |
| Capacity | Pomiar narzutu na reprezentatywnej instancji, wzrost danych, retencja | OPEN |
| Operations | Właściciel usługi, runbook, eskalacja, maintenance windows, monitoring queue | OPEN |

## Dowody już zaakceptowane
- [x] SQL 2022 CU28 Linux LAB, repo i migracje do 0014, replay.
- [x] Atomowy writer i replay zamkniętego zestawu plików, współbieżny ten sam blok, rollback i benchmark syntetyczny.
- [x] State machine, symulowany próg, deduplikacja, recovery, missing/replacement.
- [x] Ręcznie uruchomiony rzeczywisty Agent job i dostarczenie jednego e-maila do Mailpit.
- [x] Ręczna kontrola health, symulowana luka, odczyt diagnostyczny XEL.
Nie zastępują one żadnej otwartej bramki powyżej.

## Protokół decyzji
Dla każdej bramki zapisz właściciela, środowisko/build, datę UTC, artefakty dowodowe, wynik, ograniczenia, akceptującego i procedurę rollback. GO dopiero po zamknięciu krytycznych bramek i zatwierdzeniu zakresu przez właściciela systemu. W razie zmiany zakresu (np. wyłącznie ostrzeżenie pollingowe) jawnie zaktualizować wymagania; nie deklarować ciągłości 60 minut bez dowodu.
