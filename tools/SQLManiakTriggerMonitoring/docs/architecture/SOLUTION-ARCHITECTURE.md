# Architektura rozwiązania
Status: projekt Phase 02.14, implementacja od Phase 03. Zakres MVP: DML triggers na SQL Server 2022, jedna instancja logiczna, wiele baz, alert po 60 minutach. Nie włączamy triggerów automatycznie.

```mermaid
flowchart TD
 XE[XE statement + object_altered] --> XEL[Trwałe XEL]
 XEL --> R[Importer bloków i checkpoint]
 R --> RAW[Raw events]
 RAW --> C[Klasyfikacja i dowody transakcyjne]
 P[Polling sys.triggers] --> S[State machine]
 C --> S
 H[Health i monitoring gaps] --> S
 S --> I[Incydenty i ocena ciągłości]
 I --> O[Trwała kolejka alertów]
 O --> M[Database Mail]
```

## Kontrakty
- XE: sql_statement_completed, sp_statement_completed, object_altered; dostarcza kontekst, nie samodzielny dowód stanu. STARTUP_STATE ON; docelowa konfiguracja i narzut do testu. Dodatkowe zdarzenia transakcyjne dopiero po walidacji.
- Import: pełne bloki, staging, atomowy checkpoint, integralność, retencja; patrz [wyniki](../research/XEL-IMPORT-FINDINGS.md).
- Obserwator: osobna sesja RC, timeout 3 s, identyfikacja bazy/schematu/tabeli/triggera i generacji. Brak widoczności metadanych nie oznacza braku obiektu.
- State machine: patrz [reguły](STATE-MACHINE.md); rozdzielenie stanu i pewności ciągłości. Polling co 60 s nie daje samodzielnie gwarancji ciągłości.
- Alerting: trwała kolejka, unikat incydent/typ, retry, rozróżnij queued/sent/failed/ambiguous. Database Mail enqueue nie dowodzi dostarczenia SMTP. Osobny alert zdrowia monitoringu; awaria całej instancji wymaga zewnętrznego watchdog.
- FCI: wspólny trwały zasób XEL dostępny na wszystkich węzłach, uprawnienia kont usług, repozytorium i Agent w instancji logicznej; test failover osobno. Restart nie zeruje automatycznie incydentu, lecz może naruszyć ciągłość dowodów.
- Bezpieczeństwo: minimalne uprawnienia, podpisywanie modułów lub dedykowane konto po analizie; surowy SQL może zawierać dane wrażliwe. Dostęp i retencja uzgodnione przed produkcją. Bez sekretów w repo.

## Etapy
03 schemat i testy integralności; 04 importer; 05 stan/ciągłość; 06 Agent/mail; 07 awarie; 08 FCI i wydajność; 09 pilot/runbook. Bramka produkcyjna pozostaje zamknięta.
