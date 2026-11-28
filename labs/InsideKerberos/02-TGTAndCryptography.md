# Inside Kerberos #2 — Skąd AD zna klucz użytkownika?

Gdy administrator ustawia hasło, DC wyprowadza klucze długoterminowe konta. Przy następnym logowaniu klient wykonuje odpowiadające wyprowadzenie z hasła i parametrów przekazanych przez KDC. Nie musi pobierać sekretu z AD.

## Pięć kluczy

| Klucz | Rola |
|---|---|
| Użytkownika | Pre-authentication i ochrona części AS-REP w klasycznym scenariuszu hasłowym |
| krbtgt | Ochrona zaszyfrowanej części TGT |
| Klient–TGS | Uwierzytelniacz TGS-REQ i ochrona odpowiedzi TGS (lub jej podkluczem) |
| Konta usługi SQL | Ochrona zaszyfrowanej części Service Ticket |
| Klient–SQL | Uwierzytelniacz AP-REQ i wzajemne uwierzytelnienie |

```mermaid
flowchart TD
 P[Hasło + salt + parametry] --> S[String-to-Key]
 S --> U[Klucz długoterminowy użytkownika]
 U --> R[Odszyfrowanie części AS-REP]
 R --> K[Klucz sesyjny klient–TGS]
 T[TGT] --> X[Odszyfrowuje wyłącznie uprawniony KDC]
```

Klasyczne AES Kerberos z RFC 3962 używa PBKDF2-HMAC-SHA1 i dodatkowego wyprowadzenia klucza; domyślna liczba iteracji to 4096. Salt zależy od principal i historii konta, dlatego nie należy go zgadywać. NT hash i klucze AES nie są tym samym. AD przechowuje chronione pochodne, m.in. w supplementalCredentials; nie odczytujemy tych sekretów w labie.

Bilet zawiera tożsamość klienta, czas, klucz sesyjny i dane autoryzacyjne, takie jak PAC. Nazwa usługi i typ szyfrowania są również reprezentowane w zewnętrznej strukturze biletu. Klient nie odszyfrowuje zaszyfrowanej części TGT.

## LAB: obserwacja bez eksportowania sekretów

```powershell
klist tgt
klist
Get-ADUser KerberosLabUser -Properties pwdLastSet,msDS-KeyVersionNumber,msDS-SupportedEncryptionTypes |
    Select-Object Name,pwdLastSet,msDS-KeyVersionNumber,msDS-SupportedEncryptionTypes
```

Odczyt AD wymaga modułu ActiveDirectory i odpowiednich praw. Porównaj czas rozpoczęcia, końca i odnowienia biletu, flagi oraz typ szyfrowania. Nie publikuj surowych zrzutów zawierających dane domeny. Domyślna polityka TGT to zwykle 10 godzin ważności i 7 dni odnawiania, ale sprawdź politykę domeny. KVNO zmienia się wraz z rotacją klucza; zmiana hasła nie unieważnia automatycznie każdego istniejącego biletu.

## Wniosek

Klucz sesyjny jest nowym sekretem ustanowionym przez KDC. Klucz długoterminowy chroni bilet lub odpowiedź. Kerberos nie zastępuje TLS dla komunikacji TDS.

Dalej: [SSMS i Service Ticket](03-SQLServerAuthentication.md).

Źródła: [RFC 3962](https://www.rfc-editor.org/rfc/rfc3962), [RFC 4120](https://www.rfc-editor.org/rfc/rfc4120), [MS-KILE](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-kile/).
