-- PPM LAB | SQL SERVER | INVENTAR, DEBUGGING ȘI LINEAGE
-- În SSMS deschide New Query. Copiază o secțiune completă, inclusiv USE și GO, apoi F5.
-- Secțiunile sunt independente și doar citesc date. Nu rulează Seed sau Reload.
-- Pentru altă bază schimbă USE și numele specifice laboratorului înainte de execuție.
-- Lucrează în baza autorizată. Unele DMV-uri necesită permisiuni de server.
-- Vizibilitatea metadatelor depinde de drepturi. Modulele invalide pot da erori la CROSS APPLY.
-- Grafurile urmăresc obiecte locale. SQL dinamic și referințe externe pot lipsi.
-- READ/WRITE indică acces posibil. Confirmă filtrele, validările și mapping-ul în cod.
-- În grafurile de acces, EXECUTE este exclus. Fiecare rând reprezintă o cale.
-- Pe baze mari începe cu o singură rădăcină și @MaxDepth mic. Căile pot crește exponențial.
-- În laboratorul inițial: 25 căi tehnice, 173 căi de acces cu Seed, 36 fără Seed.
-- CUPRINS
-- 01  Contextul conexiunii
-- 02  Inventar de obiecte, inclusiv constraints
-- 03  Tabele, coloane și tipuri
-- 04  Relații fizice prin foreign keys
-- 05  Definiții SQL pentru toate modulele
-- 06  Dependențe statice directe
-- 07  Dependențe individuale în ambele sensuri și coloane
-- 08  Matrice READ / WRITE / EXECUTE pentru proceduri și views
-- 09  Dependențe la nivel de coloană pentru toate modulele P și V
-- 10  Impact tehnic pentru dw.Cost
-- 11  Impact tehnic pentru întreaga bază
-- 12  Lineage parțial pentru întreaga bază, inclusiv Seed
-- 13  Lineage operațional fără Seed
-- 14  Lineage din ppm.Booking fără Seed
-- 15  Pornirea instanței și planurile din cache
-- 16  Statistici de execuție pentru proceduri
-- 17  RunLog și reconcilierea Actual vs Budget în laborator

-- ================================================================
-- 01  Contextul conexiunii
-- ================================================================
USE [PPM_Lab27];
GO
SELECT @@SERVERNAME AS server_name, DB_NAME() AS database_name,
       DB_ID() AS database_id, SYSDATETIME() AS local_time, SYSUTCDATETIME() AS utc_time;
GO

-- ================================================================
-- 02  Inventar de obiecte, inclusiv constraints
-- ================================================================
USE [PPM_Lab27];
GO
-- modify_date nu indică data ultimei încărcări.
SELECT s.name AS schema_name, o.name AS object_name, o.type_desc,
       o.create_date, o.modify_date
FROM sys.objects o
JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE o.is_ms_shipped = 0
ORDER BY s.name, o.type_desc, o.name;
GO

-- ================================================================
-- 03  Tabele, coloane și tipuri
-- ================================================================
USE [PPM_Lab27];
GO
SELECT SCHEMA_NAME(t.schema_id) AS schema_name, t.name AS table_name,
       c.column_id, c.name AS column_name, TYPE_NAME(c.user_type_id) AS data_type,
       c.max_length AS max_bytes, c.precision, c.scale, c.is_nullable, c.is_identity
FROM sys.tables t JOIN sys.columns c ON t.object_id = c.object_id
WHERE t.is_ms_shipped = 0
ORDER BY 1,2,3;
GO

-- ================================================================
-- 04  Relații fizice prin foreign keys
-- ================================================================
USE [PPM_Lab27];
GO
SELECT fk.name AS constraint_name, f.constraint_column_id AS position,
       OBJECT_SCHEMA_NAME(f.parent_object_id) AS source_schema,
       OBJECT_NAME(f.parent_object_id) AS source_table, pc.name AS source_column,
       OBJECT_SCHEMA_NAME(f.referenced_object_id) AS target_schema,
       OBJECT_NAME(f.referenced_object_id) AS target_table, rc.name AS target_column,
       fk.is_disabled, fk.is_not_trusted
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns f ON fk.object_id = f.constraint_object_id
JOIN sys.columns pc ON pc.object_id = f.parent_object_id AND pc.column_id = f.parent_column_id
JOIN sys.columns rc ON rc.object_id = f.referenced_object_id AND rc.column_id = f.referenced_column_id
ORDER BY 3,4,1,2;
GO

-- ================================================================
-- 05  Definiții SQL pentru toate modulele
-- ================================================================
USE [PPM_Lab27];
GO
SELECT s.name AS schema_name, o.name AS object_name, o.type_desc, m.definition
FROM sys.sql_modules m JOIN sys.objects o ON o.object_id = m.object_id
JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE o.is_ms_shipped = 0 ORDER BY 1,2;
-- Pentru un singur obiect
SELECT OBJECT_DEFINITION(OBJECT_ID(N'dw.Publish')) AS definition;
GO

-- ================================================================
-- 06  Dependențe statice directe
-- ================================================================
USE [PPM_Lab27];
GO
SELECT DISTINCT OBJECT_SCHEMA_NAME(d.referencing_id) AS referencing_schema,
       o.name AS referencing_object, o.type_desc AS object_type,
       d.referenced_server_name, d.referenced_database_name,
       d.referenced_schema_name, d.referenced_entity_name, d.referenced_id
FROM sys.sql_expression_dependencies d JOIN sys.objects o ON d.referencing_id = o.object_id
WHERE o.is_ms_shipped = 0 ORDER BY 1,2,6,7;
GO

-- ================================================================
-- 07  Dependențe individuale în ambele sensuri și coloane
-- ================================================================
USE [PPM_Lab27];
GO
-- Cine referențiază view-ul?
SELECT * FROM sys.dm_sql_referencing_entities(N'bi.Actual', 'OBJECT');
-- Ce referențiază view-ul?
SELECT * FROM sys.dm_sql_referenced_entities(N'bi.Actual', 'OBJECT');
-- NULL în referenced_minor_name indică nivelul obiectului.
SELECT referenced_schema_name, referenced_entity_name, referenced_minor_name,
       is_selected, is_updated, is_select_all, is_insert_all
FROM sys.dm_sql_referenced_entities(N'dw.Publish', 'OBJECT');
GO

-- ================================================================
-- 08  Matrice READ / WRITE / EXECUTE pentru proceduri și views
-- ================================================================
USE [PPM_Lab27];
GO
-- EXECUTE este dedus din tipul obiectului. Verifică definiția pentru confirmare.
;WITH ObjectAccess AS (
SELECT o.object_id AS module_id, s.name AS schema_name, o.name AS object_name,
       o.type_desc AS object_type, d.referenced_id, d.referenced_schema_name,
       d.referenced_entity_name, r.type_desc AS referenced_type,
       d.referenced_minor_name, d.is_selected, d.is_updated, d.is_select_all, d.is_insert_all,
       CASE WHEN d.is_selected=1 OR d.is_select_all=1 THEN 1 ELSE 0 END AS is_read,
       CASE WHEN d.is_updated=1 OR d.is_insert_all=1 THEN 1 ELSE 0 END AS is_write,
       r.type AS ref_type
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
CROSS APPLY sys.dm_sql_referenced_entities(
    QUOTENAME(s.name)+N'.'+QUOTENAME(o.name), 'OBJECT') d
LEFT JOIN sys.objects r ON d.referenced_id=r.object_id AND d.referenced_class=1
WHERE o.is_ms_shipped=0 AND o.type IN ('P','V')
)
SELECT schema_name, object_name, object_type, referenced_schema_name,
       referenced_entity_name, referenced_type, is_selected, is_updated,
       is_select_all, is_insert_all,
       CASE WHEN ref_type IN ('P','PC') THEN 'EXECUTE'
            WHEN is_read=1 AND is_write=1 THEN 'READ/WRITE'
            WHEN is_read=1 THEN 'READ'
            WHEN is_write=1 THEN 'WRITE' ELSE 'OTHER' END AS access_type
FROM ObjectAccess WHERE referenced_minor_name IS NULL ORDER BY 1,2,4,5;
GO

-- ================================================================
-- 09  Dependențe la nivel de coloană pentru toate modulele P și V
-- ================================================================
USE [PPM_Lab27];
GO
SELECT o.object_id AS module_id, s.name AS schema_name, o.name AS object_name,
       o.type_desc AS object_type, d.referenced_id, d.referenced_schema_name,
       d.referenced_entity_name, r.type_desc AS referenced_type,
       d.referenced_minor_name, d.is_selected, d.is_updated, d.is_select_all, d.is_insert_all,
       CASE WHEN d.is_selected=1 OR d.is_select_all=1 THEN 1 ELSE 0 END AS is_read,
       CASE WHEN d.is_updated=1 OR d.is_insert_all=1 THEN 1 ELSE 0 END AS is_write,
       r.type AS ref_type
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
CROSS APPLY sys.dm_sql_referenced_entities(
    QUOTENAME(s.name)+N'.'+QUOTENAME(o.name), 'OBJECT') d
LEFT JOIN sys.objects r ON d.referenced_id=r.object_id AND d.referenced_class=1
WHERE o.is_ms_shipped=0 AND o.type IN ('P','V')
  AND d.referenced_minor_name IS NOT NULL
ORDER BY 2,3,6,7,9;
GO

-- ================================================================
-- 10  Impact tehnic pentru dw.Cost
-- ================================================================
USE [PPM_Lab27];
GO
-- @Root = NULL pentru toate obiectele. Pentru un obiect folosește N'schema.nume'.
-- @Reverse = 1 inversează traversarea. Eticheta operației rămâne cea originală.
DECLARE @Root nvarchar(517) = N'dw.Cost';
DECLARE @Reverse bit = 0;
DECLARE @MaxDepth int = 100;

IF @Root IS NOT NULL AND OBJECT_ID(@Root) IS NULL
    THROW 51000, 'Obiect inexistent sau invizibil in baza curenta.', 1;

;WITH RawEdges AS (
SELECT DISTINCT referenced_id AS source_id, referencing_id AS target_id,
       'REFERENCE' AS operation
FROM sys.sql_expression_dependencies
WHERE referenced_id IS NOT NULL AND referenced_class=1 AND referencing_class=1
),
Edges AS (
    SELECT CASE WHEN @Reverse=0 THEN source_id ELSE target_id END AS src,
           CASE WHEN @Reverse=0 THEN target_id ELSE source_id END AS dst,
           operation
    FROM RawEdges
),
Paths AS (
    SELECT o.object_id AS root_id, o.object_id AS current_id,
           CAST(NULL AS int) AS parent_id, 0 AS depth,
           CAST(s.name+N'.'+o.name AS nvarchar(max)) AS lineage_path,
           CAST('/'+CAST(o.object_id AS varchar(11))+'/' AS varchar(max)) AS visited,
           CAST(NULL AS varchar(10)) AS operation
    FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
    WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P','FN','IF','TF','TR')
      AND (@Root IS NULL OR o.object_id=OBJECT_ID(@Root))

    UNION ALL

    SELECT p.root_id, e.dst, p.current_id, p.depth+1,
           CAST(p.lineage_path+N' -> '+OBJECT_SCHEMA_NAME(e.dst)+N'.'+
                OBJECT_NAME(e.dst) AS nvarchar(max)),
           CAST(p.visited+CAST(e.dst AS varchar(11))+'/' AS varchar(max)),
           CAST(e.operation AS varchar(10))
    FROM Paths p JOIN Edges e ON p.current_id=e.src
    WHERE p.depth < @MaxDepth
      AND p.visited NOT LIKE '%/'+CAST(e.dst AS varchar(11))+'/%'
)
SELECT OBJECT_SCHEMA_NAME(root_id) AS root_schema, OBJECT_NAME(root_id) AS root_object,
       OBJECT_SCHEMA_NAME(parent_id) AS parent_schema, OBJECT_NAME(parent_id) AS parent_object,
       OBJECT_SCHEMA_NAME(current_id) AS target_schema, OBJECT_NAME(current_id) AS target_object,
       operation, depth, lineage_path
FROM Paths
WHERE depth >= 0
ORDER BY root_schema, root_object, depth, lineage_path
OPTION (MAXRECURSION 100);
GO

-- ================================================================
-- 11  Impact tehnic pentru întreaga bază
-- ================================================================
USE [PPM_Lab27];
GO
-- @Root = NULL pentru toate obiectele. Pentru un obiect folosește N'schema.nume'.
-- @Reverse = 1 inversează traversarea. Eticheta operației rămâne cea originală.
DECLARE @Root nvarchar(517) = NULL;
DECLARE @Reverse bit = 0;
DECLARE @MaxDepth int = 100;

IF @Root IS NOT NULL AND OBJECT_ID(@Root) IS NULL
    THROW 51000, 'Obiect inexistent sau invizibil in baza curenta.', 1;

;WITH RawEdges AS (
SELECT DISTINCT referenced_id AS source_id, referencing_id AS target_id,
       'REFERENCE' AS operation
FROM sys.sql_expression_dependencies
WHERE referenced_id IS NOT NULL AND referenced_class=1 AND referencing_class=1
),
Edges AS (
    SELECT CASE WHEN @Reverse=0 THEN source_id ELSE target_id END AS src,
           CASE WHEN @Reverse=0 THEN target_id ELSE source_id END AS dst,
           operation
    FROM RawEdges
),
Paths AS (
    SELECT o.object_id AS root_id, o.object_id AS current_id,
           CAST(NULL AS int) AS parent_id, 0 AS depth,
           CAST(s.name+N'.'+o.name AS nvarchar(max)) AS lineage_path,
           CAST('/'+CAST(o.object_id AS varchar(11))+'/' AS varchar(max)) AS visited,
           CAST(NULL AS varchar(10)) AS operation
    FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
    WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P','FN','IF','TF','TR')
      AND (@Root IS NULL OR o.object_id=OBJECT_ID(@Root))

    UNION ALL

    SELECT p.root_id, e.dst, p.current_id, p.depth+1,
           CAST(p.lineage_path+N' -> '+OBJECT_SCHEMA_NAME(e.dst)+N'.'+
                OBJECT_NAME(e.dst) AS nvarchar(max)),
           CAST(p.visited+CAST(e.dst AS varchar(11))+'/' AS varchar(max)),
           CAST(e.operation AS varchar(10))
    FROM Paths p JOIN Edges e ON p.current_id=e.src
    WHERE p.depth < @MaxDepth
      AND p.visited NOT LIKE '%/'+CAST(e.dst AS varchar(11))+'/%'
)
SELECT OBJECT_SCHEMA_NAME(root_id) AS root_schema, OBJECT_NAME(root_id) AS root_object,
       OBJECT_SCHEMA_NAME(parent_id) AS parent_schema, OBJECT_NAME(parent_id) AS parent_object,
       OBJECT_SCHEMA_NAME(current_id) AS target_schema, OBJECT_NAME(current_id) AS target_object,
       operation, depth, lineage_path
FROM Paths
WHERE depth > 0
ORDER BY root_schema, root_object, depth, lineage_path
OPTION (MAXRECURSION 100);
GO

-- ================================================================
-- 12  Lineage parțial pentru întreaga bază, inclusiv Seed
-- ================================================================
USE [PPM_Lab27];
GO
-- @Root = NULL pentru toate obiectele. Pentru un obiect folosește N'schema.nume'.
-- @Reverse = 1 inversează traversarea. Eticheta operației rămâne cea originală.
DECLARE @Root nvarchar(517) = NULL;
DECLARE @Reverse bit = 0;
DECLARE @MaxDepth int = 100;
DECLARE @IncludeSeed bit = 1;

IF @Root IS NOT NULL AND OBJECT_ID(@Root) IS NULL
    THROW 51000, 'Obiect inexistent sau invizibil in baza curenta.', 1;

;WITH ObjectAccess AS (
SELECT o.object_id AS module_id, s.name AS schema_name, o.name AS object_name,
       o.type_desc AS object_type, d.referenced_id, d.referenced_schema_name,
       d.referenced_entity_name, r.type_desc AS referenced_type,
       d.referenced_minor_name, d.is_selected, d.is_updated, d.is_select_all, d.is_insert_all,
       CASE WHEN d.is_selected=1 OR d.is_select_all=1 THEN 1 ELSE 0 END AS is_read,
       CASE WHEN d.is_updated=1 OR d.is_insert_all=1 THEN 1 ELSE 0 END AS is_write,
       r.type AS ref_type
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
CROSS APPLY sys.dm_sql_referenced_entities(
    QUOTENAME(s.name)+N'.'+QUOTENAME(o.name), 'OBJECT') d
LEFT JOIN sys.objects r ON d.referenced_id=r.object_id AND d.referenced_class=1
WHERE o.is_ms_shipped=0 AND o.type IN ('P','V')
  AND d.referenced_minor_name IS NULL AND r.type IN ('U','V')
  AND (@IncludeSeed=1 OR o.object_id <> ISNULL(OBJECT_ID(N'dbo.Seed'),-1))
),
RawEdges AS (
SELECT referenced_id AS source_id, module_id AS target_id, 'READ' AS operation
FROM ObjectAccess WHERE is_read=1
UNION
SELECT module_id, referenced_id, 'WRITE'
FROM ObjectAccess WHERE is_write=1
),
Edges AS (
    SELECT CASE WHEN @Reverse=0 THEN source_id ELSE target_id END AS src,
           CASE WHEN @Reverse=0 THEN target_id ELSE source_id END AS dst,
           operation
    FROM RawEdges
),
Paths AS (
    SELECT o.object_id AS root_id, o.object_id AS current_id,
           CAST(NULL AS int) AS parent_id, 0 AS depth,
           CAST(s.name+N'.'+o.name AS nvarchar(max)) AS lineage_path,
           CAST('/'+CAST(o.object_id AS varchar(11))+'/' AS varchar(max)) AS visited,
           CAST(NULL AS varchar(10)) AS operation
    FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
    WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P')
      AND (@Root IS NULL OR o.object_id=OBJECT_ID(@Root))

    UNION ALL

    SELECT p.root_id, e.dst, p.current_id, p.depth+1,
           CAST(p.lineage_path+N' -> '+OBJECT_SCHEMA_NAME(e.dst)+N'.'+
                OBJECT_NAME(e.dst) AS nvarchar(max)),
           CAST(p.visited+CAST(e.dst AS varchar(11))+'/' AS varchar(max)),
           CAST(e.operation AS varchar(10))
    FROM Paths p JOIN Edges e ON p.current_id=e.src
    WHERE p.depth < @MaxDepth
      AND p.visited NOT LIKE '%/'+CAST(e.dst AS varchar(11))+'/%'
)
SELECT OBJECT_SCHEMA_NAME(root_id) AS root_schema, OBJECT_NAME(root_id) AS root_object,
       OBJECT_SCHEMA_NAME(parent_id) AS parent_schema, OBJECT_NAME(parent_id) AS parent_object,
       OBJECT_SCHEMA_NAME(current_id) AS target_schema, OBJECT_NAME(current_id) AS target_object,
       operation, depth, lineage_path
FROM Paths
WHERE depth > 0
ORDER BY root_schema, root_object, depth, lineage_path
OPTION (MAXRECURSION 100);
GO

-- ================================================================
-- 13  Lineage operațional fără Seed
-- ================================================================
USE [PPM_Lab27];
GO
-- @Root = NULL pentru toate obiectele. Pentru un obiect folosește N'schema.nume'.
-- @Reverse = 1 inversează traversarea. Eticheta operației rămâne cea originală.
DECLARE @Root nvarchar(517) = NULL;
DECLARE @Reverse bit = 0;
DECLARE @MaxDepth int = 100;
DECLARE @IncludeSeed bit = 0;

IF @Root IS NOT NULL AND OBJECT_ID(@Root) IS NULL
    THROW 51000, 'Obiect inexistent sau invizibil in baza curenta.', 1;

;WITH ObjectAccess AS (
SELECT o.object_id AS module_id, s.name AS schema_name, o.name AS object_name,
       o.type_desc AS object_type, d.referenced_id, d.referenced_schema_name,
       d.referenced_entity_name, r.type_desc AS referenced_type,
       d.referenced_minor_name, d.is_selected, d.is_updated, d.is_select_all, d.is_insert_all,
       CASE WHEN d.is_selected=1 OR d.is_select_all=1 THEN 1 ELSE 0 END AS is_read,
       CASE WHEN d.is_updated=1 OR d.is_insert_all=1 THEN 1 ELSE 0 END AS is_write,
       r.type AS ref_type
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
CROSS APPLY sys.dm_sql_referenced_entities(
    QUOTENAME(s.name)+N'.'+QUOTENAME(o.name), 'OBJECT') d
LEFT JOIN sys.objects r ON d.referenced_id=r.object_id AND d.referenced_class=1
WHERE o.is_ms_shipped=0 AND o.type IN ('P','V')
  AND d.referenced_minor_name IS NULL AND r.type IN ('U','V')
  AND (@IncludeSeed=1 OR o.object_id <> ISNULL(OBJECT_ID(N'dbo.Seed'),-1))
),
RawEdges AS (
SELECT referenced_id AS source_id, module_id AS target_id, 'READ' AS operation
FROM ObjectAccess WHERE is_read=1
UNION
SELECT module_id, referenced_id, 'WRITE'
FROM ObjectAccess WHERE is_write=1
),
Edges AS (
    SELECT CASE WHEN @Reverse=0 THEN source_id ELSE target_id END AS src,
           CASE WHEN @Reverse=0 THEN target_id ELSE source_id END AS dst,
           operation
    FROM RawEdges
),
Paths AS (
    SELECT o.object_id AS root_id, o.object_id AS current_id,
           CAST(NULL AS int) AS parent_id, 0 AS depth,
           CAST(s.name+N'.'+o.name AS nvarchar(max)) AS lineage_path,
           CAST('/'+CAST(o.object_id AS varchar(11))+'/' AS varchar(max)) AS visited,
           CAST(NULL AS varchar(10)) AS operation
    FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
    WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P')
      AND (@Root IS NULL OR o.object_id=OBJECT_ID(@Root))

    UNION ALL

    SELECT p.root_id, e.dst, p.current_id, p.depth+1,
           CAST(p.lineage_path+N' -> '+OBJECT_SCHEMA_NAME(e.dst)+N'.'+
                OBJECT_NAME(e.dst) AS nvarchar(max)),
           CAST(p.visited+CAST(e.dst AS varchar(11))+'/' AS varchar(max)),
           CAST(e.operation AS varchar(10))
    FROM Paths p JOIN Edges e ON p.current_id=e.src
    WHERE p.depth < @MaxDepth
      AND p.visited NOT LIKE '%/'+CAST(e.dst AS varchar(11))+'/%'
)
SELECT OBJECT_SCHEMA_NAME(root_id) AS root_schema, OBJECT_NAME(root_id) AS root_object,
       OBJECT_SCHEMA_NAME(parent_id) AS parent_schema, OBJECT_NAME(parent_id) AS parent_object,
       OBJECT_SCHEMA_NAME(current_id) AS target_schema, OBJECT_NAME(current_id) AS target_object,
       operation, depth, lineage_path
FROM Paths
WHERE depth > 0
ORDER BY root_schema, root_object, depth, lineage_path
OPTION (MAXRECURSION 100);
GO

-- ================================================================
-- 14  Lineage din ppm.Booking fără Seed
-- ================================================================
USE [PPM_Lab27];
GO
-- @Root = NULL pentru toate obiectele. Pentru un obiect folosește N'schema.nume'.
-- @Reverse = 1 inversează traversarea. Eticheta operației rămâne cea originală.
DECLARE @Root nvarchar(517) = N'ppm.Booking';
DECLARE @Reverse bit = 0;
DECLARE @MaxDepth int = 100;
DECLARE @IncludeSeed bit = 0;

IF @Root IS NOT NULL AND OBJECT_ID(@Root) IS NULL
    THROW 51000, 'Obiect inexistent sau invizibil in baza curenta.', 1;

;WITH ObjectAccess AS (
SELECT o.object_id AS module_id, s.name AS schema_name, o.name AS object_name,
       o.type_desc AS object_type, d.referenced_id, d.referenced_schema_name,
       d.referenced_entity_name, r.type_desc AS referenced_type,
       d.referenced_minor_name, d.is_selected, d.is_updated, d.is_select_all, d.is_insert_all,
       CASE WHEN d.is_selected=1 OR d.is_select_all=1 THEN 1 ELSE 0 END AS is_read,
       CASE WHEN d.is_updated=1 OR d.is_insert_all=1 THEN 1 ELSE 0 END AS is_write,
       r.type AS ref_type
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
CROSS APPLY sys.dm_sql_referenced_entities(
    QUOTENAME(s.name)+N'.'+QUOTENAME(o.name), 'OBJECT') d
LEFT JOIN sys.objects r ON d.referenced_id=r.object_id AND d.referenced_class=1
WHERE o.is_ms_shipped=0 AND o.type IN ('P','V')
  AND d.referenced_minor_name IS NULL AND r.type IN ('U','V')
  AND (@IncludeSeed=1 OR o.object_id <> ISNULL(OBJECT_ID(N'dbo.Seed'),-1))
),
RawEdges AS (
SELECT referenced_id AS source_id, module_id AS target_id, 'READ' AS operation
FROM ObjectAccess WHERE is_read=1
UNION
SELECT module_id, referenced_id, 'WRITE'
FROM ObjectAccess WHERE is_write=1
),
Edges AS (
    SELECT CASE WHEN @Reverse=0 THEN source_id ELSE target_id END AS src,
           CASE WHEN @Reverse=0 THEN target_id ELSE source_id END AS dst,
           operation
    FROM RawEdges
),
Paths AS (
    SELECT o.object_id AS root_id, o.object_id AS current_id,
           CAST(NULL AS int) AS parent_id, 0 AS depth,
           CAST(s.name+N'.'+o.name AS nvarchar(max)) AS lineage_path,
           CAST('/'+CAST(o.object_id AS varchar(11))+'/' AS varchar(max)) AS visited,
           CAST(NULL AS varchar(10)) AS operation
    FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
    WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P')
      AND (@Root IS NULL OR o.object_id=OBJECT_ID(@Root))

    UNION ALL

    SELECT p.root_id, e.dst, p.current_id, p.depth+1,
           CAST(p.lineage_path+N' -> '+OBJECT_SCHEMA_NAME(e.dst)+N'.'+
                OBJECT_NAME(e.dst) AS nvarchar(max)),
           CAST(p.visited+CAST(e.dst AS varchar(11))+'/' AS varchar(max)),
           CAST(e.operation AS varchar(10))
    FROM Paths p JOIN Edges e ON p.current_id=e.src
    WHERE p.depth < @MaxDepth
      AND p.visited NOT LIKE '%/'+CAST(e.dst AS varchar(11))+'/%'
)
SELECT OBJECT_SCHEMA_NAME(root_id) AS root_schema, OBJECT_NAME(root_id) AS root_object,
       OBJECT_SCHEMA_NAME(parent_id) AS parent_schema, OBJECT_NAME(parent_id) AS parent_object,
       OBJECT_SCHEMA_NAME(current_id) AS target_schema, OBJECT_NAME(current_id) AS target_object,
       operation, depth, lineage_path
FROM Paths
WHERE depth > 0
ORDER BY root_schema, root_object, depth, lineage_path
OPTION (MAXRECURSION 100);
GO

-- ================================================================
-- 15  Pornirea instanței și planurile din cache
-- ================================================================
USE [PPM_Lab27];
GO
SELECT sqlserver_start_time, SYSDATETIME() AS local_time, SYSUTCDATETIME() AS utc_time
FROM sys.dm_os_sys_info;
SELECT objtype, COUNT(*) AS NrPlans FROM sys.dm_exec_cached_plans GROUP BY objtype;
GO

-- ================================================================
-- 16  Statistici de execuție pentru proceduri
-- ================================================================
USE [PPM_Lab27];
GO
-- Pune 1 pentru toate bazele vizibile din instanță. Cache-ul nu este istoric persistent.
DECLARE @AllDatabases bit=0;
SELECT DB_NAME(database_id) AS database_name, OBJECT_SCHEMA_NAME(object_id,database_id) AS schema_name,
       OBJECT_NAME(object_id,database_id) AS procedure_name, cached_time,
       last_execution_time, execution_count, total_elapsed_time, last_elapsed_time
FROM sys.dm_exec_procedure_stats
WHERE @AllDatabases=1 OR database_id=DB_ID()
ORDER BY last_execution_time DESC;
GO

-- ================================================================
-- 17  RunLog și reconcilierea Actual vs Budget în laborator
-- ================================================================
USE [PPM_Lab27];
GO
SELECT * FROM dbo.RunLog ORDER BY RunID DESC;
;WITH actual AS (
    SELECT ProjectID, MonthID, SUM(ActualEUR) AS ActualEUR
    FROM dw.Cost GROUP BY ProjectID, MonthID
)
SELECT b.ProjectID,b.MonthID,b.BudgetEUR,a.ActualEUR,
       COALESCE(a.ActualEUR,0)-b.BudgetEUR AS VarianceEUR
FROM dw.PlanCost b LEFT JOIN actual a
  ON a.ProjectID=b.ProjectID AND a.MonthID=b.MonthID
ORDER BY b.MonthID,b.ProjectID;
GO
