# SQL Server • XML și XQuery pentru DWH

**Prima întrebare înainte de a scrie SQL este „Ce reprezintă un rând din rezultat?”** Același document poate produce un rând per încărcare, două per încărcare dacă aleg proiectele din exemplu sau patru dacă aleg activitățile.

Deschide [XQuery.sql](XQuery.sql) în SSMS. Rulează secțiunea 00 o dată, apoi selectează pe rând fiecare exercițiu și apasă F5 în aceeași fereastră. Dacă schimbi conexiunea, rulează din nou 00. Datele sunt fictive. Pregătirea recreează tabela temporară locală `#ProjectXML`. Exercițiile 01–06 sunt doar pentru citire.

## Cum citesc o cutie

```xml
<Project id="1" name="Alpha">
    <Budget currency="EUR">10000</Budget>
    <Manager>Maria</Manager>
</Project>
```

| Bucată din XML | Termen | Analogie |
|---|---|---|
| `<Budget currency="EUR">10000</Budget>` | Element | Cutia întreagă |
| `<Budget currency="EUR">` | Opening tag | Deschid cutia și văd eticheta |
| `currency="EUR"` | Attribute | Pe etichetă scrie EUR |
| `10000` | Text node | Ce scrie pe hârtia din cutie |
| `</Budget>` | Closing tag | Închid cutia |

Elementul, atributul și textul sunt noduri. Delimitatorii arată unde începe și unde se termină elementul. În documentul complet, cutia exterioară este `Projects`. În ea se repetă `Project`, iar în fiecare `Tasks` se repetă `Task`.

## Cum aleg metoda

| Ce vreau să obțin | Ce folosesc |
|---|---|
| Ambele proiecte într-o singură celulă XML | `x.ProjectData.query('/Projects/Project')` |
| Câte un rând pentru fiecare proiect | `.nodes('/Projects/Project')` cu `CROSS APPLY` |
| Cutia curentă cu tot ce conține | `p.c.query('.')` |
| O coloană SQL de tip int | `p.c.value('@id','int')` |
| O verificare de existență | `p.c.exist('Manager')` |
| Proiectul chiar dacă lipsesc activitățile | `OUTER APPLY` la nivelul activităților |

## Cum citesc expresia din FROM

```sql
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
CROSS APPLY p.c.nodes('Tasks/Task') AS t(c)
```

1. Pentru fiecare încărcare din `x` citesc documentul din coloana `ProjectData`.
2. Aleg fiecare proiect. În `p(c)`, **p** este aliasul rezultatului tabelar, iar **c** este numele coloanei prin care accesez nodul curent.
3. Pornind din fiecare proiect, caut activitățile pe calea relativă `Tasks/Task`. Acum `p.c` indică proiectul, iar `t.c` indică activitatea. Astfel pot extrage ambele ID-uri pe același rând.

## Dicționar pentru citirea căilor

| Expresie | Cum o citesc |
|---|---|
| `/Projects/Project` | Pornesc din document și urmez fiecare nivel |
| `Tasks/Task` | Pornesc din nodul curent |
| `//Task` | Caut elemente Task oriunde în document |
| `.` și `..` | Nodul curent și părintele lui |
| `*` | Toate elementele copil în acest pas |
| `@name` | Atributul name al nodului curent |
| `Budget/@currency` | Atributul currency al elementului Budget |
| `Budget/text()` | Nodurile text direct din Budget |
| `Project[@id="1"]` | Proiectele cu atributul id egal cu 1 |
| `(Manager/text())[1]` | Primul nod text din secvența obținută |

`.value()` cere cel mult o valoare. Dacă secvența este goală, primești NULL. Dacă un proiect poate avea doi manageri, `[1]` îl ascunde pe al doilea. Folosește `.nodes('Manager')` când ai nevoie de toți.

## Laborator în SSMS

### 01 | Un fragment XML per proiect

Aștepți 2 rânduri. Compară cu o singură celulă dacă folosești doar ProjectData.query('/Projects/Project').

```sql
SELECT x.LoadID, p.c.query('.') AS ProjectXML
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c);
```

### 02 | Atribute și text în coloane

Aștepți Alpha cu 10000 EUR și Maria, Beta cu 20000 USD și Andrei.

```sql
SELECT x.LoadID,
       p.c.value('@id', 'int') AS ProjectID,
       p.c.value('@name', 'nvarchar(100)') AS ProjectName,
       p.c.value('(Budget/text())[1]', 'decimal(18,2)') AS BudgetAmount,
       p.c.value('(Budget/@currency)[1]', 'varchar(3)') AS CurrencyCode,
       p.c.value('(Manager/text())[1]', 'nvarchar(100)') AS ManagerName
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project') AS p(c)
ORDER BY ProjectID;
```

### 03 | Un rând per activitate

Aștepți 4 rânduri. Alpha are 40 + 120 ore, Beta are 60 + 80 ore.

```sql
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
```

### 04 | Păstrez proiectele fără activități

Adaug un al doilea document doar în acest SELECT. Aștepți 5 rânduri, inclusiv Gamma cu TaskID NULL.

```sql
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
```

### 05 | Filtrez după atribut

Aștepți un singur rând cu proiectul Alpha, inclusiv ambele activități.

```sql
SELECT x.LoadID, p.c.query('.') AS ProjectXML
FROM #ProjectXML AS x
CROSS APPLY x.ProjectData.nodes('/Projects/Project[@id="1"]') AS p(c);
```

### 06 | Verific existența unui element și a textului lui

Aștepți Alpha și Beta cu 1 și 1, Gamma cu 0 și 0, Delta cu 1 și 0.

```sql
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
```

## Trei verificări când rezultatul pare greșit

- **Lipsesc proiecte?** În 04 înlocuiește doar OUTER APPLY cu CROSS APPLY. Gamma dispare fiindcă nu există niciun Task pentru ea.
- **Bugetul s-a dublat?** Alpha are două activități. Dacă repeți bugetul pe fiecare și îl însumezi, obții 20.000 EUR în loc de 10.000 EUR. Agregă orele pe proiect înainte să aduci bugetul. Păstrează moneda când compari sume.
- **Calea nu găsește nimic?** Verifică mai întâi nodul curent cu `.query('.')`, apoi majusculele și eventualele declarații `xmlns`. Un document cu namespace poate cere o cale cu prefix declarat.
