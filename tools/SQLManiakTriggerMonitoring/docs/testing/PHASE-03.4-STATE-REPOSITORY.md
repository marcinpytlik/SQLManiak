# Phase 03.4 — Trigger Observations, State & Incidents
Status: DDL implemented; LAB acceptance pending. Prerequisite migration 0003 (LAB 2026-12-09, 9/9 result markers PASS; 61 identical payloads 24182 bytes each). Earlier migrations remain unchanged.

## Physical model
- TriggerObservation: immutable-by-contract observation history, matches ValidateTrigger result shape. Four observed states, identity status, nullable generation and raw metadata, error evidence. Composite FK prevents foreign trigger generation. Known enabled/disabled requires matching identity status and explicit state bit. SQL CHECK is not proof of actual catalog identity.
- TriggerIncident: one open incident per TriggerId (filtered unique index), fixed GenerationId, opening observation, first observed disabled UTC, separate nullable confirmed start and evidence watermark, certainty defaults UNCERTAIN. Closed reason and UTC consistent; closing observation may belong to a newer generation for replacement but must belong to same trigger. An enabled closure requires an observation reference. Confirmed start may follow first observation after evidence gaps; no automatic confirmation.
- TriggerState: latest observation pointer, generation and incident pointer, state and rowversion. No duplicated continuity timestamps: derive from incident. No row until first observation. UNKNOWN/MISSING may retain open incident; ENABLED requires null incident pointer; DISABLED requires incident pointer and generation. Composite FKs restrict owner/generation.
- XeClassifiedEvent: raw event + source/block/stream composite ownership; one classification per raw event/trigger, plus at most one unresolved row. ALL can fan out. MATCHED requires target generation; transaction evidence starts UNKNOWN. No claim that a classified statement committed. RawEvent remains unchanged. Classification retry/update/audit policy deferred.

## Contract beyond DDL
Phase 05 writer must atomically validate observation state against referenced row, observed identity against generation, incident opening/closing semantics, pointer to OPEN incident, monotonic observation ordering and stale writers, evidence watermark, continuity policy and actual transaction evidence. FK cannot enforce all cross-row predicates. No state transition procedure, alert engine, scheduler or XEL classifier implemented here. Direct synthetic writes below illustrate valid storage and rollback, not automatic transitions. No assertion of 60-minute continuity. History rows have no cascade deletes; production append-only permissions and retention deferred. Three supporting unique constraints added to existing tables, no changes to accepted migration files.

## LAB
Run in module directory with the existing container running and TRIGGER_LAB_PASSWORD set:
```powershell
pwsh -NoProfile -File ./tests/phase-03.4/Invoke-StateRepositoryTests.ps1
```
Runner requires ledger 0001–0003 (or already 0004), preserves each prior row, repeats migration and tests integrity. Synthetic data rollback includes sources, config, generations, observations, incidents, state, raw block and classifications. Identity/rowversion gaps are expected. No real trigger changes or XE session changes.

Expected markers: MIGRATION_REPLAY, BASELINE_UNCERTAIN, ONE_OPEN_INCIDENT, OWNER_AND_GENERATION_SCOPE, STATE_AND_CERTAINTY_CHECKS, UNKNOWN_MISSING_DISTINCT, ATOMIC_STATE_ROLLBACK, CLASSIFICATION_FANOUT_SCOPE, TEST_DATA_ROLLBACK, PHASE 03.4 — all PASS. The runner has not been executed by the authoring assistant. Later tests: actual ValidateTrigger persistence, simultaneous state updates, stale observation, event ordering, closure after rollback ENABLE, generation rollover and exact alert thresholds.
