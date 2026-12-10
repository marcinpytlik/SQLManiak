# Architektura rozwiązania — schema 0014

## Stan rzeczywisty POC
```mermaid
flowchart TD
 P[SQL Agent Poll job] --> A[PollAllTriggers]
 A --> V[PollTrigger / ValidateTrigger]
 V --> O[TriggerObservation]
 O --> S[TriggerState / TriggerIncident]
 S --> Q[AlertHistory + AlertOutbox]
 H[CheckHealth ręcznie] --> G[MonitoringGap]
 G --> Q
 M[SQL Agent Mail job] --> D[DispatchAlerts]
 Q --> D
 D --> B[Database Mail msdb]
 B --> T[SMTP Mailpit LAB]
 B --> R[ReconcileMailStatus]
 R --> Q
 X[XE event_file] --> E[ReadXeEvidence ręcznie]
 E -. kontekst diagnostyczny .-> DBA[DBA]
 X -. zamknięty fixture .-> I[Importer bloków i checkpoint LAB]
```
Oba joby domyślnie wyłączone; harmonogram co minutę, ręczne uruchomienie przetestowane. PollAllTriggers ogranicza się do aktywnych lokalnych rejestracji TriggerMonitoringLab. Metadane RC, tożsamość generacji, session applock wspólny z RegisterTrigger; obserwacja przed transakcją zapisu, stan w chwili odczytu, nie w chwili commit. Incydent, obserwacja i alert zapisane atomowo. Domyślnie 60 minut, CONTINUITY_UNCERTAIN; polling nie dowodzi ciągłości. Known state MATCH, UNKNOWN/MISSING nie są ENABLED. CheckHealth manualny, trzy interwały; stale gap zamykany na świeżym rekordzie, niezależnie od metadata gap. ReadXeEvidence materializuje XEL i pokazuje 100 metadanych, bez klasyfikacji lub checkpointu. Writer i replay zaakceptowane na zamkniętym fixture, synthetic-only guard pozostaje.

## Granice trwałości i dostarczenia
Repository: SQLManiakTriggerMonitoring, schema monitoring, UTC, logiczne źródło, generacje obiektu/strumienia. Blok importu i checkpoint atomowe; deduplikacja po pełnej multiset, nie po samym FileOffset. AlertHistory unikat incydent/typ lub gap/typ; outbox i decyzja atomowe. Dispatch per alert w lokalnej transakcji z msdb, applock; ENQUEUED różne od MAIL_SENT i dostarczenia. AMBIGUOUS wymaga ręcznego uzgodnienia, bez automatycznego resend. Brak guarantee exactly-once SMTP. Restore msdb/repo wymaga wspólnej kontroli.

## Architektura docelowa (projekt, nie stan wdrożony)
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


Elementy klasyfikacji, aktywnego importu, dowodu ciągłości, automatycznego health i zewnętrznego watchdog pozostają otwarte. Patrz [FCI plan](../FCI-DEPLOYMENT-GUIDE.md), [checklista](../PRODUCTION-CHECKLIST.md).
