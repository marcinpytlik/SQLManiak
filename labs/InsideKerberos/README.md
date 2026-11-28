# Inside Kerberos — zrozumieć, a nie tylko skonfigurować

Seria dla DBA SQL Server, od logowania domenowego po delegację. Wszystkie przykłady są laboratoryjne; nie używaj kont uprzywilejowanych ani rzeczywistych danych produkcyjnych.

## Środowisko

- FIRMA.PL: fikcyjna domena AD DS, DC01 z DNS i KDC.
- DEWELOPER: Windows 11, SSMS, zwykłe konto FIRMA\KerberosLabUser.
- SQLA.firma.pl:1313 oraz SQLB.firma.pl:1313: SQL Server 2022 na osobnych hostach, statyczne porty TCP, oddzielne konta gMSA_SQL01$ i gMSA_SQL02$.
- RSAT Active Directory na stacji administracyjnej. Zaufane certyfikaty TLS dla SQL. Zsynchronizowany czas, DNS domenowy, dostęp do KDC i portów SQL.
- FCI jest rozszerzeniem: zastąp nazwy hostów nazwami wirtualnymi instancji, nie nazwami węzłów.
- Utworzenie domeny, gMSA i instalacja SQL są wymaganiami wstępnymi, nie automatyzujemy ich tutaj.

```mermaid
flowchart LR
 C[DEWELOPER / SSMS] --> A[SQL A :1313]
 A --> B[SQL B :1313]
 C <--> K[DC01 / KDC]
 A <--> K
```

## Odcinki

1. [Logowanie domenowe](01-DomainLogon.md)
2. [TGT i kryptografia](02-TGTAndCryptography.md)
3. [Uwierzytelnianie SQL Server](03-SQLServerAuthentication.md)
4. [Autoryzacja SQL Server](04-SQLServerAuthorization.md)
5. [Double Hop i KCD](05-DoubleHop.md)
6. [Diagnostyka](06-Troubleshooting.md)

## Zasady testów

Używaj odizolowanego labu, nie konta Domain Admin. Zapisuj stan SPN, delegacji, mapowań i uprawnień przed zmianami. Nie eksportuj biletów, haseł ani kluczy. Wyniki w tekstach są oczekiwaniami, nie pomiarami wykonanymi w działającej domenie. Skrypty wymagają weryfikacji w labie.

## Referencje

- [RFC 4120](https://www.rfc-editor.org/rfc/rfc4120)
- [RFC 3962](https://www.rfc-editor.org/rfc/rfc3962)
- [MS-SFU](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-sfu/)
- [Kerberos authentication overview](https://learn.microsoft.com/en-us/windows-server/security/kerberos/kerberos-authentication-overview)

Proponowane daty publikacji bloga: 5, 12, 19, 26 grudnia 2026 oraz 2 i 9 stycznia 2027, godz. 08:00 CET. Ten katalog zawiera polskie wersje robocze; publikacja Hugo i tłumaczenia EN/DE nie są częścią tego commitu.

## Phase 3 — samodzielne laboratoria

[Runbook laboratoryjny](LAB-RUNBOOK.md) opisuje kolejność wykonania, role, oczekiwane wyniki i rollback. Skrypty znajdują się w [scripts](scripts/). Nie uruchomiono ich jeszcze w rzeczywistej domenie.

## Rozszerzenie serii

- [07 — Application Identity](07-ApplicationIdentity.md): trzy modele uwierzytelniania aplikacji, pooling i audyt.
- [Diagnostyka tożsamości aplikacji](scripts/12-Inspect-ApplicationIdentity.sql).

- [08 — Impersonation and Delegation](08-ImpersonationAndDelegation.md): Protocol Transition, S4U i RBCD.
- [Diagnostyka delegacji AD](scripts/13-Inspect-Delegation.ps1) i [sesji SQL](scripts/14-Inspect-DelegatedSession.sql).

- [09 — Beyond Kerberos](09-BeyondKerberos.md): NTLM, Entra ID i tokeny.
- [Diagnostyka klienta](scripts/15-Inspect-Authentication.ps1) i [sesji SQL](scripts/16-Inspect-Authentication.sql).

- [10 — Authentication Lab](10-AuthenticationLab.md): [ASP.NET Core 10 lab](AuthenticationLab/README.md).
