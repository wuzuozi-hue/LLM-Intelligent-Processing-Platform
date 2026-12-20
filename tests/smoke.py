import sqlite3, subprocess
from pathlib import Path
import io, json, sys, uuid
from urllib import request, parse, error
from openpyxl import Workbook
import os
base='http://127.0.0.1:'+str(int(os.getenv('LAB_PORT','8000')))
marker=uuid.uuid4().hex[:8]
nick='smoke'+marker
pw='Test9'+uuid.uuid4().hex[:12]
email=nick+'@example.invalid'
def call(path, data=None, raw=None, method=None, check=True):
    if data is not None:
        data={'requestId': 'smoke-'+marker, **data}
        raw=json.dumps(data).encode()
    headers={'Content-Type': 'application/json' if data is not None else 'application/octet-stream'}
    req=request.Request(base+path,raw,headers,method=method)
    try:
        resp=request.urlopen(req,timeout=45)
    except error.HTTPError as ex:
        raise RuntimeError(f'{path.split("?")[0]} returned HTTP {ex.code}: {ex.read().decode()[:500]}') from None
    with resp:
        result=resp.read()
    if not check:
        return result
    obj=json.loads(result)
    if obj.get('errorCode',0)!=0:
        raise RuntimeError(f'{path.split("?")[0]}: {obj.get("errorCode")} {obj.get("errorMsg")}')
    return obj
assert call('/health')['service']=='GatewayService'
assert b'Chat2Excel' in call('/',check=False)
print('Gateway and HTML OK', flush=True)
call('/api/user/valid/nickname',{'nickname':nick})
call('/api/user/register',{'nickname':nick,'email':email,'password':pw})
sid=call('/api/user/passwd/login',{'username':nick,'password':pw})['result']['sessionId']
print('Register and password login OK', flush=True)
call('/api/ai/models',{'sessionId':sid})
print('AI model-list endpoint OK', flush=True)
workbook=Workbook()
workbook.active.append(['item','quantity'])
workbook.active.append(['smoke_probe',11])
if '--retry' in sys.argv:
    workbook.active.title='Data-A'
    workbook.create_sheet('Data_A').append(['item','quantity'])
buffer=io.BytesIO()
workbook.save(buffer)
body=buffer.getvalue()
dbid=cid=fid=None
try:
    fid=call('/api/file/upload/info',{'sessionId':sid,'fileInfo':{'filename':'smoke.xlsx','fileExt':'xlsx','fileSize':len(body)}})['result']['fileId']
    query='?'+parse.urlencode({'requestId':'smoke-'+marker,'sessionId':sid,'fileId':fid})
    if '--retry' in sys.argv:
        import time
        states=[call('/api/file/upload'+query+'&background',raw=body)['data']['state']]
        for _ in range(30):
            time.sleep(1)
            states.append(call('/api/file/upload'+query+'&poll',raw=b'')['data']['state'])
            if states[-1]=='failed':
                break
        print('Import states',states)
        assert 'retry' in states and states[-1]=='failed'
        raise SystemExit(0)
    call('/api/file/upload'+query,raw=body)
    print('Excel upload OK', flush=True)
    result=call('/api/file/preview',{'sessionId':sid,'fileId':fid,'pageNumber':1,'pageSize':25})['result']
    assert 'smoke_probe' in json.dumps(result,ensure_ascii=False)
    assert call('/api/file/download'+query,check=False)==body
    print('Excel preview and exact download OK', flush=True)
    db = sqlite3.connect(':memory:')
    db.execute('create table sample (qty integer)')
    db.execute('insert into sample values (42)')
    db.commit()
    args = {'sessionId':sid, 'requestId':marker}
    dbid = call('/api/file/sqlite/upload?'+parse.urlencode(dict(args,filename='test.db')),raw=db.serialize())['result']['fileId']
    db.close()
    cid = call('/api/db/connect',dict(args,database={'type':'SQLite','SQLite':{'fileId':dbid,'readonly':True}}))['result']['connectionId']
    tables = call('/api/db/tables?'+parse.urlencode(dict(args, dbConnectId=cid)))['result']['tables']
    assert 'sample' in tables
    schema = call('/api/db/table/data',dict(args,dbConnectId=cid,tableName='sample',pageNumber=1,pageSize=10,forceOriginal=False))['result']['tableSchema']
    assert str(schema['tableData']['rows'][0][0]) == '42'
    print('SQLite upload, connect, tables and preview OK')
    if '--ui' in sys.argv:
        subprocess.run(['node',str(Path(__file__).with_name('ui.cjs'))], input=json.dumps(dict(base=base,sid=sid,file=result,schema=schema)).encode(),check=True)
finally:
    if cid:
        try: call('/api/db/disconnect',dict(args,connectionId=cid))
        except Exception as e: print('Disconnect:',e,file=sys.stderr)
    if dbid:
        try: call('/api/file/'+dbid+'?'+parse.urlencode(dict(args,fileId=dbid)),method='DELETE')
        except Exception as e: print('SQLite cleanup:',e,file=sys.stderr)
    if fid:
        try: call('/api/file/'+fid+query,method='DELETE')
        except Exception as e: print('File cleanup:',e,file=sys.stderr)
    try: call('/api/user/logout',{'sessionId':sid})
    except Exception as e: print('Test logout:',e,file=sys.stderr)
    print('Smoke user:',nick,flush=True)
