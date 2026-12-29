-- SQL SERVER | QUERY STORE | Investigații retrospective • 14–18
-- SSMS • SQL Server 2017+ • Numai citire
-- Selectează baza investigată în dropdown (în laborator PPM_Lab27).
-- Rulează separat fiecare bloc până la GO. Nu modifica politica de captură.
--
-- 14   Ce se colectează și cât se păstrează?
-- 15   Ce instrucțiuni au fost capturate?
-- 15B  Găsesc UPDATE-urile manuale din experimentul de blocking?
-- 16   Cât de des a rulat fiecare instrucțiune și cât a durat?
-- 17   Ce interogări au mai multe planuri?
-- 18   Care dintre planuri au statistici și cum se compară?
--
-- Query Store păstrează texte SQL, planuri și statistici agregate pe intervale.
-- Nu reconstruiește succesiunea BEGIN TRAN → UPDATE → ROLLBACK pe sesiune.
-- O execuție Regular poate aparține unei tranzacții anulate ulterior.
-- Pentru blocaje trecute, verifică și scriptul 12 din Extended Events.
-- Pentru o încărcare confirmată, verifică logul ETL și datele persistate.

-- 14 | Query Store Configuration Analysis
-- READ_WRITE = colectare activă conform politicii. READ_ONLY = verifică readonly_reason.
-- AUTO poate omite SQL ad-hoc rar sau ieftin în CPU. Retenția nu e garantată.
SELECT DB_NAME() AS database_name, desired_state_desc, actual_state_desc,
       readonly_reason, current_storage_size_mb, max_storage_size_mb,
       stale_query_threshold_days, query_capture_mode_desc,
       size_based_cleanup_mode_desc, interval_length_minutes,
       flush_interval_seconds, wait_stats_capture_mode_desc
FROM sys.database_query_store_options;
GO

-- 15 | Historical Query Inventory
-- object_id = 0 indică o interogare fără modul asociat. count_compiles numără
-- compilările. Pentru execuții vezi 16. Textul poate conține date sensibile.
SELECT q.query_id, q.object_id,
       OBJECT_SCHEMA_NAME(q.object_id) AS schema_name,
       OBJECT_NAME(q.object_id) AS object_name,
       q.initial_compile_start_time, q.last_execution_time,
       q.count_compiles, qt.query_sql_text
FROM sys.query_store_query AS q
JOIN sys.query_store_query_text AS qt ON qt.query_text_id = q.query_text_id
ORDER BY q.last_execution_time DESC;
GO

-- 15B | Diagnostic suplimentar • UPDATE-uri din laborator
-- Căutăm și SQL ad-hoc sau parametrizat, fără filtrul de proceduri din 16.
-- Nu cerem o valoare literală pentru EntryID. Verifică textul potrivirilor.
-- Un rezultat gol indică lipsa unei potriviri vizibile la momentul verificării.
-- Folosește fragmente separate pentru a evita potrivirea scriptului cu el însuși.
DECLARE @Verb nvarchar(10) = N'UP' + N'DATE';
DECLARE @Column nvarchar(128) = N'Actual' + N'EUR';
SELECT q.query_id, q.object_id, q.last_execution_time, qt.query_sql_text
FROM sys.query_store_query AS q
JOIN sys.query_store_query_text AS qt ON qt.query_text_id = q.query_text_id
WHERE UPPER(qt.query_sql_text) LIKE N'%'+@Verb+N'%'
  AND UPPER(qt.query_sql_text) LIKE N'%'+UPPER(@Column)+N'%'
ORDER BY q.last_execution_time DESC;
GO

-- 16 | Query Store Execution Statistics
-- 1 = numai procedurile laboratorului. 0 = toate interogările, inclusiv ad-hoc.
-- O linie pentru fiecare combinație interogare, plan și tip de finalizare.
-- Media este ponderată după numărul de execuții. Microsecunde / 1000 = ms.
-- Nu aduna execuțiile tuturor instrucțiunilor pentru a număra apelurile unei proceduri.
DECLARE @LabOnly bit = 1;
;WITH Stats AS (
    SELECT plan_id, execution_type_desc, SUM(count_executions) AS executions,
           MIN(first_execution_time) AS first_execution,
           MAX(last_execution_time) AS last_execution,
           SUM(avg_duration * count_executions) / NULLIF(SUM(count_executions),0) / 1000.0 AS avg_ms,
           MAX(max_duration) / 1000.0 AS max_ms,
           SUM(avg_cpu_time * count_executions) / NULLIF(SUM(count_executions),0) / 1000.0 AS avg_cpu_ms
    FROM sys.query_store_runtime_stats
    GROUP BY plan_id, execution_type_desc
)
SELECT OBJECT_SCHEMA_NAME(q.object_id) AS schema_name,
       OBJECT_NAME(q.object_id) AS module_name, q.query_id, p.plan_id,
       s.execution_type_desc, s.executions, s.first_execution, s.last_execution,
       s.avg_ms, s.max_ms, s.avg_cpu_ms, qt.query_sql_text
FROM sys.query_store_query AS q
JOIN sys.query_store_query_text AS qt ON qt.query_text_id = q.query_text_id
JOIN sys.query_store_plan AS p ON p.query_id = q.query_id
JOIN Stats AS s ON s.plan_id = p.plan_id
WHERE @LabOnly = 0 OR q.object_id IN
      (OBJECT_ID(N'dbo.Seed'), OBJECT_ID(N'dbo.Reload'), OBJECT_ID(N'dw.Publish'))
ORDER BY module_name, q.query_id, p.plan_id, s.execution_type_desc;
GO

-- 17 | Multiple Execution Plans Detection
-- Alege un query_id pentru 18. Mai multe planuri nu dovedesc o regresie.
;WITH Plans AS (
    SELECT query_id, COUNT(DISTINCT plan_id) AS plan_count
    FROM sys.query_store_plan
    GROUP BY query_id
    HAVING COUNT(DISTINCT plan_id) > 1
)
SELECT q.query_id, OBJECT_SCHEMA_NAME(q.object_id) AS schema_name,
       OBJECT_NAME(q.object_id) AS module_name, p.plan_count,
       q.count_compiles, q.last_execution_time, qt.query_sql_text
FROM Plans AS p
JOIN sys.query_store_query AS q ON q.query_id = p.query_id
JOIN sys.query_store_query_text AS qt ON qt.query_text_id = q.query_text_id
ORDER BY p.plan_count DESC, q.query_id;
GO

-- 18 | Execution Plan Comparison
-- În laborator, query_id 4 era INSERT-ul în ppm.Booking. ID-urile sunt locale bazei.
-- LEFT JOIN păstrează și planurile fără statistici. NULL nu dovedește zero execuții.
-- Click pe execution_plan în SSMS pentru XML. Compară volume și perioade similare.
DECLARE @QueryID bigint = 4;
;WITH Stats AS (
    SELECT rs.plan_id, rs.execution_type_desc, SUM(rs.count_executions) AS executions,
           SUM(rs.avg_duration * rs.count_executions)
             / NULLIF(SUM(rs.count_executions),0) / 1000.0 AS avg_ms,
           MAX(rs.max_duration) / 1000.0 AS max_ms
    FROM sys.query_store_runtime_stats AS rs
    JOIN sys.query_store_plan AS p ON p.plan_id = rs.plan_id
    WHERE p.query_id = @QueryID
    GROUP BY rs.plan_id, rs.execution_type_desc
)
SELECT p.query_id, p.plan_id, p.engine_version, p.compatibility_level,
       p.count_compiles, p.initial_compile_start_time, p.last_compile_start_time,
       p.last_execution_time, p.is_forced_plan, p.is_parallel_plan,
       s.execution_type_desc, s.executions, s.avg_ms, s.max_ms,
       TRY_CAST(p.query_plan AS xml) AS execution_plan
FROM sys.query_store_plan AS p
LEFT JOIN Stats AS s ON s.plan_id = p.plan_id
WHERE p.query_id = @QueryID
ORDER BY p.plan_id, s.execution_type_desc;
GO

-- Exemplul nostru: la 15 nu apărea niciun UPDATE în exportul de 69 de rânduri.
-- La 16 filtrul includea doar trei proceduri. La 17 intrau doar interogări cu
-- mai multe planuri. La 18 investigam un singur INSERT. În schimb, XE a păstrat
-- trei așteptări LCK_M_X. Acestea dovedesc așteptarea, nu un COMMIT.
