# Data Engineering Toolkit

A quick reference for tracing data from SQL Server through SSIS and Analysis Services to Power BI. External references point to Microsoft Learn.

[SQL Server](#sql-server) · [Troubleshooting](#troubleshooting) · [ETL and scheduling](#etl-and-scheduling) · [SSIS lab](#ssis-lab) · [Cubes and MDX](#cubes-and-mdx) · [Power BI](#power-bi)

> SQL Server links default to SQL Server 2025 (17.x). Use the version selector on Microsoft Learn to match the instance you are investigating.

## SQL Server

| Microsoft Learn | When to use it |
| --- | --- |
| [Microsoft SQL documentation](https://learn.microsoft.com/en-us/sql/?view=sql-server-ver17) | Find platform guides and tools. |
| [T-SQL reference](https://learn.microsoft.com/en-us/sql/t-sql/language-reference?view=sql-server-ver17) | Check syntax, functions and examples. |
| [System catalog views](https://learn.microsoft.com/en-us/sql/relational-databases/system-catalog-views/catalog-views-transact-sql?view=sql-server-ver17) | Inventory tables, columns, keys, module definitions and dependencies. |
| [XQuery](https://learn.microsoft.com/en-us/sql/xquery/xquery-language-reference-sql-server?view=sql-server-ver17) | Read nested XML in event payloads and execution plans. |

## Troubleshooting

| Microsoft Learn | When to use it |
| --- | --- |
| [Dynamic management views and functions](https://learn.microsoft.com/en-us/sql/relational-databases/system-dynamic-management-objects/system-dynamic-management-objects?view=sql-server-ver17) | What is running now? Check sessions, requests, waits and locks. |
| [Extended Events](https://learn.microsoft.com/en-us/sql/relational-databases/extended-events/extended-events?view=sql-server-ver17) | What happened during an incident? Check which events were captured and where they were stored. |
| [Query Store](https://learn.microsoft.com/en-us/sql/relational-databases/performance/monitoring-performance-by-using-the-query-store?view=sql-server-ver17) | Did performance change? Compare execution plans and runtime statistics across intervals. |

## ETL and scheduling

| Microsoft Learn | When to use it |
| --- | --- |
| [SQL Server Agent](https://learn.microsoft.com/en-us/ssms/agent/sql-server-agent) | Trace a scheduled job through its steps and execution history. |
| [SSIS Catalog (SSISDB)](https://learn.microsoft.com/en-us/sql/integration-services/catalog/ssis-catalog?view=sql-server-ver17) | Investigate deployed projects, execution messages and logging settings. |
| [Integration Services (SSIS)](https://learn.microsoft.com/en-us/sql/integration-services/sql-server-integration-services?view=sql-server-ver17) | Follow control flow, data flow, transformations and column mappings. |

## SSIS lab

**Can the package succeed without publishing data?** Yes. In this lab, a failed volume check returns `False`. The validation task succeeds if it runs the query and maps the result correctly. The condition on the next arrow then skips publication.

### Reopen and inspect the package

1. In Visual Studio, choose **File → Open → Project/Solution** and open the `PPM_DWH` solution.
2. In **Solution Explorer → PPM_ETL → SSIS Packages**, open `02_Reload_Orchestrated.dtsx` and select **Control Flow**.
3. Right-click the design surface and select **Variables**. Check that `User::DQPassed` is a package-level Boolean with an initial value of `False`.
4. Double-click each task to inspect its connection and SQL. Double-click the second green arrow to inspect the publication rule.

| Task | What to check |
| --- | --- |
| `01_Load_Staging` | Load `ppm.Booking` into `stg.Booking`. Keep `TRUNCATE` and `INSERT` in one explicit transaction. |
| `02_Validate_Volume` | Compare the current count with the last accepted count in `stg.LoadLog`. Record every check. Set **ResultSet → Single row** and map result column `0` to `User::DQPassed` for OLE DB. |
| `03_Publish_DWH` | Run `EXEC dw.Publish;` only when the incoming constraint uses **Expression and Constraint**, **Success** and `@[User::DQPassed] == TRUE`. |

### Test the publication rule

Use the local `PPM_Lab27` database with 122 source rows and an accepted baseline of 122 in `stg.LoadLog`. The check accepts at least 70% of the last accepted volume. Without a baseline, it rejects the load.

For each run, choose **File → Save All**, then right-click `02_Reload_Orchestrated.dtsx` in Solution Explorer and choose **Execute Package**. Check the filename in **Output** and task starts in **Progress** or **Execution Results**.

| Test | Staging rows | Reference | DQPassed | Expected change in dbo.RunLog |
| --- | ---: | ---: | ---: | --- |
| Full load | 122 | 122 | 1 | One new row |
| Limit the staging query to `SELECT TOP (20) ... ORDER BY EntryID` | 20 | 122 | 0 | No new row |
| Repeat the limited load | 20 | 122 | 0 | No new row |
| Restore the original query and rerun | 122 | 122 | 1 | One new row |

The repeated rejection tests whether the baseline stays at 122. Change only the staging query and leave the source data intact.

Run these checks in SSMS before and after each test.

```sql
USE PPM_Lab27;

SELECT COUNT(*) AS StagingRows FROM stg.Booking;

SELECT TOP (5) LoadID, LoadTimestamp, RowsLoaded, ReferenceRows, DQPassed
FROM stg.LoadLog
ORDER BY LoadID DESC;

SELECT COUNT(*) AS Publications FROM dbo.RunLog;
```

### Troubleshoot by symptom

| Symptom | What to inspect on Microsoft Learn |
| --- | --- |
| The package name in the log differs from the filename | In [SSIS Designer](https://learn.microsoft.com/en-us/sql/integration-services/ssis-designer?view=sql-server-ver17), select the Control Flow background and check **Properties → Name**. In **View Code**, inspect the root `DTS:ObjectName`. |
| The validation result never reaches the variable | Check [Execute SQL Task](https://learn.microsoft.com/en-us/sql/integration-services/control-flow/execute-sql-task?view=sql-server-ver17) result mappings and [variable scope](https://learn.microsoft.com/en-us/sql/integration-services/integration-services-ssis-variables?view=sql-server-ver17). |
| A task was validated but never started | Inspect [precedence constraints](https://learn.microsoft.com/en-us/sql/integration-services/control-flow/precedence-constraints?view=sql-server-ver17) and use [breakpoints](https://learn.microsoft.com/en-us/sql/integration-services/troubleshooting/debugging-control-flow?view=sql-server-ver17) to check the runtime value. |
| Staging is empty after an SQL error | Review [SET XACT_ABORT](https://learn.microsoft.com/en-us/sql/t-sql/statements/set-xact-abort-transact-sql?view=sql-server-ver17) and [TRY…CATCH](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/try-catch-transact-sql?view=sql-server-ver17). In this lab, roll back the open transaction and use [THROW](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/throw-transact-sql?view=sql-server-ver17) to propagate the error to SSIS. |

## Cubes and MDX

| Microsoft Learn | When to use it |
| --- | --- |
| [Analysis Services (SSAS)](https://learn.microsoft.com/en-us/analysis-services/) | Find modeling, deployment and administration guides. |
| [Multidimensional models](https://learn.microsoft.com/en-us/analysis-services/multidimensional-models/multidimensional-models-ssas) | Inspect dimensions, measure groups, partitions and cube processing. |
| [MDX function reference](https://learn.microsoft.com/en-us/sql/mdx/mdx-function-reference-mdx?view=sql-server-ver17) | Check how expressions use members, tuples and sets. |

## Power BI

| Microsoft Learn | When to use it |
| --- | --- |
| [Power BI documentation](https://learn.microsoft.com/en-us/power-bi/) | Check data connections, semantic models, refresh and report behavior. |
| [Power Query M](https://learn.microsoft.com/en-us/powerquery-m/) | Follow source queries, filters, merges and type conversions. |
| [DAX reference](https://learn.microsoft.com/en-us/dax/) | Review measure formulas, aggregation and filter context. |
