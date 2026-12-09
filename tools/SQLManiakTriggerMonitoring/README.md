# SQLManiak Trigger Monitoring

Status: Phase 01–02, LAB / POC, nie do wdrożenia produkcyjnego.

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