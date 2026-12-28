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


Ordinea investigației în producție
Script	Întrebarea la care răspunde
01 – Sessions and Requests	Cine blochează pe cine?
02 – Input Buffer	Ce a executat blockerul?
03 – Transaction Locks	Ce resursă este blocată și cu ce tip de lock?
Toate trei sunt read-only, cu rezultate în timp real.

