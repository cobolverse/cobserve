# SPDX-License-Identifier: MIT
"""Private, throwaway PostgreSQL only. Real HTTP, never mock storage."""
import os,sys,subprocess as sp,json,time,secrets,copy,urllib.request as req
from urllib.error import HTTPError
from pathlib import Path
from tempfile import TemporaryDirectory
from contextlib import ExitStack
from socket import getaddrinfo

def http(port, path, data=None, code=200, token=None, **headers):
    if isinstance(data,dict): data=json.dumps(data).encode()
    target='http://127.0.0.1:%d%s'%(port,path)
    h={'Authorization':'Bearer '+(token if token is not None else keys[port]),'Content-Type':'application/json',**headers}
    try: resp=req.urlopen(req.Request(target,data,headers=h),timeout=6)
    except HTTPError as e: resp=e
    with resp:
        b=resp.read()
        assert resp.status==code,(path,resp.status,code,b[:200])
        return json.loads(b) if b else None

def stop(p):
    p.terminate()
    p.wait(timeout=12)
def run(mode,port,tmp,stack):
    key=tmp/mode
    keys[port]=secrets.token_hex(32)
    key.write_text(keys[port]+'\n')
    key.chmod(0o600)
    env=dict(os.environ,COBSERVE_TOKEN_FILE=str(key),COBSQL_DB='dbname=cv user=cv_'+mode,
             COBSERVE_ALLOW_FILE=str(tmp/'allow'))
    if mode=='read': env['COBSERVE_ORIGIN']='http://127.0.0.1:8080'
    # TC-STORE-006 TC-STORE-007 TC-STORE-021
    for extra in [dict(COBSERVE_UNKNOWN='1'),dict(COBSERVE_ALLOW_FILE=str(tmp/'missing'))]:
        assert sp.run(['build/cobserve',mode],env=env|extra,timeout=3).returncode==2
    key.chmod(0o644)
    assert sp.run(['build/cobserve',mode],env=env,timeout=3).returncode==2
    key.chmod(0o600)
    p=sp.Popen(['build/cobserve',mode],env=env)
    stack.callback(stop,p)
    for _ in range(100):
        assert p.poll() is None,'process failed'
        try: http(port,'/live');break
        except OSError: time.sleep(.025)
    http(port,'/ready')
    return env

keys={}
I=4320
Q=8080
post='/v1/traces'
get='/api/v1/traces'
def send(body,code=200,**kw): return http(I,post,body,code,**kw)
if __name__=='__main__':
  with TemporaryDirectory() as folder,ExitStack() as stack:
    tmp=Path(folder)
    (tmp/'allow').write_text('service=cobench\nspan=ARITH\nscope=cobotel\n')
    for m,p in [('ingest',I),('read',Q)]:run(m,p,tmp,stack)
    trace=secrets.token_hex(16)
    span=dict(traceId=trace,spanId='1'*16,name='ARITH',startTimeUnixNano='9007199254740993',
              endTimeUnixNano='9223372036854775807',status={'code':2},flags=4294967295)
    def wrap(*spans):
        return {'resourceSpans':[{'resource':{'attributes':[{'key':'service.name','value':{'stringValue':'cobench'}}]},
          'scopeSpans':[{'scope':{'name':'cobotel'},'spans':list(spans)}]}]}
    # TC-STORE-008 TC-STORE-009 TC-STORE-010 TC-STORE-013
    send({},401,token=keys[Q]);send({},403,Origin='https://invalid.local')
    http(I,post,code=405);http(Q,'/bad',code=404)
    send({},415,**{'Content-Encoding':'gzip'})
    send({},415,**{'Content-Type':'text/plain'})
    # TC-STORE-014 TC-STORE-015 TC-STORE-016 TC-STORE-017 TC-STORE-018 TC-STORE-019
    for bad in [b'{',b'{"x":0,"x":1}',b'\xff',{},wrap(),wrap(*[span]*129)]:
        send(bad,400)
    for delta in [dict(traceId='0'*32),dict(spanId='F'*16),dict(parentSpanId='1'*16),
                  dict(startTimeUnixNano=42),dict(name='x'*129),dict(endTimeUnixNano='0'),
                  dict(flags=4294967296),dict(kind=6),dict(status={'code':3}),dict(record='SECRET')]:
        send(wrap(span,span|delta),400)
    path=get+'/'+trace
    http(Q,path,code=404)
    assert send(json.dumps(wrap(span)).encode().ljust(1048576))=={}
    send(b' '*1048577,413)
    # TC-STORE-020 TC-STORE-024 TC-STORE-025
    child=span|dict(spanId='2'*16,parentSpanId=span['spanId'],name='secret')
    send(wrap(span|dict(name='ignored'),child,child))
    # TC-STORE-032 TC-STORE-033 TC-STORE-034 TC-STORE-035
    now=int(time.time())
    search=f'{get}?from={now-60}&to={now+60}&service=cobench'
    a=http(Q,search)
    assert next(v for v in a['items'] if v['traceId']==trace)['spanCount']==2,a
    for arg in ['&x=1','&limit=101','&limit=1&limit=2','&before=%27']:
        http(Q,search+arg,code=400)
    rows=http(Q,path+'?limit=1')
    first=rows['items'][0]
    assert first['name']=='ARITH' and first['durationNs']==str(9223372036854775807-9007199254740993)
    end=http(Q,path+'?after='+rows['next'])
    assert end['next'] is None and end['items'][0]['name']=='redacted'
    send(wrap(*(span|dict(spanId='%016x'%i) for i in range(1,129))))
    assert len(http(Q,path+'?limit=100')['items'])==100
    print('PASS authenticated PostgreSQL, ingestion, privacy, duplicate handling, exact timing, pagination')
