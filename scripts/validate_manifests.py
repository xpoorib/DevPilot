#!/usr/bin/env python3
"""Offline manifest validator. Mirrors lib/core/security/manifest_schema.dart
without requiring a Dart SDK; used in CI as a fast pre-check."""

import json, re, sys
ID = re.compile(r'^[a-z0-9][a-z0-9_]{0,48}$')
PK = {'winget','chocolatey','scoop','http_archive'}
DK = {'probe','path_lookup','registry'}
CAP = {'detect','version_list','install','uninstall','update','switch_version','verify','project_versions','rollback'}
HOSTS = {'nodejs.org','go.dev','dl.google.com','storage.googleapis.com','dotnetcli.azureedge.net','dotnetcli.blob.core.windows.net','cdn.azul.com','api.adoptium.net','github.com','objects.githubusercontent.com','static.rust-lang.org','ziglang.org','julialang-s3.julialang.org','www.python.org','downloads.python.org','getcomposer.org','get.scoop.sh'}

errors=[]; warnings=[]; ids={}
def https(u): 
    return u.startswith('https://') and len(u)>10

def check_tool(t, src):
    tid=t.get('id','?')
    if not ID.match(tid): errors.append(f'{src}: bad id {tid}')
    if tid in ids: errors.append(f'{src}: duplicate id {tid}')
    ids[tid]=src
    for k in ('name','category','description','website','documentation'):
        if not t.get(k): errors.append(f'{src}/{tid}: missing {k}')
    if t.get('category') not in {'language','framework','sdk','runtime','package_manager','developer_tool'}:
        errors.append(f'{src}/{tid}: bad category {t.get("category")}')
    for k in ('website','documentation'):
        if t.get(k) and not https(t[k]): errors.append(f'{src}/{tid}: {k} not https: {t[k]}')
    for r in t.get('detection',[]):
        if r.get('kind') not in DK: errors.append(f'{src}/{tid}: bad detection kind {r.get("kind")}')
        if r.get('kind')!='registry' and not r.get('executable'): errors.append(f'{src}/{tid}: detection missing executable')
        vp=r.get('versionPattern')
        if vp:
            try: re.compile(vp)
            except re.error as e: errors.append(f'{src}/{tid}: bad regex {vp}: {e}')
        for a in r.get('arguments',[]):
            if re.search(r'[;&|`$<>\r\n]', a): errors.append(f'{src}/{tid}: forbidden char in detection arg {a!r}')
    vp=t.get('versionPattern')
    if vp:
        try: re.compile(vp, re.M)
        except re.error as e: errors.append(f'{src}/{tid}: bad top regex {vp}: {e}')
    for p in t.get('providers',[]):
        if p.get('kind') not in PK: errors.append(f'{src}/{tid}: bad provider kind {p.get("kind")}')
        if not p.get('id'): errors.append(f'{src}/{tid}: provider missing id')
        if p.get('kind') in ('winget','chocolatey','scoop'):
            if not p.get('packageId'): errors.append(f'{src}/{tid}: provider {p.get("id")} missing packageId')
        if p.get('kind')=='http_archive':
            u=p.get('downloadUrlTemplate','')
            if not u: errors.append(f'{src}/{tid}: archive missing url template')
            else:
                sample=u.replace('{version}','1.0.0').replace('{arch}','x64').replace('{ext}','zip')
                if not https(sample): errors.append(f'{src}/{tid}: archive url not https {sample}')
                host=re.sub(r'^https://','',sample).split('/')[0]
                if not any(host==h or host.endswith('.'+h) for h in HOSTS): errors.append(f'{src}/{tid}: untrusted archive host {host}')
            if not p.get('archiveKind'): errors.append(f'{src}/{tid}: archive missing archiveKind')
            if not p.get('checksumUrlTemplate'): warnings.append(f'{src}/{tid}: archive without checksum')
    for c in t.get('capabilities',[]):
        if c not in CAP: errors.append(f'{src}/{tid}: unknown capability {c}')
    for d in t.get('dependencies',[]):
        if not ID.match(d.get('toolId','')): errors.append(f'{src}/{tid}: bad dependency id')
    for r in t.get('resources',[]):
        if not https(r.get('url','')): errors.append(f'{src}/{tid}: resource not https {r.get("url")}')

tools=[]
for f in ['languages','sdks_runtimes','package_managers','developer_tools']:
    path=f'assets/manifests/tools/{f}.json'
    data=json.load(open(path))
    if not isinstance(data,list): errors.append(f'{path}: not a list')
    for t in data:
        tools.append((t,path)); check_tool(t,path)

fw=json.load(open('assets/manifests/frameworks/frameworks.json'))
if not isinstance(fw,dict) or 'items' not in fw: errors.append('frameworks: missing items')
for item in fw['items']:
    check_tool(item['tool'],'frameworks')
    if not item.get('ecosystem'): errors.append(f'frameworks/{item["tool"]["id"]}: missing ecosystem')
    if not item.get('installInstructions'): errors.append(f'frameworks/{item["tool"]["id"]}: missing installInstructions')
    for r in item.get('requires',[]):
        if not ID.match(r.get('toolId','')): errors.append(f'frameworks: bad require id')

all_ids={t['id'] for t,_ in tools}|{i['tool']['id'] for i in fw['items']}
for t,src in tools:
    for d in t.get('dependencies',[]):
        if d['toolId'] not in all_ids: warnings.append(f'{t["id"]}: dependency {d["toolId"]} not in catalogue')
for i in fw['items']:
    for r in i.get('requires',[]):
        if r['toolId'] not in all_ids: warnings.append(f'{i["tool"]["id"]}: requires {r["toolId"]} not in catalogue')

print(f'tools={len(tools)} frameworks={len(fw["items"])}')
print(f'ERRORS={len(errors)}')
for e in errors: print('  E', e)
print(f'WARNINGS={len(warnings)}')
for w in warnings: print('  W', w)
sys.exit(1 if errors else 0)
