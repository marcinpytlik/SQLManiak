# Project Final Report — SQLManiak Trigger Monitoring
Data zamknięcia dokumentacji: 2026-12-10. Wersja schematu 0014. Referencyjny commit wykonawczy 206d171. Status: działający POC LAB, produkcja NO-GO.

## Cel
Wykryć wyłączenie wskazanego triggera DML SQL Server 2022 i ostrzec DBA po 60 minutach, bez powtarzania ostrzeżenia w tym samym incydencie. Rzeczywisty POC rozwiązuje wariant obserwowanego wyłączenia: od pierwszego DISABLED do kolejnego DISABLED po progu, ciągłość UNCERTAIN. Nie jest jeszcze pełną realizacją warunku nieprzerwanego wyłączenia.

## Wyniki faz
| Faza | Wynik | Dowód / ograniczenie |
|---|---|---|
| 01 | PASS LAB | Docker SQL 2022 Developer, Agent, baza i trigger |
| 02 | CONDITIONAL | XE research; statement completion nie jest COMMIT, ALTER zachowanie rozbieżne w badanym CU28, kompletność nieudowodniona |
| 03 | PASS LAB | 15/15 uzgodnionych testów; schema 5, integralność, współbieżność incydentu i alertu |
| 04 | PASS LAB | 504 zdarzenia w 21 blokach zamkniętego zestawu XEL; kursor/resume, gap i recovery syntetyczne; active stream bez importu |
| 04.6–04.9 | PASS LAB | wspólna bramka; dwa SPID 54/56, block 65, jedna wersja; rollback; 1000 events/10 blocks |
| 05 | PASS LAB | SM01–08, schema 12, 59/61 min symulacja, alert progowy raz, recovery, missing/replacement |
| 06 | PASS LAB | AM01–03; rzeczywisty job ręczny, Mailpit 1 wiadomość, schema 13 |
| 07–08 | PASS LAB | PR01–04, schema 14, rollback ENABLE, symulowana luka, odczyt XEL, demo zamknięte |
| 09 | Dokumentacja | Instrukcje i checklisty; bez nowych testów wykonawczych, bez nowych migracji |

## Najważniejsze wyniki liczbowe
Phase 04 benchmark writer: 1000 syntetycznych zdarzeń, 10 bloków, 2078 B payload/event, 185564 µs, 5388.98 events/s. Nie jest to throughput end-to-end ani produkcyjny benchmark.
Phase 06: AlertId 13, TriggerId 9, IncidentId 8, MailItemId 1, MAIL_SENT, AttemptCount 1, LastError NULL, EnqueuedUTC 2026-12-09 23:53:41.2524429. Jedna wiadomość [STM #13] widoczna w Mailpit, adresat dba@example.test. Test symulował upływ 61 minut; job uruchomiony ręcznie.
Phase 07–08: migracja 14 2026-12-09 23:58:06.8946557 UTC; replay PASS. Obserwacja 26 DISABLED/MATCH incydent 8 po rollback; 27 DISABLED po odzyskaniu health; XE TriggerMonitoringLabXE RUNNING, odczyt 100 ostatnich metadanych zdarzeń; 28 ENABLED/MATCH, incydent zamknięty, AlertsQueued=1 (RECOVERY), rejestracja demo wyłączona. Historia zachowana, alerty techniczne/recovery mogą pozostać PENDING. Nie wysyłać ich bez przeglądu.

## Wnioski badawcze
Wiele zdarzeń może współdzielić FileOffset; nie jest kluczem eventu. W badanym zestawie 330 events/108 bloków, unikat plik/offset na event utraciłby 222. Materializacja przed filtrowaniem — bezpośredni filtr czasowy zwrócił rozbieżny wynik w LAB; przyczyny nie ustalono. Resume po bloku działał dla zamkniętego zestawu; brak checkpoint file dał 25717. Powtórny DISABLE nie musi zmieniać modify_date; modify_date nie jest czasem wyłączenia. Direct statements nie niosą same w sobie dowodu COMMIT; szybkie przejścia między pollami mogą być niewidoczne. Błąd Agent 14274: ponownie użyty input-output GUID, poprawka 1c1dd07, bez zmian systemowych.

## Ocena
Mamy trwałe repo, stan, logiczną deduplikację, działający transport SMTP LAB i narzędzia diagnostyczne. Ograniczyliśmy dalsze testy na rzecz funkcjonalności, łącząc 04.6–04.9 oraz 07–08. Nie wykazaliśmy jeszcze kompletności aktywnego importu, ciągłości 60 min, rzeczywistego cyklicznego SLA, niezależnego watchdog, produkcyjnego modelu bezpieczeństwa ani FCI. Nowa instrukcja instalacji 0014 nie była wykonana od zera jako jeden test. Dokumentacja wskazuje otwarte bramki, nie zmienia statusu produkcyjnego.

## Dowody i dalszy krok
Szczegóły: [Phase 02 research](research/PHASE-02-RESEARCH-REPORT.md), [Phase 04 final](testing/PHASE-04-FINAL.md), [Phase 05](testing/PHASE-05-STATE-MACHINE.md), [Phase 06](testing/PHASE-06-AGENT-MAIL.md), [Phase 07–08](testing/PHASE-07-08-READINESS.md). Zachować logi i screenshot Mailpit w zatwierdzonym miejscu; screenshot nie jest w tym commicie. Następny etap to zamknięcie [bramek produkcyjnych](PRODUCTION-CHECKLIST.md) i pilot, nie automatyczne scalanie do master ani wdrożenie.
