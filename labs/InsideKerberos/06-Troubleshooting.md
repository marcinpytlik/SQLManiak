# Inside Kerberos #6 — Diagnostyka bez zgadywania

ANONYMOUS LOGON nie jest diagnozą. Rozdziel problemy DNS/TCP/TLS, SPN, uwierzytelnienie pierwszego połączenia (Hop 1), delegację, mapowanie Linked Server i autoryzację docelową.

```mermaid
flowchart TD
 A[DNS / TCP / TLS] --> B{Hop 1 KERBEROS?}
 B -->|Nie| C[SPN / nazwa / konto / KDC]
 B -->|Tak| D{Tożsamość na B zgodna?}
 D -->|Nie| E[KCD / evidence ticket / mapowania]
 D -->|Tak| F[Uprawnienia SQL B i baza]
```

![Diagnostyka warstwa po warstwie](diagrams/06-diagnostics.svg)

## Incydent: pierwszy Hop działa, drugi nie

Nie zaczynaj od modyfikacji delegacji. Zapisz czas, nazwę klienta, docelową nazwę połączenia, port, tożsamość i dokładny komunikat. Ustal, czy błąd występuje na A czy B. Błąd transportu nie jest błędem Kerberosa, a 18456 nie musi oznaczać problemu SPN.

### Macierz dowodów

| Test | Co potwierdza | Czego nie potwierdza |
|---|---|---|
| Test-NetConnection | Dostępność TCP | TLS, Kerberos, uprawnienia |
| setspn -Q | Rejestrację SPN | Dostępność klucza na usłudze |
| klist get | Wydanie biletu | Akceptację przez SQL |
| auth_scheme na A | Protokół pierwszej sesji | Delegację na B |
| ORIGINAL_LOGIN na B | Tożsamość zdalnej sesji | Samodzielnie nie potwierdza metody uwierzytelniania |

Test dostępności B wykonany na kliencie nie zastępuje testu z hosta A. W przypadku FCI sprawdzaj rzeczywisty aktywny węzeł oraz nazwę wirtualną. Przy SSIS ustal tożsamość procesu wykonawczego, nie tylko właściciela joba.

### Zbieranie dowodów i zakończenie

Porównaj stan przed i po jednej kontrolowanej zmianie. Jeśli błąd znika po odświeżeniu cache, nie oznacza to automatycznie, że znaleziono pierwotną przyczynę. Zapisz konfigurację, wynik i ograniczenia testu. Unikaj restartów, masowego czyszczenia biletów i zmian SPN na produkcji bez uzgodnionego okna.

### Pytanie kontrolne

Czy KERBEROS na A i ANONYMOUS LOGON na B dowodzą braku KCD? Nie. To wskazówka dotycząca drugiego połączenia (Hop 2); sprawdź mapowania, flagi biletu, ograniczenia użytkownika i rzeczywiście żądany SPN.

## Kolejność diagnostyki

1. Zweryfikuj FQDN, port i certyfikat, bez wyłączania TLS.
2. Zweryfikuj właściciela SPN i duplikaty. Dla FCI używaj VNN. MultiSubnetFailover dotyczy łączności/failover, nie ustanawia delegacji.
3. Sprawdź auth_scheme z rzeczywiście zdalnej stacji.
4. Sprawdź mapowania Linked Server i konto usługi źródłowej.
5. Sprawdź dozwolony SPN, forwardable i ograniczenia użytkownika; sprawdź logi KDC.
6. Sprawdź login i prawa na B.

```powershell
Resolve-DnsName SQLA.bank.local
Resolve-DnsName SQLB.bank.local
Test-NetConnection SQLA.bank.local -Port 1520
Test-NetConnection SQLB.bank.local -Port 1530
setspn -Q MSSQLSvc/SQLA.bank.local:1520
setspn -Q MSSQLSvc/SQLB.bank.local:1530
klist
```

Na A (administrator):

```sql
SELECT servicename, service_account FROM sys.dm_server_services;
SELECT name, provider, data_source, is_data_access_enabled
FROM sys.servers WHERE is_linked=1;
SELECT s.name, l.local_principal_id, l.uses_self_credential, l.remote_name
FROM sys.linked_logins l JOIN sys.servers s ON s.server_id=l.server_id;
SELECT auth_scheme, net_transport, COUNT_BIG(*) AS Connections
FROM sys.dm_exec_connections GROUP BY auth_scheme, net_transport;
```

DMV wymagają odpowiednich uprawnień; SQL 2022 wprowadza m.in. VIEW SERVER PERFORMANCE STATE dla sys.dm_exec_connections i VIEW SERVER SECURITY STATE dla sys.dm_server_services. Nie udostępniaj raportów z nazwami i topologią produkcji publicznie.

| Objaw | Hipoteza i następny krok |
|---|---|
| NTLM na A | SPN, nazwa docelowa, cache, negocjacja |
| Cannot generate SSPI context | DNS, SPN, konto i dostępność KDC |
| KRB_AP_ERR_MODIFIED | Właściciel SPN, niezgodność kluczy, błędna nazwa |
| ANONYMOUS LOGON na B | Delegacja lub mapowanie; sprawdź rzeczywisty kontekst |
| 18456 z nazwą użytkownika | Sprawdź numer stanu (State) i opis błędu w dzienniku błędów SQL Servera (Error Log) oraz efektywne uprawnienia |
| Błąd certyfikatu | TLS i zaufanie, nie naprawiaj przez zmianę SPN |

## SSIS

Ustal, czy pakiet działa jako użytkownik interaktywny, konto SQL Agent, proxy czy konto wykonawcze SSIS. Dostęp do źródła jako własna tożsamość procesu jest czym innym niż delegacja użytkownika. Proxy nie jest automatycznym rozwiązaniem Double Hop. Dla źródła innego niż SQL sprawdź faktycznie używany protokół i SPN tego źródła.

## Dowody

Na DC zdarzenia 4768, 4769, 4771 (przy odpowiednim audycie); na SQL Serverze — dziennik błędów (Error Log) i DMV; na kliencie klist. Koreluj po czasie i tożsamości, nie zakładaj jednego zdarzenia 4769 na każde zapytanie. Cache i pooling wpływają na liczbę żądań. Nie wykonuj klist purge w sesji usługowej produkcji.

Źródła: [Cannot generate SSPI context](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/connect/cannot-generate-sspi-context-error), [SPN SQL Server](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/register-a-service-principal-name-for-kerberos-connections).
