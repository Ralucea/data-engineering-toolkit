01 – Sessions and Active Requests
DMV-uri: sys.dm_exec_sessions, sys.dm_exec_requests

Purpose: Provides an overview of connected user sessions and their currently executing requests.

Permite identificarea:
- Utilizatorilor și aplicațiilor conectate.
- Sesiunilor active și inactive.
- Tranzacțiilor deschise.
- Comenzilor aflate în execuție.
- Motivelor de așteptare și sesiunilor blocante.
Important: LEFT JOIN permite identificarea inclusiv a sesiunilor sleeping cu tranzacții deschise.



SELECT
    s.session_id,
    s.status AS session_status,
    s.login_name,
    s.host_name,
    s.program_name,
    s.open_transaction_count,
    s.last_request_start_time,
    s.last_request_end_time,

    r.request_id,
    r.status AS request_status,
    r.command,
    r.start_time,
    r.wait_type,
    r.blocking_session_id

FROM sys.dm_exec_sessions s

LEFT JOIN sys.dm_exec_requests r
    ON s.session_id = r.session_id

WHERE s.is_user_process = 1
ORDER BY s.session_id;


02 – Last Submitted SQL Statement
DMV/DMF: sys.dm_exec_sessions, sys.dm_exec_input_buffer

Purpose: Retrieves the last SQL batch submitted by each session, including idle sessions.

Permite identificarea:
- Ultimului batch transmis de client.
- Instrucțiunilor executate de sesiuni sleeping.
- Cauzei potențiale a unui blocking.
- Tranzacțiilor posibil abandonate.
Limitare: ultima comandă transmisă nu este obligatoriu cea care a dobândit lock-ul.

SELECT
    s.session_id,
    s.status,
    s.login_name,
    s.host_name,
    s.program_name,
    s.open_transaction_count,
    s.last_request_start_time,
    s.last_request_end_time,
    ib.event_info AS last_submitted_sql
FROM sys.dm_exec_sessions s

OUTER APPLY sys.dm_exec_input_buffer(
    s.session_id, NULL
) ib

WHERE s.session_id IN (53, 54);



03 – Lock and Resource Analysis
DMV: sys.dm_tran_locks

Purpose: Identifies locks currently held or requested by SQL Server sessions and the associated resources.

Permite identificarea:
- Resurselor blocate.
- Tipurilor de lock – S, X, U, IX, IS etc.
- Lock-urilor acordate și celor aflate în așteptare.
- Nivelului de blocare – database, object, page, key, transaction.
- Proprietarului lock-ului.


SELECT
    l.request_session_id AS session_id,
    DB_NAME(l.resource_database_id) AS database_name,
    l.resource_type,
    l.resource_description,
    l.resource_associated_entity_id,
    l.request_mode,
    l.request_status,
    l.request_owner_type

FROM sys.dm_tran_locks l

WHERE l.request_session_id IN (53, 54)

ORDER BY
    l.request_session_id,
    l.resource_type;



04 – Lock Resource Resolution
DMV: sys.dm_tran_locks
Catalog Views: sys.partitions, sys.indexes

Purpose: Resolves internal lock resource identifiers into physical database objects, indexes and partitions to identify the exact resources involved in blocking.

Permite identificarea:

Schemei și numelui obiectului afectat.
Indexului implicat în blocaj.
Tipului de index (CLUSTERED, NONCLUSTERED, HEAP).
Partiției afectate.
Granularității lock-ului (OBJECT, PAGE, KEY, RID, HOBT).
Tipului de lock solicitat sau acordat.
Sesiunilor care dețin sau așteaptă lock-uri.
Technical details
resource_associated_entity_id – identificatorul intern al entității asociate resursei.
Pentru OBJECT, identificatorul corespunde direct unui object_id.
Pentru KEY, RID, HOBT și, când este disponibil, PAGE, identificatorul permite asocierea cu sys.partitions.hobt_id.
HoBT – Heap or B-Tree.
sys.partitions – permite identificarea obiectului, indexului și partiției.
sys.indexes – permite identificarea numelui și tipului indexului.
DB_ID() – limitează analiza la baza de date curentă.
USE PPM_Lab27;

SELECT
    l.request_session_id AS session_id,
    DB_NAME(l.resource_database_id) AS database_name,
    l.resource_type,
    l.resource_description,

    OBJECT_SCHEMA_NAME(
        CASE
            WHEN l.resource_type = 'OBJECT'
            THEN l.resource_associated_entity_id
            ELSE p.object_id
        END
    ) AS schema_name,

    OBJECT_NAME(
        CASE
            WHEN l.resource_type = 'OBJECT'
            THEN l.resource_associated_entity_id
            ELSE p.object_id
        END
    ) AS object_name,

    i.name AS index_name,
    i.type_desc AS index_type,
    p.partition_number,

    l.request_mode,
    l.request_status,
    l.request_owner_type

FROM sys.dm_tran_locks l

LEFT JOIN sys.partitions p
    ON l.resource_associated_entity_id = p.hobt_id
    AND l.resource_type IN ('KEY', 'PAGE', 'RID', 'HOBT')

LEFT JOIN sys.indexes i
    ON p.object_id = i.object_id
    AND p.index_id = i.index_id

WHERE l.request_session_id IN (79, 82)
  AND l.resource_database_id = DB_ID()

ORDER BY
    l.request_session_id,
    l.resource_type;

Limitări:

Nu identifică direct valoarea business a cheii blocate (de exemplu EntryID = 10101).
Pentru anumite resurse, informațiile despre obiect și index pot fi NULL.
Returnează situația curentă, fără istoric.
ID-urile sesiunilor trebuie adaptate investigației.



05 – Blocking Chain & Root Blocker
DMV-uri: sys.dm_exec_sessions, sys.dm_exec_requests

Purpose: Identifies blocking chains recursively, starting from the root blocking session and following all directly and indirectly blocked sessions.

Permite identificarea:
- Root blockerului.
- Sesiunilor blocate direct și indirect.
- Adâncimii lanțului de blocaje.
- Tranzacțiilor deschise.
- Timpului de așteptare.
- Ultimului batch transmis de fiecare sesiune.

WITH BlockingTree AS
(
    -- Anchor: root blockers
    SELECT
        s.session_id,
        CAST(NULL AS SMALLINT) AS blocking_session_id,
        s.session_id AS root_blocker,
        0 AS depth,
        CAST(
            s.session_id AS VARCHAR(MAX)
        ) AS blocking_path

    FROM sys.dm_exec_sessions s

    WHERE s.is_user_process = 1

      AND EXISTS
      (
          SELECT 1
          FROM sys.dm_exec_requests r
          WHERE r.blocking_session_id = s.session_id
      )

      AND NOT EXISTS
      (
          SELECT 1
          FROM sys.dm_exec_requests r
          WHERE r.session_id = s.session_id
            AND r.blocking_session_id > 0
      )

    UNION ALL

    -- Recursive member
    SELECT
        r.session_id,
        r.blocking_session_id,
        b.root_blocker,
        b.depth + 1,

        CAST(
            b.blocking_path + ' -> ' +
            CAST(r.session_id AS VARCHAR(11))
            AS VARCHAR(MAX)
        )

    FROM BlockingTree b

    JOIN sys.dm_exec_requests r
        ON r.blocking_session_id = b.session_id
)

SELECT
    b.root_blocker,
    b.depth,
    b.blocking_path,
    b.session_id,
    b.blocking_session_id,

    s.login_name,
    s.host_name,
    s.program_name,
    s.status AS session_status,
    s.open_transaction_count,

    r.status AS request_status,
    r.command,
    r.wait_type,
    r.wait_time / 1000.0 AS wait_seconds,
    r.wait_resource,

    ib.event_info AS last_submitted_sql

FROM BlockingTree b

JOIN sys.dm_exec_sessions s
    ON b.session_id = s.session_id

LEFT JOIN sys.dm_exec_requests r
    ON b.session_id = r.session_id

OUTER APPLY sys.dm_exec_input_buffer(
    b.session_id, NULL
) ib

ORDER BY
    b.root_blocker,
    b.depth,
    b.session_id


06 – Blocking Sessions SQL Text
DMV-uri:
- sys.dm_exec_sessions
- sys.dm_exec_requests
- sys.dm_exec_connections
DMF-uri:
- sys.dm_exec_sql_text
- sys.dm_exec_input_buffer
Purpose: Retrieves the currently executing SQL statement, the complete SQL batch or stored procedure definition, and the last command submitted by the client for selected sessions, including sleeping sessions.
Permite identificarea:
- Instrucțiunii SQL aflate efectiv în execuție.
- Instrucțiunii SQL care așteaptă eliberarea unei resurse.
- Codului complet al batch-ului sau al procedurii stocate, dacă este disponibil.
- Schemei și numelui procedurii executate.
- Ultimei comenzi transmise de client, inclusiv pentru sesiuni sleeping.
- Tranzacțiilor deschise.
- Sesiunii blocante și resursei așteptate.
- Tipului de așteptare (wait type).


 SELECT
    s.session_id,
    r.blocking_session_id,
    s.status AS session_status,
    r.status AS request_status,
    s.open_transaction_count,

    DB_NAME(r.database_id) AS database_name,

    OBJECT_SCHEMA_NAME(t.objectid, t.dbid) AS schema_name,
    OBJECT_NAME(t.objectid, t.dbid) AS procedure_name,

    r.command,
    r.wait_type,
    r.wait_resource,

    -- Current SQL statement
    CASE
        WHEN r.statement_start_offset >= 0
        THEN SUBSTRING(
            t.text,
            (r.statement_start_offset / 2) + 1,
            (
                (
                    CASE
                        WHEN r.statement_end_offset = -1
                        THEN DATALENGTH(t.text)
                        ELSE r.statement_end_offset
                    END
                    - r.statement_start_offset
                ) / 2
            ) + 1
        )
    END AS current_statement,

    -- Full SQL text
    t.text AS full_sql_text,

    -- Last command submitted by client
    ib.event_info AS last_submitted_sql

FROM sys.dm_exec_sessions s

LEFT JOIN sys.dm_exec_requests r
    ON s.session_id = r.session_id

LEFT JOIN sys.dm_exec_connections c
    ON s.session_id = c.session_id

OUTER APPLY sys.dm_exec_sql_text(
    COALESCE(r.sql_handle, c.most_recent_sql_handle)
) t

OUTER APPLY sys.dm_exec_input_buffer(
    s.session_id, NULL
) ib

WHERE s.session_id IN (79, 82, 84)

ORDER BY s.session_id;


Ordinea investigației în producție
Script	Întrebarea la care răspunde
01 – Sessions and Requests	Cine blochează pe cine?
02 – Input Buffer	Ce a executat blockerul?
03 – Transaction Locks	Ce resursă este blocată și cu ce tip de lock?
04 – Lock Resource Resolution	Ce tabelă, index și partiție corespund resursei blocate?
05 – Blocking Chain & Root Blocker	Cine este cauza inițială a întregului lanț de blocaje?
06 – Blocking Sessions SQL Text	Ce cod SQL execută sesiunile implicate și la ce instrucțiune exactă s-au blocat?

