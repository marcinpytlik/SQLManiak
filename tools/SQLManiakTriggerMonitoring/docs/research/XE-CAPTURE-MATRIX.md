# Macierz przechwytywania XE
Wyniki LAB SQL 2022 CU28 Linux; brak zdarzenia oznacza brak w zaobserwowanej próbce, nie gwarancję dla wszystkich wersji.

| Operacja | sql_statement_completed | sp_statement_completed | object_altered | Stan |
|---|---|---|---|---|
| bezpośredni DISABLE/ENABLE | tak | nie zaobserwowano | nie zaobserwowano | 1/0 |
| ALTER TABLE DISABLE/ENABLE | tak | nie zaobserwowano | USRTAB Begin/Commit | 1/0 |
| DISABLE/ENABLE ALL | tak | nie zaobserwowano | nie zaobserwowano | oba triggery |
| ALTER TABLE ALL | tak | nie zaobserwowano | USRTAB Begin/Commit | oba triggery |
| procedura | zewnętrzne EXEC w próbce | PROC, nest 1 | nie rozstrzygano | 1/0 |
| EXEC(@Sql) | nie w zwróconych wynikach | ADHOC, nest 1 | nie rozstrzygano | 1/0 |
| sp_executesql | nie w zwróconych wynikach | ADHOC, nest 2 | nie rozstrzygano | 1/0 |
| składany SQL | nie w zwróconych wynikach | ADHOC, nest 2 | nie rozstrzygano | 1/0 |
| ALTER TRIGGER | tak | nie zaobserwowano | TRIGGER Begin/Commit | disabled zachowany |
| CREATE OR ALTER istniejącego | tak | nie zaobserwowano | TRIGGER Begin/Commit | disabled zachowany |
| DISABLE + rollback | tak | nie badano | nie zaobserwowano | 0 po rollback |
| ALTER TABLE + rollback | tak | nie badano | USRTAB Begin/Rollback | 0 po rollback |
| ponowne DISABLE/ENABLE | tak | nie badano | nie zaobserwowano | bez zmiany |
| drop/recreate, kontekst cross-db | do testu | do testu | do testu | do testu |

## Interpretacja
statement jest instrukcją, sql_text może obejmować cały batch z przeciwnymi operacjami. Nie klasyfikować na podstawie samego LIKE na sql_text. object_id w sp_statement_completed jest identyfikatorem modułu/ADHOC, nie triggera. object_altered dla ALTER TABLE wskazuje tabelę nadrzędną. ALL rozwijać do obiektów na podstawie wiarygodnej historii członkostwa lub oznaczyć niepewność. Parser musi obsługiwać komentarze, białe znaki, identyfikatory delimitowane i listy; proste LIKE jest wyłącznie LAB. Filtr %TRIGGER% rejestruje również zapytania diagnostyczne. Host i aplikacja są deklarowane przez klienta.
