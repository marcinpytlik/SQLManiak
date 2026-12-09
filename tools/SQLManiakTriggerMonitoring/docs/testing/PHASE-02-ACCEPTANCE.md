# Bramka Phase 02
Decyzja projektowa: Phase 02.14 udokumentowana, przejście warunkowe do Phase 03 (Repository Foundation). Nie oznacza pełnej akceptacji Phase 02 ani zgody na produkcję.

## Spełnione
Macierz podstawowych instrukcji, procedur i dynamic SQL; dowody rollback i commit; funkcjonalna weryfikacja ALTER; powtórzenia; restart; semantyka bloków XEL; projekt architektury, modelu i ADR.

## Otwarte / warunki dalszych faz
- 02.11: brak pełnego testu niezależnego RC/RU podczas blokady i po COMMIT. Domknąć przed Phase 05/07.
- Drop/recreate, cross-db, rollback ENABLE, nested/savepoint i korelacja commit: przed uznaniem ciągłości za potwierdzoną.
- Windows i inne buildy: reprodukcja ALTER, filtra czasu; przyczyny nieustalone.
- Import: atomowość, rollover, utrata checkpointu, ostatni aktywny blok, retry i awaria — przed Phase 04 acceptance.
- Polityka alertu przy niepewności i ograniczenia dowodzenia ciągłości — przed Phase 05 acceptance.
- FCI, uprawnienia, retencja, narzut, SMTP i zewnętrzny watchdog — przed wdrożeniem.

## Phase 03 — zakres następny
03.1 schemat i wersjonowanie instalacji; 03.2 konfiguracja i tożsamość obiektów; 03.3 raw events/bloki/checkpoint; 03.4 obserwacje, stan i incydenty; 03.5 alert/outbox/health; 03.6 testy integralności i powtórnej instalacji. Bez uruchamiania jobów produkcyjnych. Kryterium: instalacja w LAB, constraints, brak destrukcyjnego rerun, testy transakcyjne, dokumentacja migracji.
