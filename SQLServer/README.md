# Data Engineering Toolkit

A quick reference for tracing data from SQL Server through SSIS and Analysis Services to Power BI. All links point to Microsoft Learn.

[SQL Server](#sql-server) · [Troubleshooting](#troubleshooting) · [ETL and scheduling](#etl-and-scheduling) · [Cubes and MDX](#cubes-and-mdx) · [Power BI](#power-bi)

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
