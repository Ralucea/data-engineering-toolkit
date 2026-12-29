-- SQL SERVER  |  INVESTIGAȚII RETROSPECTIVE  |  EXTENDED EVENTS
-- Ghid de lucru în SSMS • Scripturile 07–13 • Numai citire
--
-- Dacă problema s-a terminat deja, începe cu 11. Verifică dacă fișierele
-- acoperă perioada, apoi rulează 12 pentru așteptări sau 13 pentru erori.
-- Dacă lipsesc date, verifică ce se colectează prin 07 și 08.
-- Pentru o privire în memoria sesiunii active, folosește 09 și 10.
--
-- Selectează câte o secțiune întreagă și apasă F5 pe instanța investigată.
-- Nu este necesar USE. Scripturile citesc la nivel de instanță. Nu creează
-- sesiuni XE, tabele temporare sau fișiere și nu modifică date sau configurări.
-- Pe SQL Server 2022+ unele interogări cer VIEW SERVER PERFORMANCE STATE.
-- Folosește doar accesul autorizat. Textul SQL și erorile pot conține date sensibile.
--
-- Extended Events (XE) înregistrează evenimente selectate. O sesiune XE definește
-- ce se captează (events), informațiile suplimentare (actions), filtrele
-- (predicates) și locul de stocare (targets). system_health are acoperire parțială.
-- ring_buffer = memorie temporară. event_file = fișiere .xel cu retenție limitată.
--
-- Exemplu din laborator pentru 12 și 13
-- 29 decembrie 2026, 14:10–14:25 la Viena = 13:10–13:25 UTC.
-- Înlocuiește cele două declarații de timp din secțiunea aleasă cu aceste linii.
-- DECLARE @FromUTC datetime2(7) = '2026-12-29T13:10:00';
-- DECLARE @ToUTC   datetime2(7) = '2026-12-29T13:25:00';
-- În exemplul nostru au fost trei așteptări LCK_M_X, în sesiunile 82 și 84.
-- Fișierele vechi pot fi deja rotite. Session ID se poate reutiliza.

-- 07 | Extended Events Sessions
-- Ce sesiuni XE există și care rulează acum?
-- startup_state = pornire automată configurată. create_time = pornirea curentă.
SELECT s.name AS session_name, s.startup_state, s.event_retention_mode_desc,
       s.max_memory AS max_memory_kb, s.max_dispatch_latency AS dispatch_ms,
       CASE WHEN x.name IS NULL THEN 'STOPPED' ELSE 'RUNNING' END AS session_status,
       x.create_time
FROM sys.server_event_sessions AS s
LEFT JOIN sys.dm_xe_sessions AS x ON x.name = s.name
ORDER BY s.name;
GO

-- 08 | Extended Events Configuration Analysis
-- Ce evenimente se colectează, cu ce filtre și unde ajung?
-- Grila 1 arată evenimentele și filtrele, grila 2 destinațiile.
DECLARE @Session sysname = N'system_health';
SELECT s.name AS session_name, e.package, e.name AS event_name,
       e.predicate AS filter_condition
FROM sys.server_event_sessions AS s
JOIN sys.server_event_session_events AS e ON e.event_session_id = s.event_session_id
WHERE s.name = @Session
ORDER BY e.name;

SELECT s.name AS session_name, t.name AS target_name, t.package
FROM sys.server_event_sessions AS s
JOIN sys.server_event_session_targets AS t ON t.event_session_id = s.event_session_id
WHERE s.name = @Session
ORDER BY t.name;
GO

-- 09 | Ring Buffer Analysis
-- Este complet XML-ul pe care îl putem analiza? truncated = 1 indică trunchiere.
-- Dacă toate valorile sunt NULL, verifică sesiunea și target-ul prin 07–08.
DECLARE @Buffer xml;
SELECT @Buffer = CAST(t.target_data AS xml)
FROM sys.dm_xe_sessions AS s
JOIN sys.dm_xe_session_targets AS t ON t.event_session_address = s.address
WHERE s.name = N'system_health' AND t.target_name = N'ring_buffer';

SELECT @Buffer.value('(/RingBufferTarget/@truncated)[1]', 'int') AS truncated,
       @Buffer.value('(/RingBufferTarget/@eventCount)[1]', 'bigint') AS buffer_count,
       @Buffer.value('count(/RingBufferTarget/event)', 'int') AS visible_in_xml,
       @Buffer.value('(/RingBufferTarget/@droppedCount)[1]', 'bigint') AS dropped_count;
-- Opțional, pentru deschidere manuală în SSMS, elimină comentariul de pe linia următoare.
-- SELECT @Buffer AS event_xml;
GO

-- 10 | XML Parsing
-- Ce interval văd pentru fiecare tip de eveniment disponibil în memoria XE?
-- .nodes() produce rânduri. .value() extrage atribute. Grupăm coloanele rezultate.
-- XML-ul se citește o singură dată în variabilă. Nu se creează #temp.
DECLARE @Buffer xml;
SELECT @Buffer = CAST(t.target_data AS xml)
FROM sys.dm_xe_sessions AS s
JOIN sys.dm_xe_session_targets AS t ON t.event_session_address = s.address
WHERE s.name = N'system_health' AND t.target_name = N'ring_buffer';

;WITH ParsedEvents AS (
    SELECT n.e.value('(@name)[1]', 'nvarchar(200)') AS event_name,
           n.e.value('(@timestamp)[1]', 'datetime2(7)') AS event_utc
    FROM @Buffer.nodes('/RingBufferTarget/event') AS n(e)
)
SELECT event_name, COUNT_BIG(*) AS event_count,
       MIN(event_utc) AS first_event_utc, MAX(event_utc) AS last_event_utc
FROM ParsedEvents
GROUP BY event_name
ORDER BY last_event_utc DESC;
GO

-- 11 | Extended Events File Analysis  •  Începe aici pentru un incident trecut
-- Ce istoric avem pe disc? Verifică rândurile wait_info și error_reported.
-- MIN și MAX arată limitele observate, fără să garanteze acoperirea continuă.
-- 11–13 caută în directorul implicit al instanței. Dacă target-ul este în altă
-- locație, înlocuiește masca cu calea de pe server, păstrând wildcard-ul.
-- Citirea multor fișiere poate consuma I/O chiar dacă SQL-ul este read-only.
SELECT object_name AS event_name, COUNT_BIG(*) AS event_count,
       MIN(timestamp_utc) AS first_event_utc, MAX(timestamp_utc) AS last_event_utc
FROM sys.fn_xe_file_target_read_file(N'system_health*.xel', NULL, NULL, NULL)
GROUP BY object_name
ORDER BY last_event_utc DESC;
GO

-- 12 | Historical Wait Analysis
-- Cine a așteptat, cât și pentru ce? Implicit, ultimele 24 de ore în UTC.
-- LCK_M_X = așteptare pentru lock exclusiv. Pentru opcode End, ora este
-- sfârșitul așteptării. Durata în secunde se referă la acea așteptare.
-- session_id identifică sesiunea care a așteptat. Root blockerul poate lipsi.
-- sql_text poate conține întregul batch. Verifică event_xml pentru context.
DECLARE @ToUTC datetime2(7) = SYSUTCDATETIME();
DECLARE @FromUTC datetime2(7) = DATEADD(hour, -24, @ToUTC);

;WITH Events AS (
    SELECT timestamp_utc, CAST(event_data AS xml) AS x
    FROM sys.fn_xe_file_target_read_file(N'system_health*.xel', NULL, NULL, NULL)
    WHERE object_name = N'wait_info'
      AND timestamp_utc >= @FromUTC
      AND timestamp_utc < @ToUTC
)
SELECT timestamp_utc,
       x.value('(/event/data[@name="wait_type"]/text)[1]', 'nvarchar(100)') AS wait_type,
       x.value('(/event/data[@name="opcode"]/text)[1]', 'nvarchar(30)') AS opcode,
       x.value('(/event/data[@name="duration"]/value)[1]', 'bigint') / 1000.0 AS duration_seconds,
       x.value('(/event/data[@name="signal_duration"]/value)[1]', 'bigint') AS signal_duration_ms,
       x.value('(/event/action[@name="session_id"]/value)[1]', 'int') AS session_id,
       x.value('(/event/action[@name="sql_text"]/value)[1]', 'nvarchar(max)') AS sql_text,
       x AS event_xml
FROM Events
ORDER BY timestamp_utc DESC;
GO

-- 13 | Historical Error Analysis
-- Ce erori a înregistrat system_health? Implicit, ultimele 24 de ore în UTC.
-- Citește întâi error_number, severity și error_message. Corelează apoi ora
-- cu job history, SSISDB sau logul încărcării. Un rezultat gol nu exclude o eroare.
DECLARE @ToUTC datetime2(7) = SYSUTCDATETIME();
DECLARE @FromUTC datetime2(7) = DATEADD(hour, -24, @ToUTC);

;WITH Events AS (
    SELECT timestamp_utc, CAST(event_data AS xml) AS x
    FROM sys.fn_xe_file_target_read_file(N'system_health*.xel', NULL, NULL, NULL)
    WHERE object_name = N'error_reported'
      AND timestamp_utc >= @FromUTC
      AND timestamp_utc < @ToUTC
)
SELECT timestamp_utc,
       x.value('(/event/data[@name="error_number"]/value)[1]', 'int') AS error_number,
       x.value('(/event/data[@name="severity"]/value)[1]', 'int') AS severity,
       x.value('(/event/data[@name="message"]/value)[1]', 'nvarchar(max)') AS error_message,
       x.value('(/event/action[@name="session_id"]/value)[1]', 'int') AS session_id,
       x.value('(/event/action[@name="sql_text"]/value)[1]', 'nvarchar(max)') AS sql_text,
       x AS event_xml
FROM Events
ORDER BY timestamp_utc DESC;
GO

-- Dacă lipsește un eveniment, verifică ora UTC, filtrele, retenția și instanța.
-- NULL la sql_text sau session_id poate însemna că informația nu a fost capturată.
-- Notează separat ce confirmă evenimentele și ce rămâne ipoteză.
