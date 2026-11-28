# Inside Kerberos #1 — Co dzieje się po wpisaniu hasła?

Wyobraź sobie, że uruchamiasz DEWELOPER, wpisujesz BANK\KerberosLabUser i hasło. Zanim otworzysz SSMS, Windows ustanawia sesję logowania. W typowym scenariuszu online hasło nie jest wysyłane do KDC w komunikacie Kerberos.

## Od ekranu logowania do TGT

Credential Provider i mechanizmy logowania przekazują poświadczenia do LSA. DC Locator wykorzystuje DNS i mechanizmy lokalizacji kontrolera domeny. Kerberos może najpierw otrzymać KDC_ERR_PREAUTH_REQUIRED wraz z informacją o typie szyfrowania i salt. Klient wyprowadza klucz z hasła i zabezpiecza znacznik czasu (PA-ENC-TIMESTAMP). KDC posiada odpowiadający mu klucz, utworzony przy ustawieniu hasła; weryfikuje integralność, czas i ograniczenia konta.

```mermaid
sequenceDiagram
 participant C as Windows / LSASS
 participant K as DC01 / KDC
 C->>K: AS-REQ (opcjonalne pierwsze żądanie)
 K-->>C: PREAUTH_REQUIRED (jeśli potrzebne)
 C->>K: AS-REQ + zaszyfrowany timestamp
 K-->>C: AS-REP (TGT + zaszyfrowana część odpowiedzi)
 Note over C: TGT i klucz sesyjny w cache
```

KDC wystawia TGT zaszyfrowany kluczem krbtgt. Klucz sesyjny klient–TGS występuje w bilecie oraz w osobnej części odpowiedzi dostępnej klientowi. Windows ustanawia token i sprawdza lokalne prawa logowania. Sam bilet nie gwarantuje prawa logowania interaktywnego.

## LAB

Na stacji domenowej, w zwykłej sesji testowej:

```powershell
whoami /user
whoami /groups
nltest /dsgetdc:bank.local
Resolve-DnsName -Type SRV _kerberos._tcp.bank.local
klist tgt
klist
w32tm /query /status
```

Na DC, przy włączonym audycie Kerberos i uprawnieniu do odczytu Security:

```powershell
Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4768,4771; StartTime=(Get-Date).AddMinutes(-15)} -MaxEvents 30
```

Oczekuj TGT dla krbtgt/BANK.LOCAL, jeśli logowanie rzeczywiście korzystało z Kerberosa. 4768 wskazuje żądanie TGT, 4771 niepowodzenie pre-authentication. Nie wywołuj serii błędnych logowań, aby uniknąć blokad.

## Interpretacja i mity

Logowanie offline może używać zapisanych poświadczeń bez nowego TGT. Windows Hello, smart card i FAST mogą zmienić szczegóły wymiany; opis dotyczy klasycznego logowania hasłem. TGT nie jest tokenem dostępu Windows ani biletem SQL.

Dalej: [klucze i kryptografia](02-TGTAndCryptography.md).

Źródła: [RFC 4120](https://www.rfc-editor.org/rfc/rfc4120), [Microsoft Kerberos](https://learn.microsoft.com/en-us/windows-server/security/kerberos/kerberos-authentication-overview).
