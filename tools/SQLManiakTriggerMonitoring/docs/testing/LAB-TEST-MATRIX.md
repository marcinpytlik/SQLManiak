# Macierz testowa
Statusy: PASS = dowód z wykonania LAB, PARTIAL = brak kryterium, DIVERGENCE = hipoteza niepotwierdzona z dowodem, PENDING = niewykonane. Nie są wynikami CI.

| ID | Scenariusz | Kryterium | Status |
|---|---|---|---|
| T01 | direct disable/enable | XE + stan | PASS |
| T02 | ALTER TABLE | Begin/Commit + stan | PASS |
| T03 | ALL | oba triggery | PASS |
| T04 | procedura | wewnętrzna instrukcja PROC | PASS |
| T05 | dynamic SQL | 6/6 instrukcji ADHOC | PASS |
| T06 | rollback DISABLE | stan i modify_date odtworzone | PASS |
| T07 | ALTER TABLE rollback | DDLPhase Rollback i zgodny txn | PASS |
| T08 | ALTER wyłączonego | oczekiwane ENABLE nie nastąpiło | DIVERGENCE |
| T09 | funkcjonalny INSERT | 0/1 wpisów po ALTER/ENABLE | PASS |
| T10 | powtórzenia | tylko rzeczywiste zmiany stanu | PASS |
| T11 | współbieżność | Sch-M potwierdzone; obserwator RC/RU i wait brak | PARTIAL |
| T12 | restart | auto XE, stan, pliki, nowe zdarzenie | PASS |
| T13 | offset | 330/108, wyłączny resume | PASS |
| T14 | czas | 20 materialized / 0 direct | DIVERGENCE |
| T15 | rollback ENABLE, nested/savepoint | brak fałszywego zamknięcia | PENDING |
| T16 | drop/recreate, rename, cross-db | poprawna generacja i klasyfikacja | PENDING |
| T17 | importer retry/rollover/crash | brak utraty/duplikacji logicznej | PENDING |
| T18 | 60 minut i szybkie przejścia | prawidłowy alert/niepewność | PENDING |
| T19 | mail retry | jedna decyzja, jawny status dostawy | PENDING |
| T20 | FCI i narzut | failover, dostęp XEL, wydajność | PENDING |

## Reprodukcja
W izolowanym LAB użyj istniejących lab/01–05, wersję zapisz przed testem. Uwaga: 02-xe.sql pierwotnie STARTUP_STATE OFF, w sesji LAB zmieniono na ON; 04-read-xe.sql zatrzymuje sesję, więc nie uruchamiać go w trakcie testów ciągłych. Po eksperymencie przywróć ENABLE i zamknij transakcje. Skrypty bazowe nie pokrywają jeszcze całej macierzy; automatyzacja testów pozostaje zadaniem kolejnych etapów.
