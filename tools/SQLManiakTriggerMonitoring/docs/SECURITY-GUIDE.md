# Security Guide — model LAB i wymagania produkcyjne

## Co jest zaimplementowane
SQL Server Developer w izolowanym Docker, lokalny port 15439 i Mailpit UI 8025, brak publikacji SMTP. Hasło przekazywane w zmiennej środowiskowej, bez sekretów w Git; użytkownik z dostępem do Docker API może zobaczyć environment, więc to nie produkcyjny secret store. SQLCMD -C i sa tylko LAB. Joby mają właściciela SID 0x01. Mailpit bez TLS i auth jest tylko lokalnym capture. Nie stosować na produkcji.

## Wymagany podział uprawnień
| Rola | Docelowa potrzeba | Status |
|---|---|---|
| Deployment DBA | Tworzenie bazy, migracje, Agent, XE, konfiguracja Mail | zatwierdzony proces zmian, nie konto runtime |
| Poll worker | EXEC zatwierdzonych modułów, widoczność metadanych target DB, odczyt wymaganej tożsamości bazy | projekt grants i testy jeszcze otwarte |
| XE reader | dostęp do wymaganych DMV/XEL, minimalne uprawnienia serwerowe właściwe dla 2022 | otwarte |
| Mail worker | EXEC dispatch/reconcile, dostęp do konkretnego profilu Database Mail i odpowiednich danych msdb | otwarte |
| Operator | odczyt raportów/health, kontrolowane operacje administracyjne | otwarte |
| Watchdog | niezależne konto/host, minimalny odczyt health i własny kanał powiadomień | otwarte |

ResolveTrigger wymaga VIEW DEFINITION na target DB dla wiarygodnego stwierdzenia nieobecności. Dostęp do metadanych tożsamości bazy oraz wykonanie dynamicznego USE wymagają osobnej walidacji pod rzeczywistym kontem. Nie nadawaj blanket sysadmin, TRUSTWORTHY ON ani cross-db ownership chaining jako skrótu. Rozważyć podpisywanie modułów lub dedykowane konto po testach. Nie przyznano ani nie zweryfikowano produkcyjnych grantów.

## Dane i eksploatacja
XE statement/sql_text może zawierać dane wrażliwe; ogranicz ACL wspólnej ścieżki, dostęp do raw events, eksport i retencję. Nazwa klienta/aplikacji deklarowana przez klienta nie jest niezależnym dowodem tożsamości. Nie commituj realnych adresów, connection strings, haseł, XEL z produkcji. SMTP przez zatwierdzony relay, TLS i politykę organizacji; zweryfikuj nadawcę, adresatów, uprawnienia profilu i logowanie. Backup repo i msdb, szyfrowanie i test odtworzenia zgodnie z polityką. Brak automatycznej retencji w obecnej wersji; uzgodnić okres, wolumen, monitorowanie wzrostu oraz bezpieczny purge uwzględniający FK. DDL triggerów nigdy nie jest automatycznie odwracane przez monitor.

## Decyzja
Produkcja NO-GO do zamknięcia [checklisty](PRODUCTION-CHECKLIST.md). Ten dokument to wymagania bezpieczeństwa, nie certyfikat ani gotowy zestaw GRANT.
