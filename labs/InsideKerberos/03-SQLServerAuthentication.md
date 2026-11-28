# Inside Kerberos #3 — Od Connect w SSMS do Service Ticket

Użytkownik ma TGT. W SSMS wybiera Windows Authentication i tcp:SQLA.bank.local,1520. Sterownik i SSPI ustalają docelową tożsamość usługi, zwykle MSSQLSvc/SQLA.bank.local:1520. DNS rozwiązuje adres, SPN identyfikuje usługę. Jeżeli odpowiedni bilet jest już w cache, nie trzeba ponownie pytać KDC.

```mermaid
sequenceDiagram
 participant C as SSMS / SSPI
 participant K as KDC
 participant A as SQL A / SSPI
 C->>K: TGS-REQ (TGT + authenticator + SPN)
 K-->>C: TGS-REP (bilet A + klucz sesyjny)
 C->>A: AP-REQ (bilet A + authenticator)
 A-->>C: AP-REP (gdy wymagane wzajemne uwierzytelnienie)
 Note over A: Autoryzacja SQL
```

KDC odnajduje obiekt AD posiadający SPN, szyfruje część biletu kluczem jego konta i dostarcza klucz sesyjny klientowi w chronionej części odpowiedzi. Windows na SQL A dysponuje poświadczeniami konta usługi; dla gMSA zarządzane hasło pobiera uprawniony host. Silnik nie musi znać hasła użytkownika.

## LAB

```powershell
setspn -Q MSSQLSvc/SQLA.bank.local:1520
setspn -Q MSSQLSvc/SQLB.bank.local:1530
klist get MSSQLSvc/SQLA.bank.local:1520
klist
Test-NetConnection SQLA.bank.local -Port 1520
```

Na SQL A, ze zdalnego SSMS:

```sql
SELECT ORIGINAL_LOGIN() AS LoginName, auth_scheme, net_transport,
       encrypt_option, local_tcp_port
FROM sys.dm_exec_connections WHERE session_id = @@SPID;
```

Oczekuj KERBEROS, TCP i 1520. Odczyt DMV może wymagać odpowiedniego uprawnienia. Sam sukces klist get nie dowodzi, że SQL odszyfruje bilet ani że klient użył Kerberosa w połączeniu.

Administrator może zarejestrować brakujący SPN po potwierdzeniu konta usługi i braku kolizji (wyłącznie lab):

```powershell
setspn -S MSSQLSvc/SQLA.bank.local:1520 'BANK\gMSA_SQL01$'
```

Nie przenoś istniejących SPN bez analizy właściciela. Dla FCI użyj VNN, portu instancji i właściwego konta usługi. Port 88 służy do Kerberosa; 135 nie jest wymaganym etapem standardowego połączenia TCP SQL.

## Wniosek

Kerberos uwierzytelnia użytkownika i usługę, ale nie rozstrzyga o prawach SQL. TLS chroni transport TDS niezależnie.

Dalej: [autoryzacja](04-SQLServerAuthorization.md).

Źródło: [Rejestracja SPN SQL Server](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/register-a-service-principal-name-for-kerberos-connections).
