# State machine i polityka 60 minut
## Wymiary
Stan: ENABLED, DISABLED, UNKNOWN, MISSING. Pewność ciągłości: CONFIRMED, UNCERTAIN. MISSING tylko przy potwierdzonym braku obiektu i wystarczających uprawnieniach. UNKNOWN obejmuje timeout, brak dostępu lub niedostępną bazę.

Czasy UTC: EventTimeUTC (instrukcja), FirstObservedDisabledUTC (pierwsza wiarygodna obserwacja), ConfirmedDisabledSinceUTC (początek wiarygodnie wykazanego okresu, nullable). Ostatnia obserwacja i watermark dowodów przechowywane oddzielnie. Nie używać modify_date jako zegara.

| Przejście | Działanie |
|---|---|
| ENABLED -> DISABLED | otwórz incydent |
| DISABLED -> DISABLED | zachowaj początek; oceniaj ciągłość, nie resetuj na powtórnym DISABLE |
| DISABLED -> ENABLED | zamknij incydent, opcjonalny recovery alert |
| ENABLED -> ENABLED | bez zmiany incydentu |
| dowolny -> UNKNOWN | zapisz lukę, zachowaj historię, alert techniczny |
| dowolny -> MISSING | alert braku obiektu, nie oznaczaj jako ENABLED |
| zmiana generacji obiektu | zamknij stary jako replaced, nowy baseline |

XE DISABLE/ENABLE/ALTER to kandydaci. Rolled back nie zmienia zatwierdzonego stanu. Niejednoznaczny ENABLE pomiędzy pollami narusza pewność, dopóki nie rozstrzygnięto wyniku. Nie utożsamiać kolejności timestampów z kolejnością commit. Nie wolno oznaczać ciągłości jako CONFIRMED jedynie na podstawie dwóch snapshotów. Przy pierwszym odczycie disabled rzeczywisty początek może być nieznany.

## Stan implementacji 0014
PollTrigger tworzy tylko CONTINUITY_UNCERTAIN po progu i aktualnym DISABLED. UNKNOWN zachowuje incydent tej samej generacji, MISSING zamyka jako REMOVED; explicit replacement zamyka stary incydent. Recovery tylko po wcześniejszym ostrzeżeniu progowym i jeśli włączony. Wszystkie alerty zapisują się do outbox; brak dowodu ciągłości. Poniższy opis CONFIRMED jest docelową polityką, nie zaimplementowanym przepływem.

## Alert
Jeśli aktualny stan DISABLED, ciągłość potwierdzona, wiarygodny początek nie jest NULL i DATEADD(minute,60,ConfirmedDisabledSinceUTC)<=SYSUTCDATETIME(), utwórz jeden alert incydentu. Brak pewności: osobny CONTINUITY_UNCERTAIN / obserwowane wyłączenie >=60 min z jawnym zastrzeżeniem, nie potwierdzony alert ciągłości. Polityka docelowa do zatwierdzenia: czy wysyłać ten drugi alert domyślnie. Nie dopuścić do cichego braku ostrzeżenia przy trwałej niepewności.

Próg jest minimum, nie SLA dokładnie 60:00; dochodzi polling, lag XE i mail. AlertHistory i outbox zapisane atomowo z decyzją. Retry nie tworzy drugiego logicznego alertu. Testować 59:59, 60:00, repeated disable, rollback obu kierunków, szybkie enable/disable, restart, braki danych, wymianę obiektu.
