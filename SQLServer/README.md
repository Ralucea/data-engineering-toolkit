# Data Engineering Toolkit

A quick reference for tracing data from SQL Server through SSIS and Analysis Services to Power BI. External references point to Microsoft Learn.

[SQL Server](#sql-server) · [Troubleshooting](#troubleshooting) · [ETL and scheduling](#etl-and-scheduling) · [SSIS](#ssis) · [Cubes and MDX](#cubes-and-mdx) · [Power BI](#power-bi)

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

## SSIS

Start with the last affected run. Record the report period, expected refresh time and the first missing or incorrect value. Inspect the deployed version before running anything locally. A rerun may overwrite staging data or publish a second time.

### What actually ran?

| Question | Where to look |
| --- | --- |
| What started the load? | In SSMS, open **SQL Server Agent → Jobs → View History** for the relevant job. Expand the run and inspect each step. For a scheduled package, check **Job Properties → Steps → Edit** for the package source, path and execution options. |
| Which package ran on the server? | For catalog deployments, open **Integration Services Catalogs → SSISDB → Reports → Standard Reports → All Executions**. Match the folder, project, package and start time. Open **Overview** and **All Messages** for that execution ID. |
| What if the run is missing from SSISDB? | Check whether the job calls a file, an MSDB package, a script or another package. Confirm the server, permissions and history retention before concluding that the load never ran. |
| Which database did it use? | Follow the task's connection manager. Check expressions, project and package parameters, environment references and job overrides. Record the resolved server and database without copying credentials. |
| Does the local package match the run? | Compare the deployment version with the source revision. In Visual Studio, select the Control Flow background and inspect **Properties → Name**. The internal package name can differ from the file name. |

### How do I trace a value from source to target?

1. In Visual Studio, open **Solution Explorer → SSIS Packages** and double-click the package. In **Control Flow**, follow incoming arrows backwards from the task that writes the target.
2. For an **Execute SQL Task**, open **General**. Check **Connection**, **SQLSourceType** and **SQLStatement**. Follow a file or variable if the SQL is supplied indirectly. For a stored procedure, inspect its definition and nested calls in SSMS.
3. For a **Data Flow Task**, double-click the task. Inspect the source query, transformations, lookup matches, error outputs and destination column mappings. Check where rows can be filtered, duplicated or redirected.
4. For an **Execute Package Task**, follow the child package and parameter bindings. Check loop and sequence containers for repeated execution or shared settings.
5. For a text search, right-click the package in Solution Explorer and choose **View Code**. Search for `DTS:ObjectName`, `SqlStatementSource` or the target table. Resolve expressions and dynamic SQL separately.

### Why did a task never start?

Open **Progress** during debugging or **Execution Results** afterwards. A validation event alone does not establish that a task ran. Look for its start event and verify the target independently.

| Check | How to interpret it |
| --- | --- |
| Incoming arrow | Double-click it. **Success**, **Failure** and **Completion** refer to the preceding task's execution result. |
| Expression | **Expression and Constraint** requires both tests to pass. **Expression or Constraint** allows either one. A successful SQL check can return `False` and prevent the next task from starting. |
| Multiple incoming arrows | **Logical AND** requires all incoming conditions to pass. **Logical OR** requires at least one. Check the enclosing container too. |
| Value returned by SQL | For a single value over OLE DB, check **General → ResultSet → Single row**. Under **Result Set**, column ordinal `0` maps the first column to the selected variable. **Parameter Mapping** handles SQL parameters. |
| Variable scope and value | Right-click the Control Flow background and choose **Variables**. Check scope, type and expressions. In a test environment, use **Edit Breakpoints** on the producing task and inspect the variable at **OnPostExecute** in **Debug → Windows → Locals**. |

### Did the failed load leave partial data?

Identify the last committed write before retrying. An Execute SQL Task can contain several statements. Under autocommit, a successful `TRUNCATE` can remain committed when a later `INSERT` fails.

- Check explicit transaction boundaries and the **TransactionOption** settings of the package, containers and tasks.
- Inspect error handlers for rollback and error propagation. A SQL `CATCH` block that rolls back and returns normally can let SSIS continue with old data.
- Compare the source, staging and target for the same business period. Reconcile counts and totals after accounting for filters and aggregation. Check whether a retry appends, replaces or merges data.

### Microsoft Learn

- **Designer** · [SSIS Designer](https://learn.microsoft.com/en-us/sql/integration-services/ssis-designer?view=sql-server-ver17) · [Variables](https://learn.microsoft.com/en-us/sql/integration-services/integration-services-ssis-variables?view=sql-server-ver17) · [Debugging and breakpoints](https://learn.microsoft.com/en-us/sql/integration-services/troubleshooting/debugging-control-flow?view=sql-server-ver17)
- **Execution** · [Execute SQL Task](https://learn.microsoft.com/en-us/sql/integration-services/control-flow/execute-sql-task?view=sql-server-ver17) · [Precedence constraints](https://learn.microsoft.com/en-us/sql/integration-services/control-flow/precedence-constraints?view=sql-server-ver17) · [Expressions](https://learn.microsoft.com/en-us/sql/integration-services/expressions/integration-services-ssis-expressions?view=sql-server-ver17)
- **Recovery** · [SET XACT_ABORT](https://learn.microsoft.com/en-us/sql/t-sql/statements/set-xact-abort-transact-sql?view=sql-server-ver17) · [TRY and CATCH](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/try-catch-transact-sql?view=sql-server-ver17) · [THROW](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/throw-transact-sql?view=sql-server-ver17)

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
