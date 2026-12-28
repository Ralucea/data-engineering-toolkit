#!/usr/bin/env python3
"""Offline PostgreSQL dependency inventory. Python 3.9+, no packages.
python DSGVO_analyzer_csv.py schema.sql my_schema.my_procedure
Writes DSGVO_dependencies.csv (semicolon, UTF-8 BOM). Static candidates only.
"""
import argparse
import csv
import re
from collections import defaultdict
from pathlib import Path

# Preserve strings and dollar-quoted routine bodies as single tokens.
TOKEN = re.compile(r"""\s+|--[^\n]*|/\*|\$(?:[a-zA-Z_]\w*)?\$|[eE]'(?:\\.|''|[^'\\])*'|'(?:''|[^'])*'|"(?:""|[^"])*"|[\w$\u0080-\uffff]+|.""", re.S)
ID = re.compile(r'^(?:[a-zA-Z_\u0080-\uffff][\w$]*|"(?:""|[^"])*")$')

def tokens(text, start_line=1):
    out = []
    pos, line = 0, start_line
    while pos < len(text):
        m = TOKEN.match(text, pos)
        v, end = m.group(), m.end()
        if v == '/*':
            depth = 1
            while depth and end < len(text):
                if text.startswith('/*', end):
                    depth += 1; end += 2
                elif text.startswith('*/', end):
                    depth -= 1; end += 2
                else:
                    end += 1
            v = text[pos:end]
        elif re.fullmatch(r'\$(?:[a-zA-Z_]\w*)?\$', v):
            close = text.find(v, end)
            if close != -1:
                end = close + len(v)
                v = text[pos:end]
        if not (v.isspace() or v.startswith(('--', '/*'))):
            out.append((v, line))
        line += v.count('\n')
        pos = end
    return out

def word(t, i):
    return t[i][0].lower() if 0 <= i < len(t) else ''

def name(t, i):
    parts = []
    while i < len(t) and ID.fullmatch(t[i][0]):
        v = t[i][0]
        parts.append(v[1:-1].replace('""','"') if v.startswith('"') else v.lower())
        i += 1
        if word(t,i) != '.':
            break
        if i+1 >= len(t) or not ID.fullmatch(t[i+1][0]):
            break
        i += 1
    return '.'.join(parts), i

def closeparen(t, i):
    depth = 0
    for j in range(i,len(t)):
        if word(t,j)=='(': depth += 1
        elif word(t,j)==')':
            depth -= 1
            if depth==0: return j
    return len(t)

def literal(v):
    if v.startswith("'"): return v[1:-1].replace("''","'")
    if v[:2].lower()=="e'":
        return v[2:-1].replace("''","'")  # Escape SQL may need manual review.
    m = re.match(r'^\$(?:[a-zA-Z_]\w*)?\$', v)
    if m and v.endswith(m.group()) and len(v)>len(m.group()):
        return v[len(m.group()):-len(m.group())]
    return None

def statements(t):
    start=0
    for i,(v,_) in enumerate(t):
        if v==';':
            yield t[start:i]; start=i+1
    if start<len(t): yield t[start:]

def inventory(text):
    objects={}
    for s in statements(tokens(text)):
        for i in range(len(s)):
            if word(s,i)!='create': continue
            j=i+1
            while word(s,j) in ('or','replace','unlogged','temp','temporary','foreign','materialized'):
                j+=1
            kind=word(s,j)
            if kind not in ('function','procedure','table','view'): continue
            typ='MATERIALIZED VIEW' if kind=='view' and word(s,j-1)=='materialized' else kind.upper()
            if kind=='table' and word(s,j-1)=='foreign': typ='FOREIGN TABLE'
            n,k=name(s,j+1)
            if not n: break
            key=n; body=[]; status=''
            if kind in ('function','procedure') and word(s,k)=='(':
                end=closeparen(s,k)
                # Retain overload signatures, but never export literal defaults.
                sig=' '.join('[literal]' if literal(v) is not None else v for v,_ in s[k+1:end])
                key=n+'('+sig+')'
                lang=''
                for z in range(end+1,len(s)-1):
                    if word(s,z)=='language': lang=word(s,z+1)
                    if word(s,z)=='as':
                        raw=literal(s[z+1][0])
                        if raw is not None: body=tokens(raw,s[z+1][1])
                if lang and lang not in ('sql','plpgsql'):
                    body=[]; status='unsupported language: '+lang
                elif not body: status='routine body not parsed'
            elif kind=='view':
                # AS after optional column list and WITH clauses.
                depth=0
                for z in range(k,len(s)):
                    if word(s,z)=='(': depth+=1
                    elif word(s,z)==')': depth-=1
                    elif word(s,z)=='as' and depth==0:
                        body=s[z+1:]; break
                if not body: status='view definition not parsed'
            objects[key]={'name':n,'type':typ,'body':body,'line':s[i][1],'status':status}
            break
    return objects

KEYWORDS=set('if elsif while for loop case when then else end begin exception return returns select from where join on as in exists not and or distinct over partition order group filter values into insert update delete truncate merge table using lateral array row cast coalesce nullif greatest least extract substring trim position overlay current_date current_timestamp raise execute format type record varchar numeric integer text char decimal timestamp interval boolean json jsonb date time character varying set reset with union having limit offset fetch call perform constraint primary unique check references conflict do language declare variadic only'.split())

def build_lookup(objects):
    by_name=defaultdict(list)
    for k,obj in objects.items():
        n=obj['name']
        for alias in {n,n.rsplit('.',1)[-1]}: by_name[alias].append(k)
    return by_name

def events(t,objects,lookup,remote=False,depth=0):
    out=[]
    def add(i,op,target,typ='UNKNOWN',status='REVIEW',child=None):
        out.append((t[i][1],op,target,typ,status,child))
    def relation(i,n,op):
        if remote:
            add(i,'REMOTE_'+op,n,'REMOTE OBJECT','LITERAL SQL'); return
        matches=[k for k in lookup.get(n,[]) if objects[k]['type'] not in ('FUNCTION','PROCEDURE')]
        for k in matches:
            add(i,op,k,objects[k]['type'],'AMBIGUOUS' if len(matches)>1 else 'CANDIDATE',k)
        if not matches: add(i,op,n,'UNKNOWN RELATION','UNRESOLVED / CTE / TEMP')
    for i,(raw,line) in enumerate(t):
        w=word(t,i)
        if not ID.fullmatch(raw): continue
        j=i+1; op=''
        if w=='insert' and word(t,j)=='into': op='INSERT'; j+=1
        elif w=='update' and word(t,i-1) not in ('for','do','on'): op='UPDATE'
        elif w=='delete' and word(t,j)=='from': op='DELETE'; j+=1
        elif w=='merge' and word(t,j)=='into': op='MERGE'; j+=1
        elif w=='truncate': op='TRUNCATE'
        elif w in ('from','join') and word(t,i-1)!='delete': op='SELECT'
        elif w=='using' and any(word(t,k) in ('merge','delete') for k in range(max(0,i-15),i)): op='SELECT'
        elif w=='refresh' and word(t,j)=='materialized' and word(t,j+1)=='view':
            op='REFRESH'; j+=2
            if word(t,j)=='concurrently': j+=1
        if op:
            while word(t,j) in ('only','table','lateral'): j+=1
            n,q=name(t,j)
            if n and n not in KEYWORDS and not (op=='SELECT' and word(t,q)=='('): relation(i,n,op)
            if op in ('SELECT','TRUNCATE'):
                # Handle comma-separated simple relations or aliases.
                if op=='SELECT' and word(t,q)=='as': _,q=name(t,q+1)
                elif op=='SELECT' and q<len(t) and word(t,q) not in KEYWORDS and ID.fullmatch(t[q][0]): _,q=name(t,q)
                while word(t,q)==',':
                    n,q2=name(t,q+1)
                    if not n or n in KEYWORDS: break
                    relation(i,n,op); q=q2
                    if op=='SELECT' and word(t,q)=='as': _,q=name(t,q+1)
                    elif op=='SELECT' and q<len(t) and word(t,q) not in KEYWORDS and ID.fullmatch(t[q][0]): _,q=name(t,q)
        if remote: continue
        if w=='execute':
            sql=literal(t[i+1][0]) if i+1<len(t) else None
            add(i,'EXECUTE','dynamic SQL','SQL','LITERAL / REVIEW' if sql is not None else 'UNRESOLVED')
            if sql is not None and depth<2:
                out.extend(events(tokens(sql,t[i+1][1]),objects,lookup,depth=depth+1))
        if w in ('raise','exception','commit','rollback','savepoint'):
            add(i,w.upper(),w.upper(),'CONTROL','LEXICAL')
        if word(t,i-1)=='.': continue
        n,q=name(t,i)
        if not n or word(t,q)!='(': continue
        short=n.rsplit('.',1)[-1]
        if short in KEYWORDS and '.' not in n: continue
        matches=[k for k in lookup.get(n,[]) if objects[k]['type'] in ('FUNCTION','PROCEDURE')]
        if short=='dblink' or short.startswith('dblink_'):
            add(i,short.upper(),n,'SYSTEM / EXTENSION FUNCTION','REVIEW')
            end=closeparen(t,q)
            any_sql=False
            for z in range(q+1,end):
                sql=literal(t[z][0])
                if sql and re.match(r'^\s*(select|with|insert|update|delete|truncate|merge)\b',sql,re.I):
                    remote_events=events(tokens(sql,t[z][1]),objects,lookup,remote=True)
                    for ln,operation,target,typ,status,child in remote_events:
                        out.append((ln,short.upper()+' / '+operation,target,typ,status,child))
                    any_sql=True
            if not any_sql and short in ('dblink','dblink_exec','dblink_send_query'):
                add(i,'REMOTE SQL','dynamic / unresolved query','REMOTE OBJECT','REVIEW')
            continue
        if re.match(r'^pg_(?:try_)?advisory_(?:xact_)?(?:lock|unlock)(?:_shared|_all)?$',short):
            add(i,'UNLOCK' if 'unlock' in short else 'LOCK',n,'SYSTEM FUNCTION','LEXICAL')
            continue
        # Determine immediate invocation context or closest statement marker.
        call='FUNCTION CALL'
        for z in range(i-1,max(-1,i-80),-1):
            prev=word(t,z)
            if prev in (';','begin','then','loop'): break
            if prev in ('perform','call','select','return','if','elsif','insert','update','delete','where'):
                call=prev.upper(); break
            if prev=='=' and word(t,z-1)==':': call='ASSIGN'; break
        for k in matches:
            add(i,call,k,objects[k]['type'],'AMBIGUOUS' if len(matches)>1 else 'CANDIDATE',k)
        if not matches and ('.' in n or word(t,i-1) in ('perform','call')):
            add(i,call,n,'FUNCTION / PROCEDURE','UNRESOLVED')
    return out

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('dump',type=Path)
    p.add_argument('root',help='Schema-qualified routine name, e.g. wl_de_dsgvo.search')
    p.add_argument('--output',type=Path,default=Path('DSGVO_dependencies.csv'))
    p.add_argument('--max-depth',type=int,default=25)
    p.add_argument('--encoding',default='utf-8-sig')
    a=p.parse_args()
    text=a.dump.read_text(encoding=a.encoding)
    if '\x00' in text: p.error('Use a plain-text schema-only SQL dump, not a binary dump.')
    objects=inventory(text)
    lookup=build_lookup(objects)
    roots=[k for k,v in objects.items() if v['name']==a.root and v['type'] in ('FUNCTION','PROCEDURE')]
    if not roots:
        p.error('Root routine not found. Check name, schema and the plain-text dump.')
    cache={}
    def safe(x):
        s=str(x)
        return "'"+s if s.startswith(('=','+','-','@','\t','\r')) else s
    def write(w,*row): w.writerow([safe(x) for x in row])
    count=0
    def walk(w,key,level,path,seen):
        nonlocal count
        obj=objects[key]
        if obj['status']:
            write(w,level+1,key,'REVIEW',obj['status'],'UNKNOWN',obj['line'],'UNPARSED',path)
            count+=1
        if key not in cache: cache[key]=events(obj['body'],objects,lookup)
        for ln,op,target,typ,status,child in cache[key]:
            if child in seen: status+=' / CYCLE'
            elif level+1>=a.max_depth and child and objects[child]['body']: status+=' / DEPTH LIMIT'
            newpath=path+' > '+target
            write(w,level+1,key,op,target,typ,ln,status,newpath)
            count+=1
            if child and child not in seen and level+1<a.max_depth and objects[child]['type'] not in ('TABLE','FOREIGN TABLE'):
                walk(w,child,level+1,newpath,seen|{child})
    with a.output.open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f,delimiter=';')
        w.writerow(['Level','Parent object','Operation','Target object','Target type','Dump line','Status','Path'])
        for root in roots:
            write(w,0,'','START',root,objects[root]['type'],objects[root]['line'],'AMBIGUOUS ROOT' if len(roots)>1 else 'ROOT',root)
            count+=1
            walk(w,root,0,root,{root})
    print(f'{count} rows written to {a.output} (static analysis, not runtime order).')

if __name__=='__main__': main()
