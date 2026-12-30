-- 00 | Pregătire în SSMS
-- Rulează în aceeași fereastră. Recreează doar tabela temporară a exercițiului.
DROP TABLE IF EXISTS #ProjectXML;
CREATE TABLE #ProjectXML (LoadID int PRIMARY KEY, ProjectData xml NOT NULL);
INSERT INTO #ProjectXML (LoadID, ProjectData)
VALUES (1, N'<Projects>
  <Project id="1" name="Alpha">
    <Budget currency="EUR">10000</Budget>
    <Manager>Maria</Manager>
    <Tasks>
      <Task id="101" status="Completed"><Name>Analysis</Name><Hours>40</Hours></Task>
      <Task id="102" status="Active"><Name>Development</Name><Hours>120</Hours></Task>
    </Tasks>
  </Project>
  <Project id="2" name="Beta">
    <Budget currency="USD">20000</Budget>
    <Manager>Andrei</Manager>
    <Tasks>
      <Task id="201" status="Completed"><Name>Design</Name><Hours>60</Hours></Task>
      <Task id="202" status="Active"><Name>Testing</Name><Hours>80</Hours></Task>
    </Tasks>
  </Project>
</Projects>');
SELECT * FROM #ProjectXML;
GO

-- 01 | Un fragment XML per proiect
-- Aștepți 2 rânduri. Compară cu o singură celulă dacă folosești doar ProjectData.query('/Projects/Project').
SELECT x.LoadID, p.c.query('.') AS ProjectXML
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c);
GO

-- 02 | Atribute și text în coloane
-- Aștepți Alpha cu 10000 EUR și Maria, Beta cu 20000 USD și Andrei.
SELECT x.LoadID,
       p.c.value('@id', 'int') AS ProjectID,
       p.c.value('@name', 'nvarchar(100)') AS ProjectName,
       p.c.value('(Budget/text())[1]', 'decimal(18,2)') AS BudgetAmount,
       p.c.value('(Budget/@currency)[1]', 'varchar(3)') AS CurrencyCode,
       p.c.value('(Manager/text())[1]', 'nvarchar(100)') AS ManagerName
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
ORDER BY ProjectID;
GO

-- 03 | Un rând per activitate
-- Aștepți 4 rânduri. Alpha are 40 + 120 ore, Beta are 60 + 80 ore.
SELECT x.LoadID,
       p.c.value('@id', 'int') AS ProjectID,
       p.c.value('@name', 'nvarchar(100)') AS ProjectName,
       t.c.value('@id', 'int') AS TaskID,
       t.c.value('@status', 'nvarchar(50)') AS TaskStatus,
       t.c.value('(Name/text())[1]', 'nvarchar(100)') AS TaskName,
       t.c.value('(Hours/text())[1]', 'int') AS Hours
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
CROSS APPLY p.c.nodes('Tasks/Task') AS t(c)
ORDER BY ProjectID, TaskID;
GO

-- 04 | Păstrez proiectele fără activități
-- Adaug un al doilea document doar în acest SELECT. Aștepți 5 rânduri, inclusiv Gamma cu TaskID NULL.
WITH Loads AS (
    SELECT LoadID, ProjectData FROM #ProjectXML
    UNION ALL
    SELECT 2, CAST(N'<Projects><Project id="3" name="Gamma"/></Projects>' AS xml)
)
SELECT x.LoadID, p.c.value('@name', 'nvarchar(100)') AS ProjectName,
       t.c.value('@id', 'int') AS TaskID
FROM Loads AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
OUTER APPLY p.c.nodes('Tasks/Task') AS t(c)
ORDER BY x.LoadID, ProjectName, TaskID;
GO

-- 05 | Filtrez după atribut
-- Aștepți un singur rând cu proiectul Alpha, inclusiv ambele activități.
SELECT x.LoadID, p.c.query('.') AS ProjectXML
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project[@id="1"]') AS p(c);
GO

-- 06 | Verific existența unui element și a textului lui
-- Aștepți Alpha și Beta cu 1 și 1, Gamma cu 0 și 0, Delta cu 1 și 0.
WITH Loads AS (
    SELECT LoadID, ProjectData FROM #ProjectXML
    UNION ALL
    SELECT 2, CAST(N'<Projects>
        <Project id="3" name="Gamma"/>
        <Project id="4" name="Delta"><Manager/></Project>
    </Projects>' AS xml)
)
SELECT x.LoadID, p.c.value('@name', 'nvarchar(100)') AS ProjectName,
       p.c.exist('Manager') AS HasManagerElement,
       p.c.exist('Manager/text()') AS HasManagerText
FROM Loads AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
ORDER BY x.LoadID, ProjectName;
GO
