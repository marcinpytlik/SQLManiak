# Rozbieżności i obserwacje
Zakres: SQL Server 2022 CU28 16.0.4325.4 Linux. Nie klasyfikujemy jako potwierdzonych błędów produktu.

## D01 — ALTER TRIGGER
[Microsoft Learn DISABLE TRIGGER](https://learn.microsoft.com/en-us/sql/t-sql/statements/disable-trigger-transact-sql?view=sql-server-ver16) opisuje włączenie triggera przez ALTER. LAB: DISABLE 18:55:09.590, ALTER 18:55:22.851, CREATE OR ALTER 18:59:45.150; stan nadal 1, ObjectId 933578364. Funkcjonalnie po ALTER z INSERT do tabeli audytu: is_disabled=1 i 0 wpisów; po jawnym ENABLE: 0 i 1 wpis. Test kończony rollback. Wniosek: ALTER jest kandydatem do ponownego odczytu, nie automatycznym ENABLE. Reprodukcja na Windows i innych buildach pozostaje otwarta.

## D02 — filtr timestamp_utc
Stały cutoff 2026-12-09 19:33:00 UTC. Materializacja 334 rekordów, 20 spełniających filtr; bezpośrednie WHERE na TVF dało 0. Zobacz [XEL](XEL-IMPORT-FINDINGS.md). Przyczyna nieustalona; potrzebne plany wykonania i próba na zamkniętym pliku.

## O03 — XACT_STATE
Baseline SQLCMD i klient graficzny: 0/1 (TRANCOUNT/XACT_STATE), po jawnym commit/rollback 0/0; późniejszy DMV bez aktywnej transakcji sesji 71. Obserwacja, nie ustalona przyczyna. Nie używać samej funkcji do dowodzenia istnienia pozostawionej transakcji.
