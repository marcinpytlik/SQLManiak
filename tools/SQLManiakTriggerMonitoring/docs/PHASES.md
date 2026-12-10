# Plan i bramki akceptacyjne

| Phase | Zakres | Kryterium |
|---|---|---|
| 01 | Izolowany Docker SQL 2022 | wersja, Agent, baza i trigger potwierdzone |
| 02 | XE discovery | macierz zdarzeń dla wszystkich scenariuszy, bez założeń o kompletności |
| 03 | Config, Events, State, Alerts | trwałe dane, UTC, identyfikacja bazy i obiektu |
| 04 | Import XEL | restartowalny checkpoint, deduplikacja, wykrycie utraty plików |
| 05 | State machine | próg 60 min, jeden incydent na ciągłe wyłączenie, reset po enable |
| 06 | Agent/Database Mail | kontrola co minutę, kolejka i retry, status dostarczenia odrębny od enqueue |
| 07–08 | Production Readiness | jeden test LAB + jawne bramki rzeczywistego wdrożenia Windows FCI |
| 09 | Final Documentation | instrukcje, raport i checklista otwartych bramek; bez wdrożenia |

## Phase 02: macierz do wypełnienia
Dla każdego przypadku zapisz stan przed/po, UTC, event name, statement, login, session, wynik i ewentualny brak zdarzenia. Testy: DISABLE/ENABLE bezpośrednio, ALTER TABLE, ALL, procedura, dynamic SQL, ALTER TRIGGER, rollback, powtórny DISABLE, drop/recreate, restart XE. Porównaj sql_statement_completed, sp_statement_completed i object_altered. Osobno sprawdź transakcje równoległe i zmianę bazy kontekstu.

## Reguły projektowe
- sys.triggers.is_disabled jest stanem, nie historią; modify_date nie jest zegarem wyłączenia.
- Gdy trigger był wyłączony przed uruchomieniem monitoringu, użyj first observed UTC i oznacz nieznany rzeczywisty początek.
- Nie resetuj licznika na powtórnym DISABLE; potwierdzaj zmiany stanu. Samo XE statement_completed nie dowodzi zatwierdzenia transakcji.
- Szybkie enable/disable między odczytami i utrata XE mogą uniemożliwić ustalenie ciągłości; oznacz niepewność, nie przedstawiaj czasu jako pewnego.
- Próg porównuj DATEADD(minute,60,startUtc) <= SYSUTCDATETIME(); przy interwale 1 min alert może być późniejszy. Brak danych nie oznacza ENABLED.
- Osobny alert dla braku triggera/bazy, awarii Agent/XE i przerwy obserwacji. Nie automatyzuj ENABLE.
- FCI: trwałe repozytorium i dostępny na obu węzłach XEL, test restartu. Retencja, uprawnienia i limit narzutu przed produkcją.
- Mail: trwała kolejka, unikat incydent/typ alertu, obsługa niejednoznacznego wyniku wysyłki; nie obiecuj exactly-once dostarczenia SMTP.

## Uproszczony plan po Phase 04.5
Phase 04.6–04.9 łączymy w jeden etap [Importer Finalization & Acceptance](testing/PHASE-04-FINAL.md): współbieżny ten sam blok, rollback/wznowienie, pomiar writer i integralność. Wyniki 04.1–04.5 zachowujemy. Po bramce przechodzimy do Phase 05, bez deklarowania gotowości produkcyjnej importera. Aktywny strumień, dynamiczny plan, automatyczna integracja luk oraz pozostałe krytyczne testy pozostają w backlogu bramki wdrożeniowej.

Phase 07 i 08 połączone: [Production Readiness](testing/PHASE-07-08-READINESS.md). Akceptacja LAB nie zastępuje otwartych bramek produkcyjnych.

Phase 09: [raport końcowy](PROJECT-FINAL-REPORT.md), [instalacja](INSTALLATION-GUIDE.md), [checklista produkcyjna](PRODUCTION-CHECKLIST.md). LAB 0014 zaakceptowany w uzgodnionym zakresie. Produkcja NO-GO.
