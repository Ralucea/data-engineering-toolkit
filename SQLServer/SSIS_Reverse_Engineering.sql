/*
  SSIS REVERSE ENGINEERING WITH T-SQL AND XQUERY                 v1.0
  SQL Server 2022 | SSMS | One unencrypted DTSX package per batch

  QUESTION
  What can run, what SQL is configured, and what can prevent a downstream
  task from starting? This is a static inventory, not an execution log.

  QUICK START
  1. In SSMS, connect to an approved analysis instance. Open this file
     using File > Open > File. Choose Query > Results To > Results to Grid.
  2. Choose Query > Execute without selecting text. The built-in synthetic
     example works without an SSIS installation or a sample database.
  3. Compare the grids with the expected results at the end of the file.
  4. To inspect your own package, follow step 0. Keep everything in one
     batch. To work through step N, select from the start through step N.

  SAFETY
  The supplied batch reads XML into variables. It creates no permanent
  objects and never executes the extracted SQL. The entire batch, including
  pasted XML, goes to SQL Server and may appear in logs or query history.
  Use only approved, sanitized input. Keep real packages, connection strings
  and results out of Git. Do not paste untrusted text into executable SQL.
  Run from a working copy and keep the synthetic example in the repository.

  MAP
  0 Input   1 Namespaces   2 Package   3 Executables   4 Variables
  5 SQL tasks   6 Result bindings   7 Control flow   8 Combined inventory
  9 Trace a variable   10 Checks and next investigations
*/

SET NOCOUNT ON;

/* 0. INPUT ---------------------------------------------------------------
   Visual Studio > Solution Explorer > right-click package > View Code.
   Copy the complete XML, including the root element. No .xml conversion.

   In a separate plain-text buffer, double every single quote in the XML
   before pasting between the outer N' and ' delimiters below. For example,
   SELECT 'OK' becomes SELECT ''OK'' in the literal. Keep double quotes,
   backslashes and XML entities unchanged. Do not replace quotes in this
   entire script. Keep the synthetic input OR your own input, never both.

   For a Unicode string, omit the leading XML declaration if it declares
   a byte encoding such as UTF-8. Preserve namespace declarations.
   The sample is a small analytical fixture, not a deployable SSIS package.
*/
DECLARE @Input nvarchar(max) = N'<DTS:Executable
 xmlns:DTS="www.microsoft.com/SqlServer/Dts"
 xmlns:SQLTask="www.microsoft.com/sqlserver/dts/tasks/sqltask"
 DTS:refId="Package" DTS:ObjectName="Example" DTS:ExecutableType="Microsoft.Package">
 <DTS:Variables>
  <DTS:Variable DTS:Namespace="User" DTS:ObjectName="Approved">
   <DTS:VariableValue DTS:DataType="11">0</DTS:VariableValue>
  </DTS:Variable>
 </DTS:Variables>
 <DTS:Executables>
  <DTS:Executable DTS:refId="Package\Read" DTS:ObjectName="Read" DTS:ExecutableType="Microsoft.ExecuteSQLTask">
   <DTS:ObjectData><SQLTask:SqlTaskData SQLTask:Connection="ExampleConnection"
    SQLTask:SqlStatementSource="EXEC example.ReadSource;" /></DTS:ObjectData>
  </DTS:Executable>
  <DTS:Executable DTS:refId="Package\Check" DTS:ObjectName="Check" DTS:ExecutableType="Microsoft.ExecuteSQLTask">
   <DTS:ObjectData><SQLTask:SqlTaskData SQLTask:Connection="ExampleConnection"
    SQLTask:SqlStatementSource="SET NOCOUNT ON;&#xA;SELECT CAST(0 AS bit) AS Approved;"
    SQLTask:ResultType="ResultSetType_SingleRow">
    <SQLTask:ResultBinding SQLTask:ResultName="0" SQLTask:DtsVariableName="User::Approved"/>
   </SQLTask:SqlTaskData></DTS:ObjectData>
  </DTS:Executable>
  <DTS:Executable DTS:refId="Package\Publish" DTS:ObjectName="Publish" DTS:ExecutableType="Microsoft.ExecuteSQLTask">
   <DTS:ObjectData><SQLTask:SqlTaskData SQLTask:Connection="ExampleConnection"
    SQLTask:SqlStatementSource="EXEC example.Publish;" /></DTS:ObjectData>
  </DTS:Executable>
 </DTS:Executables>
 <DTS:PrecedenceConstraints>
  <DTS:PrecedenceConstraint DTS:ObjectName="First" DTS:From="Package\Read" DTS:To="Package\Check" DTS:LogicalAnd="True"/>
  <DTS:PrecedenceConstraint DTS:ObjectName="Gate" DTS:From="Package\Check" DTS:To="Package\Publish"
   DTS:EvalOp="3" DTS:Expression="@[User::Approved] == TRUE" DTS:LogicalAnd="True"/>
 </DTS:PrecedenceConstraints>
</DTS:Executable>';

DECLARE @Package xml = CONVERT(xml, @Input);
DECLARE @Focus nvarchar(512) = N'User::Approved'; -- Change for step 9.

/* 1. DISCOVER NAMESPACES ------------------------------------------------
   Search the source for xmlns: declarations. They can occur on a child.
   The prefix is a local alias. The URI is case-sensitive and must match
   exactly. No network lookup occurs. This query lists namespaces used by
   elements, not unused declarations or attribute-only namespaces.

   .nodes() returns a row per match. X(N) names the rowset X and XML
   context column N. A dot means the current node. .value() converts a
   single value to a SQL type. @ selects an attribute. [1] selects the
   first item of a sequence. An absent optional attribute returns NULL.
*/
SELECT DISTINCT X.N.value('namespace-uri(.)', 'nvarchar(1024)') AS ElementNamespace
FROM @Package.nodes('//*') AS X(N);

IF @Package.exist('declare namespace d="www.microsoft.com/SqlServer/Dts"; /d:Executable') = 0
    THROW 50001, 'Unexpected root. Check the namespace and package format.', 1;

/* 2. PACKAGE ------------------------------------------------------------
   XMLNAMESPACES applies to the next statement only. The leading semicolon
   terminates the preceding statement. Root metadata does not identify the
   deployed server, the file path or the execution time.
*/
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d)
SELECT @Package.value('(/d:Executable/@d:ObjectName)[1]', 'nvarchar(512)') AS PackageName,
       @Package.value('(/d:Executable/@d:DTSID)[1]', 'nvarchar(64)') AS PackageID,
       @Package.value('(/d:Executable/@d:VersionBuild)[1]', 'int') AS VersionBuild,
       @Package.value('(/d:Executable/@d:LastModifiedProductVersion)[1]', 'nvarchar(64)') AS LastEditorVersion,
       @Package.value('(/d:Executable/d:Property[@d:Name="PackageFormatVersion"]/text())[1]', 'int') AS FormatVersion;

/* 3. EXECUTABLES --------------------------------------------------------
   /d:Executable/d:Executables/d:Executable finds only top-level tasks.
   //d:Executables/d:Executable also includes nested tasks and containers.
   Join on refId within this document. Different containers may reuse names.
   Use binary comparisons so case differences remain visible.
*/
DECLARE @Tasks TABLE (
    RefID nvarchar(max) COLLATE Latin1_General_100_BIN2,
    TaskName nvarchar(512), TaskType nvarchar(512), DisabledRaw nvarchar(32)
);
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d)
INSERT @Tasks
SELECT T.N.value('@d:refId','nvarchar(max)'),
       T.N.value('@d:ObjectName','nvarchar(512)'),
       T.N.value('@d:ExecutableType','nvarchar(512)'),
       T.N.value('@d:Disabled','nvarchar(32)')
FROM @Package.nodes('//d:Executables/d:Executable') AS T(N);

SELECT * FROM @Tasks ORDER BY RefID;

/* 4. VARIABLE DEFINITIONS ------------------------------------------------
   The owner determines scope. A child can shadow an outer variable.
   Data type 11 in the example represents Boolean. Initial 0 means False.
   Runtime assignments can change it. Suppress other literal values to
   reduce accidental disclosure. Inspect expressions only on approved data.
*/
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d)
SELECT O.N.value('@d:refId','nvarchar(max)') AS OwnerRef,
       V.N.value('@d:Namespace','nvarchar(128)') AS VariableNamespace,
       V.N.value('@d:ObjectName','nvarchar(512)') AS VariableName,
       V.N.value('(d:VariableValue/@d:DataType)[1]','int') AS TypeCode,
       V.N.value('(d:VariableValue[@d:DataType="11"]/text())[1]','nvarchar(16)') AS InitialBoolean,
       V.N.value('@d:EvaluateAsExpression','nvarchar(32)') AS EvaluateAsExpression
FROM @Package.nodes('//d:Executable') AS O(N)
CROSS APPLY O.N.nodes('d:Variables/d:Variable') AS V(N);

/* 5. EXECUTE SQL TASKS --------------------------------------------------
   CROSS APPLY evaluates the relative path for each owner. Owners without
   SqlTaskData disappear from this grid but remain in the task inventory.
   The XML parser decodes &#xA; and &gt; automatically. Inspect source type
   before interpreting source text. It may name a variable or a file.
   Resolve connection references in package or project connection managers,
   then check parameters, expressions and deployment overrides.
*/
DECLARE @SqlTasks TABLE (
    RefID nvarchar(max) COLLATE Latin1_General_100_BIN2,
    ConnectionRef nvarchar(max), SourceTypeRaw nvarchar(256),
    StatementSource nvarchar(max), ResultTypeRaw nvarchar(256)
);
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d,
                     'www.microsoft.com/sqlserver/dts/tasks/sqltask' AS s)
INSERT @SqlTasks
SELECT T.N.value('@d:refId','nvarchar(max)'),
       S.N.value('@s:Connection','nvarchar(max)'),
       S.N.value('@s:SqlStatementSourceType','nvarchar(256)'),
       S.N.value('@s:SqlStatementSource','nvarchar(max)'),
       S.N.value('@s:ResultType','nvarchar(256)')
FROM @Package.nodes('//d:Executables/d:Executable') AS T(N)
CROSS APPLY T.N.nodes('d:ObjectData/s:SqlTaskData') AS S(N);

SELECT * FROM @SqlTasks ORDER BY RefID;

/* 6. RESULT BINDINGS ----------------------------------------------------
   In Visual Studio, inspect Execute SQL Task > Result Set. With OLE DB,
   ordinal 0 denotes the first returned column. It is not the column value.
   This finds result bindings only, not every possible variable writer.
*/
DECLARE @Bindings TABLE (
    RefID nvarchar(max) COLLATE Latin1_General_100_BIN2,
    ResultName nvarchar(512), VariableName nvarchar(512) COLLATE Latin1_General_100_BIN2
);
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d,
                     'www.microsoft.com/sqlserver/dts/tasks/sqltask' AS s)
INSERT @Bindings
SELECT T.N.value('@d:refId','nvarchar(max)'),
       B.N.value('@s:ResultName','nvarchar(512)'),
       B.N.value('@s:DtsVariableName','nvarchar(512)')
FROM @Package.nodes('//d:Executables/d:Executable') AS T(N)
CROSS APPLY T.N.nodes('d:ObjectData/s:SqlTaskData/s:ResultBinding') AS B(N);

SELECT * FROM @Bindings ORDER BY RefID, ResultName;

/* 7. CONTROL FLOW -------------------------------------------------------
   Each row is a directed edge. From and To refer to task refId values.
   The order of XML nodes and the layout coordinates do not define runtime
   order. DesignTimeProperties contains designer layout and is ignored.

   EvalOp combines the expression and execution result on ONE edge.
   LogicalAnd combines MULTIPLE incoming edges at the same destination.
   Preserve absent attributes as NULL in the raw columns. For the standard
   defaults shown here, omission means Constraint and Success respectively.
   Confirm unfamiliar formats in the Precedence Constraint Editor.
*/
DECLARE @Edges TABLE (
    EdgeName nvarchar(512),
    FromRef nvarchar(max) COLLATE Latin1_General_100_BIN2,
    ToRef nvarchar(max) COLLATE Latin1_General_100_BIN2,
    EvalOpRaw int, ValueRaw int, LogicalAndRaw nvarchar(32),
    Expr nvarchar(max) COLLATE Latin1_General_100_BIN2
);
;WITH XMLNAMESPACES ('www.microsoft.com/SqlServer/Dts' AS d)
INSERT @Edges
SELECT C.N.value('@d:ObjectName','nvarchar(512)'),
       C.N.value('@d:From','nvarchar(max)'),
       C.N.value('@d:To','nvarchar(max)'),
       C.N.value('@d:EvalOp','int'),
       C.N.value('@d:Value','int'),
       C.N.value('@d:LogicalAnd','nvarchar(32)'),
       C.N.value('@d:Expression','nvarchar(max)')
FROM @Package.nodes('//d:PrecedenceConstraints/d:PrecedenceConstraint') AS C(N);

SELECT E.*,
       CASE COALESCE(EvalOpRaw,2)
           WHEN 1 THEN 'Expression'
           WHEN 2 THEN 'Constraint'
           WHEN 3 THEN 'Expression AND Constraint'
           WHEN 4 THEN 'Expression OR Constraint'
           ELSE 'Inspect in designer' END AS EvaluationMode,
       CASE WHEN EvalOpRaw = 1 THEN 'Ignored'
            WHEN ValueRaw IS NULL OR ValueRaw = 0 THEN 'Success'
            WHEN ValueRaw = 1 THEN 'Failure'
            WHEN ValueRaw = 2 THEN 'Completion'
            ELSE 'Inspect in designer' END AS RequiredResult
FROM @Edges AS E ORDER BY FromRef, ToRef;

/* 8. COMBINED INVENTORY -------------------------------------------------
   LEFT JOIN retains terminal tasks and tasks without SQL or bindings.
   One writer with two results and three outgoing edges produces six rows.
   The last column checks whether THIS result appears in THIS expression.
   A variable may also be populated by an earlier, nonadjacent task.
*/
SELECT T.RefID, T.TaskName AS SourceTask, S.StatementSource,
       B.ResultName, B.VariableName, E.Expr AS EdgeExpression,
       D.TaskName AS DestinationTask, E.ToRef,
       CASE WHEN B.VariableName IS NULL OR E.Expr IS NULL THEN NULL
            WHEN CHARINDEX(N'@[' + B.VariableName + N']', E.Expr) > 0 THEN 1
            ELSE 0 END AS MentionsBoundVariable
FROM @Tasks AS T
LEFT JOIN @SqlTasks AS S ON S.RefID = T.RefID
LEFT JOIN @Bindings AS B ON B.RefID = T.RefID
LEFT JOIN @Edges AS E ON E.FromRef = T.RefID
LEFT JOIN @Tasks AS D ON D.RefID = E.ToRef
ORDER BY T.RefID, E.ToRef, B.ResultName;

/* 9. TRACE A VARIABLE ---------------------------------------------------
   Set @Focus near the top to a name from step 6, without @[ ].
   Search independently for writers and readers. A match is a candidate.
   Verify scope, execution path and later assignments. This text search
   covers bracketed references only and does not parse expression syntax.
*/
SELECT B.VariableName, B.RefID AS WriterRef, B.ResultName, S.StatementSource
FROM @Bindings AS B
LEFT JOIN @SqlTasks AS S ON S.RefID = B.RefID
WHERE B.VariableName = @Focus;

SELECT @Focus AS VariableName, FromRef, ToRef, Expr
FROM @Edges
WHERE CHARINDEX(N'@[' + @Focus + N']', Expr) > 0;

/* 10. CHECKS ------------------------------------------------------------
   The fixture should produce 3 executables, 3 SQL tasks, 1 binding,
   2 edges and 0 unresolved edges. Check writes User::Approved from
   column 0. Check -> Publish requires success AND a true value.
   The configured SELECT returns False. If the preceding tasks succeed,
   Publish would be skipped. This script never runs that SELECT.

   An empty SQL grid may indicate other task types, a different namespace,
   encrypted content or a different XML format. Inspect the XML before
   concluding there is no SQL. A missing edge can also indicate a nested
   scope or a handler outside the paths covered here.
*/
SELECT (SELECT COUNT(*) FROM @Tasks) AS Executables,
       (SELECT COUNT(*) FROM @SqlTasks) AS SqlTasks,
       (SELECT COUNT(*) FROM @Bindings) AS ResultBindings,
       (SELECT COUNT(*) FROM @Edges) AS Edges,
       (SELECT COUNT(*) FROM @Edges AS E
        WHERE NOT EXISTS (SELECT 1 FROM @Tasks AS T WHERE T.RefID = E.FromRef)
           OR NOT EXISTS (SELECT 1 FROM @Tasks AS T WHERE T.RefID = E.ToRef)
       ) AS UnresolvedEdges;

/*
  NEXT INVESTIGATIONS
  - For EXEC calls, inspect procedure definitions and dependencies separately.
  - For dynamic SQL, check variable assignments and property expressions.
  - For data flows, inspect pipeline components and column mappings separately.
  - Compare the deployed version, resolved parameters and execution messages
    before inferring which branch ran or which database was modified.

  MICROSOFT LEARN
  https://learn.microsoft.com/en-us/sql/t-sql/xml/with-xmlnamespaces
  https://learn.microsoft.com/en-us/sql/t-sql/xml/nodes-method-xml-data-type
  https://learn.microsoft.com/en-us/sql/t-sql/xml/value-method-xml-data-type
  https://learn.microsoft.com/en-us/sql/integration-services/control-flow/execute-sql-task
  https://learn.microsoft.com/en-us/sql/integration-services/control-flow/precedence-constraints
*/
