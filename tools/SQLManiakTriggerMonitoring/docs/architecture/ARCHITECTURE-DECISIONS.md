# ADR — rejestr decyzji Phase 02.14
Status: przyjęte jako projekt POC, nie zatwierdzenie produkcyjne.

| ID | Decyzja | Dowód / konsekwencja |
|---|---|---|
| 001 | XE + polling | 02.3–02.8: różne źródła informacji |
| 002 | sp_statement_completed | 02.6–02.7: PROC i ADHOC |
| 003 | ALL rozwijać do obiektów | 02.5: dwa triggery, pojedyncza instrukcja |
| 004 | nie utożsamiać statement z COMMIT | 02.8: rollback pozostawia zdarzenie |
| 005 | ALTER wymaga weryfikacji stanu | 02.9A: brak automatycznego ENABLE w LAB |
| 006 | repeated DISABLE nie zeruje zegara | 02.10: stan i modify_date bez zmian |
| 007 | modify_date nie jest początkiem incydentu | 02.9: ALTER aktualizuje bez zmiany stanu |
| 008 | ograniczony lock timeout | 02.11: Sch-M; wpływ na obserwatora do testu |
| 009 | trwałość przez restart | 02.12: stan/XEL zachowane |
| 010 | checkpoint całego bloku | 02.13: do 61 rekordów na offset |
| 011 | atomowy import + checkpoint | 02.13: offset wyłączny; implementacja do testu |
| 012 | staging przed filtrem czasu | 02.13: 20 vs 0 |
| 013 | zachować identyczne rekordy | 02.13: hash nie jest identyfikatorem |
| 014 | UNKNOWN i MISSING odrębne od ENABLED | 02.11: ryzyko nieudanej obserwacji |
| 015 | niepewność ciągłości oddzielnie od stanu | 02.7–02.8: krótkie przejścia i rollback |
| 016 | outbox i oddzielny status dostawy | projekt: brak gwarancji exactly-once SMTP |

Alternatywy odrzucone: tylko polling, tylko XE, zegar modify_date, deduplikacja jednego rekordu na offset, automatyczne ENABLE. Koszt rozwiązania: więcej danych, stan trwały, korelacja i monitoring zdrowia; wymagane pomiary przed produkcją.
