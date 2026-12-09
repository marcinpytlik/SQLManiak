# SQLManiak Trigger Monitoring

Status: Phase 03–06 PASS (ograniczony LAB); Phase 07–08 połączone — Production Readiness, test LAB oczekuje na wykonanie; bramki produkcyjne otwarte. LAB / POC, nie do wdrożenia produkcyjnego.

Cel: alert Database Mail po 60 minutach ciągłego wyłączenia wskazanego triggera DML w SQL Server 2022, bez powtarzania alertu w tym samym incydencie. XE dostarcza kontekst audytowy, sys.triggers stan rzeczywisty, Agent kontroluje co minutę. Nie włączamy triggerów automatycznie.

## LAB
1. W katalogu modułu ustaw zmienną środowiskową TRIGGER_LAB_PASSWORD (silne hasło, nie commitować).
2. Uruchom `docker compose up -d`; po gotowości połącz SSMS z 127.0.0.1,15439 jako sa. Obraz 2022-latest jest zmienny: zapisz SELECT @@VERSION.
3. Uruchom kolejno lab/01-setup.sql, lab/02-xe.sql, lab/03-scenarios.sql, lab/04-read-xe.sql. Wyłącznie na dedykowanej instancji LAB.
4. Zapisz wyniki i porównaj z docs/PHASES.md. Nie uznawaj testów za zaliczone bez rzeczywistego wykonania.
5. Posprzątaj lab/05-cleanup.sql; docker compose down. Wolumen pozostaje; usunięcie go jest opcjonalne i destrukcyjne.

Pliki XEL w /var/opt/mssql/log. XE filtruje tekst i może rejestrować dane wrażliwe; nie publikować surowych zdarzeń z produkcji. Host/aplikacja to dane deklarowane przez klienta. Czas XE jest UTC. Zdarzenie zakończenia instrukcji nie jest dowodem COMMIT.

## Kolejne etapy
Patrz [plan i kryteria](docs/PHASES.md).

## Jak czytać dokumentację
- [Raport badawczy Phase 02](docs/research/PHASE-02-RESEARCH-REPORT.md) — wyniki i ograniczenia.
- [Macierz XE](docs/research/XE-CAPTURE-MATRIX.md), [transakcje](docs/research/TRANSACTION-SEMANTICS.md), [rozbieżności](docs/research/DOCUMENTATION-DIVERGENCES.md), [import XEL](docs/research/XEL-IMPORT-FINDINGS.md).
- [Architektura](docs/architecture/SOLUTION-ARCHITECTURE.md), [maszyna stanów](docs/architecture/STATE-MACHINE.md), [model danych](docs/architecture/DATA-MODEL.md), [ADR](docs/architecture/ARCHITECTURE-DECISIONS.md).
- [Macierz testowa](docs/testing/LAB-TEST-MATRIX.md), [bramka i Phase 03](docs/testing/PHASE-02-ACCEPTANCE.md).

Dokumentacja opisuje wyniki ręcznych eksperymentów; bazowe skrypty LAB nie automatyzują jeszcze wszystkich scenariuszy. W trakcie badań STARTUP_STATE zmieniono na ON. Nie uruchamiaj cleanup ani czytnika zatrzymującego XE w trakcie eksperymentu ciągłego.

## Phase 03.1
[Instrukcja i kryteria fundamentu repozytorium](docs/testing/PHASE-03.1-FOUNDATION.md). Instalator jest przeznaczony wyłącznie do dedykowanego LAB.

## Phase 03.2
[Konfiguracja i tożsamość obiektów](docs/testing/PHASE-03.2-CONFIGURATION.md). Wymaga migracji 0001; po 0002 nie uruchamiać ponownie instalatora 03.1.

## Phase 03.3
[Repozytorium XE i testy integralności](docs/testing/PHASE-03.3-XE-REPOSITORY.md). Wymaga migracji 0001 i 0002; nie uruchamiać starszych instalatorów po 0003.

## Phase 03.4
[Repozytorium obserwacji i incydentów](docs/testing/PHASE-03.4-STATE-REPOSITORY.md). Wymaga migracji 0001–0003. Nie uruchamiać starszych instalatorów po 0004.

## Phase 03.5
[Repozytorium alertów i zdrowia monitoringu](docs/testing/PHASE-03.5-ALERT-REPOSITORY.md). Wymaga migracji 0001–0004; nie wysyła wiadomości.

## Phase 03.6
[Integracja, instalator i regresja](docs/testing/PHASE-03.6-INTEGRATION.md). Testy współbieżności pozostają w Phase 03.6B.

[Phase 03.6B — współbieżność](docs/testing/PHASE-03.6B-CONCURRENCY.md).

## Phase 04.1
[Czytnik XEL i staging](docs/testing/PHASE-04.1-XEL-READER.md). Bez zapisu do repozytorium i bez zatrzymywania XE.

## Phase 04.2
[Strumień i kursor](docs/testing/PHASE-04.2-CHECKPOINT.md). Migracja 0006. Instalator domyślnie do wersji 6; historyczne testy Phase 03 wymagają wersji 5.

## Phase 04.3
[Transakcyjny zapis bloku](docs/testing/PHASE-04.3-BLOCK-WRITER.md). Migracja 0007, tylko strumienie syntetyczne. Instalator domyślnie do wersji 7.

## Phase 04.4
[Idempotencja i replay](docs/testing/PHASE-04.4-REPLAY.md). Migracja 0008; instalator domyślnie do wersji 8; nadal tylko strumienie syntetyczne.

## Phase 04.5A
[Inwentaryzacja plików XEL](docs/testing/PHASE-04.5A-FILE-INVENTORY.md). Badanie tylko do odczytu, bez migracji i bez zmiany sesji XE.

## Phase 04.5B
[Identyfikacja aktywnego pliku XEL](docs/testing/PHASE-04.5B-ACTIVE-FILE.md). Odczyt targetu może opróżniać bufory; bez trwałych zapisów i bez migracji.

## Phase 04.5C
[Badanie kompletności aktywnych bloków](docs/testing/PHASE-04.5C-BLOCK-COMPLETENESS.md). Porównanie multisetów, bez trwałego importu; kompletność pozostaje nieudowodniona.

## Phase 04.5D
[Kontrolowany rollover](docs/testing/PHASE-04.5D-ROLLOVER.md). Osobna sesja badawcza, unikalne pliki, ograniczone obciążenie, bez trwałego importu.

## Phase 04.5E
[Brak pliku checkpointu](docs/testing/PHASE-04.5E-MISSING-FILE.md). Kopie zaakceptowanych plików rollover, prototyp fail-closed, bez trwałego importu.

## Phase 04.5F
[Cykl życia generacji](docs/testing/PHASE-04.5F-STREAM-LIFECYCLE.md). Migracja 0009, instalator domyślnie do wersji 9; przejście wyłącznie dla syntetycznych źródeł LAB.

## Phase 04.5G
[Integracja luk monitoringu](docs/testing/PHASE-04.5G-GAP-INTEGRATION.md). Migracja 0010; blokada importu i jawne odzyskiwanie dla syntetycznych źródeł.

## Phase 04.5H
[Import wieloplikowy](docs/testing/PHASE-04.5H-CROSS-FILE.md). Migracja 0011; jawny plan bloków zamkniętego zestawu testowego, bez zapisu głównego strumienia.

## Phase 04.5I
[Integracja i akceptacja](docs/testing/PHASE-04.5I-ACCEPTANCE.md). Audyt 0011, czysta instalacja, ponowne połączenie, wznowienie i odzyskiwanie syntetycznego strumienia.

## Phase 04.6–04.9
[Importer Finalization & Acceptance](docs/testing/PHASE-04-FINAL.md). Jeden runner, schema 0011 bez zmian. Następnie Phase 05; aktywny importer pozostaje poza zakresem zaakceptowanego LAB.

## Phase 05
[Maszyna stanów](docs/testing/PHASE-05-STATE-MACHINE.md). Migracja 0012, `monitoring.PollTrigger`, próg 60 minut i kolejka ostrzeżeń o niepotwierdzonej ciągłości. Bez wysyłki mail.

## Phase 06
[SQL Agent i Database Mail](docs/testing/PHASE-06-AGENT-MAIL.md). Migracja 0013, dwa domyślnie wyłączone joby, jawna konfiguracja SMTP, bez automatycznej wysyłki podczas testu.

## Phase 07–08
[Production Readiness](docs/testing/PHASE-07-08-READINESS.md). Migracja 0014: health check, widok stanu operacyjnego, diagnostyczny odczyt XE. Nadal LAB; rzeczywiste FCI i integracja aktywnego importera pozostają otwarte.
