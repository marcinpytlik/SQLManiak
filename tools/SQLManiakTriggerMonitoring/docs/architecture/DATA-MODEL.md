# Model danych — kontrakt Phase 03
Baza SQLManiakTriggerMonitoring, schemat monitoring. Projekt logiczny, nie gotowy DDL. Wszystkie czasy datetime2(7) UTC, identyfikatory surrogate bigint, FK i CHECK tam, gdzie możliwe. Nazwy obiektów sysname; XML źródłowy zachować bez ucinania. Identyfikator instancji logicznej niezależny od aktualnego węzła FCI.

| Encja | Klucz / istotne pola |
|---|---|
| MonitoredTrigger | TriggerKey; SourceKey, database/schema/table/trigger, object_id, parent_id, generation, enabled, threshold |
| XeCheckpoint | (SourceId, StreamGeneration); LastImportedBlockId (composite FK), UpdatedUTC, RowVersion; plik/offset przez JOIN |
| XeImportedBlock | BlockId; UNIQUE SourceId/StreamGeneration/FileName/FileOffset, EventCount, ImportedUTC |
| XeRawEvent | RawEventId; BlockId FK, EventTimestampUTC, EventName, EventData nvarchar(max), EventHash computed persisted binary(32), ImportedUTC |
| XeClassifiedEvent | ClassifiedId; SourceId/StreamGeneration/BlockId/RawEventId, nullable TriggerId/GenerationId, Operation, ClassificationStatus, TransactionEvidence |
| TriggerObservation | ObservationId; TriggerId, nullable GenerationId, ObservedState, IdentityStatus, ObservedUTC, raw identity metadata, error |
| TriggerState | TriggerId PK/FK; GenerationId, CurrentState, LastObservationId, CurrentIncidentId, RowVersion; certainty/timestamps derived from incident |
| TriggerIncident | IncidentId; TriggerId/GenerationId, OpenedObservationId, FirstObservedDisabledUTC, ConfirmedDisabledSinceUTC, EvidenceWatermarkUTC, ContinuityStatus, ClosedUTC, ClosedObservationId, CloseReason |
| AlertHistory | AlertId; SourceId, incident/gap/error target, AlertType, DecidedUTC, Subject, Body; unique target/type |
| AlertOutbox | AlertId PK/FK; DispatchStatus, AttemptCount, NextAttemptUTC, LeaseToken, LeaseUntilUTC, MailItemId, EnqueuedUTC, LastError, RowVersion |
| MonitoringRun | RunId; SourceId, RunType, StartedUTC, HeartbeatUTC, EndedUTC, RunStatus, counters |
| MonitoringGap | GapId; SourceId, nullable TriggerId/DetectedRunId, GapType, StartedUTC, DetectedUTC, EndedUTC |
| MonitoringError | ErrorId; SourceId, nullable RunId/TriggerId, Stage, ErrorNumber, ErrorMessage, ErrorUTC |

W Phase 03 rozstrzygnąć dodatkowe encje Source, ObjectGeneration i TransactionEvidence; nie przechowywać hasła. Unikat aktywnego incydentu per TriggerKey (filtered unique index). Nie tworzyć unikatowego indeksu RawEvent na plik/offset lub hash. Blok + wszystkie zdarzenia + checkpoint w jednej transakcji; FK bez niekontrolowanego CASCADE usuwającego historię. Retencja świadoma zależności, indeksy pod polling, import i outbox. Testy: instalacja ponowna bez utraty danych, constraints, rollback i spójność UTC.

Phase 03.3: szczegóły fizycznego modelu XE i kontrakt zapisu: [testy i model](../testing/PHASE-03.3-XE-REPOSITORY.md). Liczność bloku i monotoniczność checkpointu będą egzekwowane przez importer Phase 04, nie przez sam DDL.

Phase 03.4: [model fizyczny i kontrakt](../testing/PHASE-03.4-STATE-REPOSITORY.md). Same ograniczenia nie gwarantują poprawności przejść, potwierdzenia ciągłości ani monotoniczności obserwacji. Te reguły realizuje przyszły writer Phase 05.

Phase 03.5: [model alertów i health](../testing/PHASE-03.5-ALERT-REPOSITORY.md). Status wysyłki tylko w outbox, nie w historii decyzji. Reguły przejść, leasing, retry, wykrycie luk i atomowy writer pozostają do implementacji.

Phase 04.2: XeStream(SourceId,StreamGeneration) composite PK, session/path, creation/closure metadata, one active per source; trusted FK from XeImportedBlock. RegisterXeStream and ResolveXeCursor expose registration and read-only cursor resolution. See [contract](../testing/PHASE-04.2-CHECKPOINT.md). No automatic rotation or checkpoint advance.

Phase 04.3: ImportXeBlock owns transaction and source applock, compares expected cursor, stores block/raw/checkpoint atomically. Synthetic-only guard; see [writer contract](../testing/PHASE-04.3-BLOCK-WRITER.md). No new tables.

Phase 04.4: ImportXeBlock checks exact multiset for existing location before CAS; no persistent writes on replay. CurrentCheckpointBlockId is separate from replayed block ID. [Replay contract](../testing/PHASE-04.4-REPLAY.md).
