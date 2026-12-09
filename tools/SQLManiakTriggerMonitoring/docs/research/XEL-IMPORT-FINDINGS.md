# Import XEL — wyniki i kontrakt
## Dowody
330 zdarzeń w 108 blokach; 52 bloki wielozdarzeniowe, maks. 61, średnia 3.055555. Jeden rekord na (file_name,file_offset) oznaczałby pominięcie 222 rekordów. Offset 114688 zawiera 61 zdarzeń; 610304 zawiera 30. Checkpoint w starszym pliku na 704512 zwrócił najpierw 708608, potem 712704 i kolejny plik. SHA2_256 + plik + offset + timestamp nie wykazał duplikatów, ale nie jest dowodem unikalności. Zdarzenia identyczne treściowo zachowujemy.

## Algorytm (projekt Phase 04)
1. Serializacja importera per źródło (sp_getapplock, sprawdzony kod powrotu). Wczytaj checkpoint.
2. Zweryfikuj dostępność pliku checkpointu, generację źródła i stan sesji. Brak pliku lub niezgodność oznacza MonitoringGap, nie cichy reset.
3. Odczytaj TVF z initial_file_name i initial_offset; materializuj bez filtra czasu i bez TOP tnącego blok. Ograniczenia wielkości partii stosuj dopiero do kompletnych bloków.
4. Ustal deterministyczną kolejność plików zgodną z generacją/formatem nazwy, nie zakładaj kolejności timestampów. Zachowaj wszystkie rekordy bloku.
5. W jednej transakcji zapisz rejestr bloku, wszystkie raw events i checkpoint. Unikalność bloku per źródło/generacja/plik/offset. W razie błędu rollback całości; brak częściowego checkpointu. Nie deduplikuj zdarzeń według samego hasha.
6. Przy retry sprawdź stan zatwierdzonego bloku. Rozbieżność zawartości lub liczności oznacza błąd/gap. Nie nadpisuj historii.
7. Testy: replay, rollback, przerwanie między etapami, dwa importery, rollover, brak pliku, zmiana generacji, active-file append i kompletność ostatniego bloku.

## Reprodukcja filtra
```sql
DECLARE @Since datetime2(7)='2026-12-09T19:33:00';
SELECT file_name,file_offset,object_name,timestamp_utc,event_data
INTO #XeEvents
FROM sys.fn_xe_file_target_read_file(N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',NULL,NULL,NULL);
SELECT COUNT_BIG(*) FROM #XeEvents WHERE timestamp_utc>=@Since;
SELECT COUNT_BIG(*) FROM sys.fn_xe_file_target_read_file(N'/var/opt/mssql/log/TriggerMonitoringLabXE*.xel',NULL,NULL,NULL) WHERE timestamp_utc>=@Since;
```
LAB: 20 vs 0, total 334. Obejście: materializacja. Nie przesądzamy przyczyny. Import produkcyjny używa checkpointu, nie czasu jako kursora.
