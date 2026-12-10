# SQLManiak Trigger Monitoring

**Wersja POC: schema 0014 | LAB zaakceptowany | Produkcja: NO-GO**

Monitor wskazanych triggerów DML w SQL Server 2022. Domyślny próg ostrzeżenia: 60 minut od pierwszej obserwacji wyłączenia, jeśli trigger nadal jest wyłączony. Jedno ostrzeżenie progowe na zaobserwowany incydent. Aktualny POC nie dowodzi nieprzerwanej ciągłości wyłączenia: wysyła CONTINUITY_UNCERTAIN, nie TRIGGER_DISABLED_TOO_LONG. Nie włącza automatycznie triggerów.

## Część I — Jak czytać dokumentację

| Dokument | Zawartość |
|---|---|
| [Raport końcowy](docs/PROJECT-FINAL-REPORT.md) | Wyniki Phase 01–09, dowody, granice akceptacji |
| [Architektura](docs/architecture/SOLUTION-ARCHITECTURE.md) | Stan rzeczywisty i architektura docelowa |
| [Instalacja](docs/INSTALLATION-GUIDE.md) | Nowy Docker LAB, migracje, Agent, Mailpit |
| [Administracja](docs/ADMINISTRATION-GUIDE.md) | Rejestracje, obserwacje, incydenty, kolejka, health |
| [Demonstracja](docs/LAB-DEMONSTRATION.md) | Jeden scenariusz end-to-end na świeżym LAB |
| [Diagnostyka](docs/TROUBLESHOOTING.md) | Błędy, w tym 14274 i 25717 |
| [Bezpieczeństwo](docs/SECURITY-GUIDE.md) | Granice LAB i wymagane uprawnienia produkcyjne |
| [FCI](docs/FCI-DEPLOYMENT-GUIDE.md) | Projekt pilotażu Windows FCI — nie instalator |
| [Checklista](docs/PRODUCTION-CHECKLIST.md) | Bramki GO/NO-GO |
| [Plan faz](docs/PHASES.md) | Historia etapów i kryteria |
| [Model danych](docs/architecture/DATA-MODEL.md) | Repozytorium i relacje |
| [Maszyna stanów](docs/architecture/STATE-MACHINE.md) | Polityka stanów i ciągłości |
| [ADR](docs/architecture/ARCHITECTURE-DECISIONS.md) | Decyzje projektowe |

### Materiały badawcze i historyczne testy
- [Raport XE](docs/research/PHASE-02-RESEARCH-REPORT.md), [macierz](docs/research/XE-CAPTURE-MATRIX.md), [transakcje](docs/research/TRANSACTION-SEMANTICS.md), [rozbieżności](docs/research/DOCUMENTATION-DIVERGENCES.md), [import XEL](docs/research/XEL-IMPORT-FINDINGS.md).
- [Phase 02](docs/testing/PHASE-02-ACCEPTANCE.md), [macierz LAB](docs/testing/LAB-TEST-MATRIX.md).
- Phase 03: [3.1](docs/testing/PHASE-03.1-FOUNDATION.md), [3.2](docs/testing/PHASE-03.2-CONFIGURATION.md), [3.3](docs/testing/PHASE-03.3-XE-REPOSITORY.md), [3.4](docs/testing/PHASE-03.4-STATE-REPOSITORY.md), [3.5](docs/testing/PHASE-03.5-ALERT-REPOSITORY.md), [3.6](docs/testing/PHASE-03.6-INTEGRATION.md), [3.6B](docs/testing/PHASE-03.6B-CONCURRENCY.md).
- Phase 04: [4.1](docs/testing/PHASE-04.1-XEL-READER.md), [4.2](docs/testing/PHASE-04.2-CHECKPOINT.md), [4.3](docs/testing/PHASE-04.3-BLOCK-WRITER.md), [4.4](docs/testing/PHASE-04.4-REPLAY.md), [4.5A](docs/testing/PHASE-04.5A-FILE-INVENTORY.md), [4.5B](docs/testing/PHASE-04.5B-ACTIVE-FILE.md), [4.5C](docs/testing/PHASE-04.5C-BLOCK-COMPLETENESS.md), [4.5D](docs/testing/PHASE-04.5D-ROLLOVER.md), [4.5E](docs/testing/PHASE-04.5E-MISSING-FILE.md), [4.5F](docs/testing/PHASE-04.5F-STREAM-LIFECYCLE.md), [4.5G](docs/testing/PHASE-04.5G-GAP-INTEGRATION.md), [4.5H](docs/testing/PHASE-04.5H-CROSS-FILE.md), [4.5I](docs/testing/PHASE-04.5I-ACCEPTANCE.md), [4.6–4.9](docs/testing/PHASE-04-FINAL.md).
- [Phase 05](docs/testing/PHASE-05-STATE-MACHINE.md), [Phase 06](docs/testing/PHASE-06-AGENT-MAIL.md), [Phase 07–08](docs/testing/PHASE-07-08-READINESS.md).

Historyczne runnery wymagają konkretnych wersji schematu i danych; nie uruchamiać ich kolejno na aktualnym 0014. Niektóre zależą od zachowanych plików XEL i identyfikatorów wcześniejszego LAB.

## Część II — Jak uruchomić

Wymagania: Docker Desktop / Docker Compose, PowerShell 7, SSMS lub sqlcmd, wolny port lokalny 15439 (SQL) i opcjonalnie 8025 (Mailpit). SQL Server 2022 Developer, obraz 2022-latest jest zmienny. Nie jest to licencja produkcyjna.

W katalogu tego modułu:
```powershell
$env:TRIGGER_LAB_PASSWORD = Read-Host -Prompt "SQL Server LAB password" -MaskInput
docker compose up -d
```
Po gotowości instancji wykonaj w SSMS na 127.0.0.1,15439 jako administrator LAB plik lab/01-setup.sql. Następnie:
```powershell
pwsh -NoProfile -File ./repository/Install-Repository.ps1 -TargetVersion 14
```
Dalsze kroki (XE, rejestracja, joby, Mailpit, demonstracja): [Installation Guide](docs/INSTALLATION-GUIDE.md). Nie powtarzaj konfiguracji na istniejącym LAB bez sprawdzenia stanu. Joby i wysyłka pozostają domyślnie wyłączone.

## Stan końcowy

Phase 01–08: zaakceptowany uzgodniony zakres LAB, Phase 02 warunkowo. Phase 09: dokumentacja. Żadna z tych akceptacji nie oznacza dopuszczenia do produkcji. Aktywny importer, dowód ciągłości, niezależny watchdog, instalacja poza LAB, bezpieczeństwo i FCI wymagają dalszej implementacji oraz walidacji. Patrz [NO-GO checklist](docs/PRODUCTION-CHECKLIST.md).
