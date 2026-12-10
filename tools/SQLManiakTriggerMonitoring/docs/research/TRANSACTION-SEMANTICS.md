# Transakcje i blokady
## Wyniki
- 31713: DISABLE 18:52:17.517; po rollback 18:52:20.516 stan 0 i modify_date 18:50:05.230. Zdarzenie pozostaje w XEL.
- 31834: ALTER TABLE DISABLE 18:52:31.271; object_altered Begin i Rollback 18:52:34.270, zgodny TransactionId z CURRENT_TRANSACTION_ID(). Stan po rollback 0.
- 31956: DISABLE 18:52:44.226; po COMMIT obserwacja 18:52:47.237, stan 1. Obecne zdarzenie statement nie zawiera transaction_id ani wyniku COMMIT.
- 72768 / sesja 69: Sch-M na tabeli 901578250 i triggerze 933578364, dwie KEY X, OBJECT IX i DATABASE S. Niezależny odczyt po rollback: stan 0, modify_date 19:02:24.833.
- Sesja 71 oraz SQLCMD 72: TRANCOUNT 0 i XACT_STATE 1 w baseline; kontrolowany COMMIT/ROLLBACK daje 0/0. Późniejszy DMV sesji 71: sleeping, open_transaction_count 0, brak powiązanej transakcji. Nie jest to dowód błędu silnika.

## Projekt i ograniczenia
Instrukcja nie jest dowodem zatwierdzenia. Czas instrukcji nie jest czasem commit. Odczyt w sesji wykonującej DDL nie jest niezależną obserwacją. Obserwator READ COMMITTED, LOCK_TIMEOUT 3000 ms, osobne połączenie, błędy jako UNKNOWN. Nie stosować READ UNCOMMITTED do decyzji o alertach. W razie timeoutu zachować incydent i oznaczyć lukę. Dalsze testy: niezależny odczyt RC/RU podczas otwartej transakcji, wait_type, po COMMIT, rollback ENABLE, korelacja akcji transaction_id z rzeczywistym zakończeniem transakcji (również savepoint i nested transaction). Nie twierdzimy, że Sch-M spowodował konkretny wait obserwatora — brak wyniku tego testu.
