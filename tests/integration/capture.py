# SPDX-License-Identifier: MIT
"""TC-STORE-042. Only run on a private synthetic cluster. Never export a whole database."""
import subprocess,time,json,urllib.request,os,hashlib
from pathlib import Path
results=[]
for case in ['error','success','instant']:
    trace=subprocess.check_output(['java','-cp','build','Dispatch',case],text=True,timeout=20).strip()
    req=urllib.request.Request('http://127.0.0.1:8080/api/v1/traces/'+trace,
        headers={'Authorization':'Bearer '+(Path(os.environ['TEST_KEYS'])/'read').read_text().strip()})
    for retry in range(40):
        time.sleep(.1)
        try:
            with urllib.request.urlopen(req,timeout=5) as response:
                spans=json.load(response)['items']
            if len(spans)==4: break
        except urllib.error.HTTPError as e:
            if e.code!=404: raise
    by={s['name']:s for s in spans}
    assert set(by)=={'dispatch','ARITH','arith.loop','notify'},set(by)
    assert by['ARITH']['parentSpanId']==by['dispatch']['spanId']
    assert by['arith.loop']['parentSpanId']==by['ARITH']['spanId']
    assert set(s['service'] for s in spans)=={'java','python','cobench'}
    assert all(s['traceId']==trace and s['scope'] in ('cobotel',None) and s['version'] is None for s in spans)
    results.append(dict(capture=int(time.time()*1000),spans=spans))
    print('Verified Java, COBOL and Python through collector and SQL',case)
file=Path('site/capture.json')
file.write_text(json.dumps(results,indent=2)+'\n')
print(hashlib.sha256(file.read_bytes()).hexdigest())
