#!/usr/bin/env python3
import base64
import difflib
import hashlib
import json
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path
repo = 'musnm/minis-unified'
branch = 'repair/rootless-shell-runtime-20261230'
files = {
'source-build/check_runtime_repairs.py':'__stage_tmp/source-transfer/source-build/check_runtime_repairs.py',
'src/ios/Agent/Offload/OffloadPermissionManager.swift':'__stage_tmp/source-transfer/src/ios/Agent/Offload/OffloadPermissionManager.swift',
'src/ios/MinisApp.swift':'__stage_tmp/source-transfer/src/ios/MinisApp.swift',
'src/ios/Views/Settings/OffloadPermissionSettingsView.swift':'__stage_tmp/source-transfer/src/ios/Views/Settings/OffloadPermissionSettingsView.swift',
'src/ios/Views/Settings/SettingsSheet.swift':'__stage_tmp/source-transfer/src/ios/Views/Settings/SettingsSheet.swift',
'src/ios/Views/Settings/ToolsSettingsView.swift':'__stage_tmp/source-transfer/src/ios/Views/Settings/ToolsSettingsView.swift',
'src/ios/iSH/ISHKernel.h':'__stage_tmp/source-transfer/src/ios/iSH/ISHKernel.h',
'src/ios/iSH/ISHKernel.m':'__stage_tmp/source-transfer/src/ios/iSH/ISHKernel.m'
}
base='https://api.github.com/repos/'+repo

def api(path, method='GET', body=None):
    req=urllib.request.Request(base+path,method=method,headers={'Accept':'application/vnd.github+json','X-GitHub-Api-Version':'2022-11-28','User-Agent':'minis-exact-repair-publisher'})
    if body is not None:
        req.add_header('Content-Type','application/json')
        req.data=json.dumps(body,separators=(',',':')).encode()
    with urllib.request.urlopen(req,timeout=45) as r:
        return json.loads(r.read())

def die(s):
    print(s,file=sys.stderr);sys.exit(1)
refpath='/git/ref/heads/'+urllib.parse.quote(branch,safe='/')
ref=api(refpath)
base_sha=ref['object']['sha']
if base_sha!='818c7df618bddf568479ddc4ffbd9f1bf300ad16':
    die('ref moved; refusing publication: '+base_sha)
parent=api('/git/commits/'+base_sha)
remote_tree=api('/git/trees/'+parent['tree']['sha']+'?recursive=1')
if remote_tree.get('truncated'):
    die('base tree is truncated')
entries={e['path']:e for e in remote_tree['tree']}
tree=[]
for path, localpath in files.items():
    raw=Path(localpath).read_bytes()
    local_sha=hashlib.sha1(b'blob '+str(len(raw)).encode()+b'\0'+raw).hexdigest()
    old=entries.get(path)
    if not old:
        die('missing remote file '+path)
    if old['sha']!=local_sha:
        remote=api('/git/blobs/'+old['sha'])
        original=base64.b64decode(remote['content'])
        diff=''.join(difflib.unified_diff(original.decode().splitlines(True),raw.decode().splitlines(True),fromfile='a/'+path,tofile='b/'+path))
        print('\n--- PATCH '+path+' ---\n'+diff)
        tree.append({'path':path,'mode':old['mode'],'type':'blob','sha':local_sha,'content':raw.decode()})
if len(tree)!=8:
    die('expected all eight repair files to differ; got '+str(len(tree)))
new_tree=api('/git/trees',method='POST',body={'base_tree':parent['tree']['sha'],'tree':tree})
commit=api('/git/commits',method='POST',body={'message':'Restore Pro JIT safety and settings behavior','tree':new_tree['sha'],'parents':[base_sha], 'author':{'name':'Operit Repair Agent','email':'operit-repair@users.noreply.github.com','date':'2026-12-31T15:25:01Z'},'committer':{'name':'Operit Repair Agent','email':'operit-repair@users.noreply.github.com','date':'2026-12-31T15:25:01Z'}})
api(refpath,method='PATCH',body={'sha':commit['sha'],'force':False})
verify=api(refpath)
if verify['object']['sha']!=commit['sha']:
    die('ref verification failed')
print('PUBLISHED='+commit['sha'])
