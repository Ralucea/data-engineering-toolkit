#!/usr/bin/env python3
"""Convert the DSGVO dependency CSV into two local SVG diagrams.

Usage: python dependency_graphs.py DSGVO_dependencies.csv
Optional: --output-dir graphs
Python 3.9+, standard library only. No database or internet connection.
"""
import argparse
import csv
import math
import re
import textwrap
from collections import defaultdict
from pathlib import Path
from xml.sax.saxutils import escape

COLORS = {
    'PROCEDURE': ('#eee7fa', '#6840a0'),
    'FUNCTION': ('#e1efff', '#215e9a'),
    'VIEW': ('#e0f3f0', '#20756d'),
    'MATERIALIZED VIEW': ('#e0f3f0', '#20756d'),
    'TABLE': ('#e5f4e7', '#327442'),
    'FOREIGN TABLE': ('#e5f4e7', '#327442'),
    'REMOTE OBJECT': ('#fff0dd', '#a76216'),
    'SYSTEM FUNCTION': ('#edf0f4', '#536278'),
    'SYSTEM / EXTENSION FUNCTION': ('#edf0f4', '#536278'),
    'FUNCTION / PROCEDURE': ('#fff3d4', '#946215'),
    'UNKNOWN RELATION': ('#fff3d4', '#946215'),
    'UNKNOWN': ('#edf0f4', '#536278'),
}
CALL_TYPES = {'PROCEDURE','FUNCTION','SYSTEM FUNCTION',
              'SYSTEM / EXTENSION FUNCTION','FUNCTION / PROCEDURE'}
REL_TYPES = {'VIEW','MATERIALIZED VIEW','TABLE','FOREIGN TABLE',
             'REMOTE OBJECT','UNKNOWN RELATION'}
WRITE_OPS = {'INSERT','UPDATE','DELETE','TRUNCATE','MERGE','REFRESH'}
READ_OPS = {'SELECT','READ'}
FONT = 'Segoe UI, Arial, sans-serif'

def xml(s):
    return escape(re.sub(r'[\x00-\x08\x0b\x0c\x0e-\x1f]', '', str(s)))

def lines(s, width=35):
    return textwrap.wrap(s, width=width, break_long_words=True,
                         break_on_hyphens=False) or ['']

def node_height(name):
    return max(58, 36 + 16 * len(lines(name)))

def uncertain(status):
    return any(s in status.upper() for s in ('AMBIGUOUS','UNRESOLVED','REVIEW','UNPARSED','DEPTH LIMIT'))

def read_rows(path):
    with path.open(encoding='utf-8-sig', newline='') as f:
        sample = f.read(16384); f.seek(0)
        header = sample.splitlines()[0] if sample else ''
        delim = ';' if header.count(';') >= header.count(',') else ','
        reader = csv.DictReader(f, delimiter=delim)
        required = {'Level','Parent object','Operation','Target object','Target type'}
        if not required.issubset(set(reader.fieldnames or [])):
            raise ValueError('CSV does not have the required dependency analyzer columns: '+', '.join(sorted(required)))
        rows = []
        for r in reader:
            r = {k: (v or '').strip() for k,v in r.items() if isinstance(k,str)}
            if r.get('Target object'):
                rows.append(r)
        return rows

class SVG:
    def __init__(self,width,height,title,subtitle):
        self.width=width; self.height=height
        self.edges=[]; self.nodes=[]
        self.header=[
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" font-family="{FONT}">',
            '<defs><marker id="arrow" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto" markerUnits="userSpaceOnUse"><path d="M0 0 L8 4 L0 8 Z" fill="#62748a"/></marker>'
            '<marker id="read" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto" markerUnits="userSpaceOnUse"><path d="M0 0 L8 4 L0 8 Z" fill="#20756d"/></marker>'
            '<marker id="write" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto" markerUnits="userSpaceOnUse"><path d="M0 0 L8 4 L0 8 Z" fill="#a76216"/></marker></defs>',
            f'<rect width="{width}" height="{height}" fill="#ffffff"/>',
            f'<text x="30" y="34" font-size="24" font-weight="700" fill="#182c3f">{xml(title)}</text>',
            f'<text x="30" y="57" font-size="13" fill="#526477">{xml(subtitle)}</text>',
        ]
    def text(self,x,y,s,size=13,color='#1e3448',weight='400',anchor='start',layer=None):
        target=self.nodes if layer is None else layer
        target.append(f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-size="{size}" fill="{color}" font-weight="{weight}">{xml(s)}</text>')
    def box(self,x,y,w,h,kind,name,extra=''):
        fill,stroke=COLORS.get(kind,COLORS['UNKNOWN'])
        self.nodes.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="{fill}" stroke="{stroke}" stroke-width="1.2"/>')
        self.text(x+12,y+17,kind+(' • '+extra if extra else ''),10,stroke,'700')
        for k,line in enumerate(lines(name)):
            self.text(x+12,y+36+k*16,line,13,'#172a3d','600')
    def edge(self,x1,y1,x2,y2,operation,status='',direction='call'):
        color,marker={'read':('#20756d','read'),'write':('#a76216','write')}.get(direction,('#62748a','arrow'))
        if uncertain(status): dash=' stroke-dasharray="5 4"'
        else: dash=''
        mid=(x1+x2)/2
        # The cubic starts and ends horizontally, suitable for both arrow directions.
        self.edges.append(f'<path d="M{x1} {y1} C{mid} {y1}, {mid} {y2}, {x2} {y2}" fill="none" stroke="{color}" stroke-width="1.5" marker-end="url(#{marker})"{dash}><title>{xml(operation+" | "+status)}</title></path>')
        # Labels in the gap near the target; white halo keeps strokes legible.
        # Shortened display is backed by full text in the edge tooltip.
        label=operation if len(operation)<=45 else operation[:42]+'…'
        tx=mid; ty=y2-7
        self.nodes.append(f'<text x="{tx}" y="{ty}" text-anchor="middle" font-size="11" fill="{color}" font-weight="600" stroke="white" stroke-width="3" paint-order="stroke">{xml(label)}</text>')
    def save(self,path):
        path.write_text('\n'.join(self.header+self.edges+self.nodes+['</svg>']),encoding='utf-8')

def get_types(rows):
    kinds={}
    for r in rows:
        n,k=r['Target object'],r['Target type']
        if n not in kinds or kinds[n] in ('UNKNOWN','FUNCTION / PROCEDURE','UNKNOWN RELATION'):
            kinds[n]=k
    return kinds

def group_edges(rows, valid):
    # Deduplicate repeated static references while keeping different operations.
    by_parent=defaultdict(dict)
    for r in rows:
        p,t,op,k=r['Parent object'],r['Target object'],r['Operation'],r['Target type']
        if not p or k not in valid: continue
        key=(t,k)
        item=by_parent[p].setdefault(key,{'name':t,'type':k,'ops':defaultdict(set)})
        item['ops'][op].add(r.get('Status',''))
    return by_parent

def op_label(item):
    return ' / '.join(item['ops'])
def status_label(item):
    return '; '.join(sorted({s for ss in item['ops'].values() for s in ss if s}))

def call_graph(rows,types,path):
    grouped=group_edges(rows,CALL_TYPES)
    roots=list(dict.fromkeys(r['Target object'] for r in rows if r['Operation']=='START'))
    if not roots:
        targets={i['name'] for children in grouped.values() for i in children.values()}
        roots=[p for p in grouped if p not in targets] or list(grouped)[:1]
    # Expand each routine once. Subsequent occurrences remain visible as references,
    # avoiding exponential duplication or infinite recursion in shared/cyclic calls.
    seen=set()
    def build(n,depth=0,ancestors=frozenset(),incoming=None):
        typ=types.get(n,'UNKNOWN')
        extra=''
        if n in ancestors: extra='cycle'
        elif n in seen: extra='see first occurrence'
        elif depth>=40: extra='depth limit'
        node={'name':n,'type':typ,'depth':depth,'extra':extra,
              'incoming':incoming,'children':[], 'h':node_height(n)}
        if not extra:
            seen.add(n)
            for item in grouped.get(n,{}).values():
                node['children'].append(build(item['name'],depth+1,ancestors|{n},item))
        return node
    forest=[build(r) for r in roots]
    # Include any call islands present in a separately concatenated CSV.
    forest.extend(build(p) for p in grouped if p not in seen)
    w=300; gap=245; top=94; spacing=17
    def measure(n):
        child_span=sum(measure(c) for c in n['children'])+max(0,len(n['children'])-1)*spacing
        n['span']=max(n['h'],child_span)
        return n['span']
    def place(n,y):
        n['x']=30+n['depth']*(w+gap); n['y']=y+(n['span']-n['h'])/2
        children=n['children']
        cy=y+(n['span']-sum(c['span'] for c in children)-max(0,len(children)-1)*spacing)/2
        for c in children:
            place(c,cy); cy+=c['span']+spacing
    allnodes=[]
    def collect(n):
        allnodes.append(n)
        for c in n['children']: collect(c)
    y=top
    for root in forest:
        measure(root);place(root,y);collect(root);y+=root['span']+35
    width=max(760, max((n['x']+w+30 for n in allnodes),default=760))
    s=SVG(int(width),int(max(145,y+15)),'Call hierarchy',
          'Caller → callee  |  Dashed edges: candidate needs review  |  Repeated routines: see first occurrence')
    if not allnodes: s.text(30,108,'No calls found.')
    for n in allnodes:
        for c in n['children']:
            i=c['incoming']
            s.edge(n['x']+w,n['y']+n['h']/2,c['x'],c['y']+c['h']/2,op_label(i),status_label(i))
    for n in allnodes:
        s.box(n['x'],n['y'],w,n['h'],n['type'],n['name'],n['extra'])
    s.save(path)
    return len(allnodes)

def data_graph(rows,types,path):
    grouped=group_edges(rows,REL_TYPES)
    w=300; left=30; right=620; gap=22
    # Group by actual parent. Separate read from write arrows even if target is identical.
    groups=[]
    for parent,entries in grouped.items():
        edges=[]
        for item in entries.values():
            for kind in ('read','write','other'):
                ops={}
                for op,status in item['ops'].items():
                    final=op.upper().rsplit(' / ',1)[-1].removeprefix('REMOTE_')
                    d='read' if final in READ_OPS else 'write' if final in WRITE_OPS else 'other'
                    if d==kind: ops[op]=status
                if ops: edges.append(({**item,'ops':ops},kind))
        if edges: groups.append((parent,edges))
    H=100
    for parent,edges in groups:
        H+=max(node_height(parent),sum(node_height(i['name'])+gap for i,_ in edges)-gap)+60
    s=SVG(970,max(150,H),'Data lineage / relation access',
          'Read: relation → caller  |  Write: caller → relation  |  Dashed: review needed')
    y=90
    if not groups:s.text(30,110,'No relation accesses found.')
    for parent,edges in groups:
        span=max(node_height(parent),sum(node_height(i['name'])+gap for i,_ in edges)-gap)
        ph=node_height(parent); py=y+(span-ph)/2
        s.text(left,y-8,'ACCESS BY '+types.get(parent,'UNKNOWN'),11,'#526477','700')
        s.box(left,py,w,ph,types.get(parent,'UNKNOWN'),parent)
        ey=y+(span-(sum(node_height(i['name'])+gap for i,_ in edges)-gap))/2
        for item,direction in edges:
            h=node_height(item['name']); ry=ey+h/2; ly=py+ph/2
            s.box(right,ey,w,h,item['type'],item['name'])
            status=status_label(item)
            label=op_label(item)
            if direction=='read':
                # Label close to the right-hand relation, not the shared caller.
                s.edge(right,ry,left+w,ly,label,status,'read')
                # Move the label from the parent's shared height to its row.
                s.nodes.pop()
                s.text((left+w+right)/2,ry-8,label if len(label)<=45 else label[:42]+'…',11,'#20756d','600','middle')
            else:
                s.edge(left+w,ly,right,ry,label,status,'write' if direction=='write' else 'call')
            ey+=h+gap
        y+=span+60
        s.nodes.append(f'<path d="M30 {y-30} H940" stroke="#e4e9ef" stroke-width="1"/>')
    s.save(path)
    return sum(len(e) for _,e in groups)

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('csv',type=Path)
    p.add_argument('--output-dir',type=Path,default=Path('.'))
    a=p.parse_args()
    try:
        rows=read_rows(a.csv)
    except (OSError,ValueError,UnicodeError) as e:
        p.error(str(e))
    a.output_dir.mkdir(parents=True,exist_ok=True)
    types=get_types(rows)
    calls=call_graph(rows,types,a.output_dir/'call_hierarchy.svg')
    rels=data_graph(rows,types,a.output_dir/'data_lineage.svg')
    print(f'call_hierarchy.svg: {calls} displayed nodes')
    print(f'data_lineage.svg: {rels} relation access edges')
    print('Open both SVG files locally. Static candidates only; not a runtime trace.')

if __name__=='__main__':
    main()
