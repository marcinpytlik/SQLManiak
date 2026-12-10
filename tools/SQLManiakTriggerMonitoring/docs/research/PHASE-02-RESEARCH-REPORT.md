# Phase 02 — raport badawczy
Data: 2026-12-09. Środowisko: SQL Server 2022 Developer RTM-CU28, 16.0.4325.4, KB5125472, Linux Ubuntu 22.04.5, Docker, port 15439. Baza TriggerMonitoringLab (5), dbo.Orders (901578250), dbo.trg_Orders (933578364), drugi trigger (1205579333). Identyfikatory są lokalne dla LAB. Czasy zdarzeń UTC.

## Cel i metoda
Zweryfikować, czy da się ustalić nieprzerwane wyłączenie triggera przez 60 minut. Porównujemy instrukcje XE, fazy DDL, stan sys.triggers, zachowanie funkcjonalne i trwałość po restarcie. Wyniki pochodzą z przekazanych logów wykonania LAB, nie z automatycznego CI. Nie publikujemy pełnych logów, danych hosta ani sekretów.

| Etap | Wynik | Dowód / ograniczenie |
|---|---|---|
| 02.1 | PASS | metadata XE: statement events, object_altered i mapy DDL |
| 02.2 | PASS | sesja event_file uruchomiona, początkowo STARTUP_STATE OFF; później ON |
| 02.3 | PASS | 18:32:20.326 DISABLE, 18:32:37.743 ENABLE; stan 1/0 |
| 02.4 | PASS | ALTER TABLE: USRTAB, Begin/Commit, txn 28562/28623 |
| 02.5 | PASS | ALL zmienia oba triggery; brak osobnego zdarzenia na trigger w badanej próbce |
| 02.6 | PASS | procedury: sp_statement_completed, PROC, nest 1 |
| 02.7 | PASS | sześć dynamicznych operacji, ADHOC, nest 1/2; także składanie tekstu |
| 02.8 | PASS | rollback odtwarza stan i modify_date; instrukcja pozostaje w XEL |
| 02.9 | DIVERGENCE | ALTER i CREATE OR ALTER zachowują disabled w tym buildzie |
| 02.9A | PASS | test INSERT: 0 wpisów po ALTER, 1 po ENABLE |
| 02.10 | PASS | trzy DISABLE, dwa ENABLE po baseline; tylko dwie zmiany stanu |
| 02.11 | PARTIAL | Sch-M na tabeli i triggerze; brak wyniku obserwatora podczas blokady |
| 02.11B | OBSERVED | XACT_STATE 1 przy TRANCOUNT 0 w SQLCMD i VS Code; przyczyna nieustalona |
| 02.12 | PASS | restart, automatyczny start XE, stary stan i nowe zdarzenia |
| 02.13 | PASS | 330 zdarzeń / 108 bloków; checkpoint wyłączny; filtr 0 vs 20 |
| 02.14 | DOCUMENTED | architektura i decyzje zapisane; nie jest to akceptacja produkcyjna |

## Restart
Start silnika 18:28:29.020 -> 19:34:45.280; nowa sesja XE 19:34:48.670 (3.390 s po starcie). DISABLE 19:33:53.607, ENABLE 19:35:39.184, odstęp 105.577 s. ObjectId i modify_date zachowane w odczycie po restarcie. Dwa stare pliki zachowane, trzeci utworzony. Przed restartem 320 zdarzeń, po nim 324 (321 stare, 3 nowe w momencie odczytu). Liczniki nie dowodzą braku utraty każdego zdarzenia.

## Wnioski
XE dostarcza kontekst instrukcji, a nie gwarancję zatwierdzonego stanu. Polling nie wykrywa wszystkich krótkich przejść. Nie deklarujemy ciągłości bez dowodów. Szczegóły: [macierz](XE-CAPTURE-MATRIX.md), [transakcje](TRANSACTION-SEMANTICS.md), [rozbieżności](DOCUMENTATION-DIVERGENCES.md), [import](XEL-IMPORT-FINDINGS.md).
