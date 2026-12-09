# Model danych — kontrakt Phase 03
Baza SQLManiakTriggerMonitoring, schemat monitoring. Projekt logiczny, nie gotowy DDL. Wszystkie czasy datetime2(7) UTC, identyfikatory surrogate bigint, FK i CHECK tam, gdzie możliwe. Nazwy obiektów sysname; XML źródłowy zachować bez ucinania. Identyfikator instancji logicznej niezależny od aktualnego węzła FCI.

| Encja | Klucz / istotne pola |
|---|---|
| MonitoredTrigger | TriggerKey; SourceKey, database/schema/table/trigger, object_id, parent_id, generation, enabled, threshold |
| XeCheckpoint | SourceKey; generation, file_name, file_offset, updated_utc, rowversion |
| XeImportedBlock | BlockId; UNIQUE source/generation/file/offset, event_count, imported_utc |
| XeRawEvent | RawEventId; BlockId FK, timestamp_utc, event_name, event_data nvarchar(max), hash binary(32) |
| XeClassifiedEvent | ClassifiedId; RawEventId FK, nullable TriggerKey, operation, classification_status, transaction evidence |
| TriggerObservation | ObservationId; TriggerKey, state, observed_utc, error, identity evidence |
| TriggerState | TriggerKey PK/FK; state, certainty, last observation, first/confirmed disabled time, current incident |
| TriggerIncident | IncidentId; TriggerKey, generation, opened/closed UTC, certainty, close reason |
| AlertHistory | AlertId; IncidentId, alert_type, UNIQUE incident/type, status, timestamps, mailitem_id nullable |
| AlertOutbox | AlertId FK unique; retry_count, next_attempt_utc, lease, last_error |
| MonitoringRun | RunId; started/ended UTC, status, counters |
| MonitoringGap | GapId; SourceKey, nullable TriggerKey, start/end UTC, cause |
| MonitoringError | ErrorId; RunId, stage, error_number, message, UTC |

W Phase 03 rozstrzygnąć dodatkowe encje Source, ObjectGeneration i TransactionEvidence; nie przechowywać hasła. Unikat aktywnego incydentu per TriggerKey (filtered unique index). Nie tworzyć unikatowego indeksu RawEvent na plik/offset lub hash. Blok + wszystkie zdarzenia + checkpoint w jednej transakcji; FK bez niekontrolowanego CASCADE usuwającego historię. Retencja świadoma zależności, indeksy pod polling, import i outbox. Testy: instalacja ponowna bez utraty danych, constraints, rollback i spójność UTC.
