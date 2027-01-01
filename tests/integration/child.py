# SPDX-License-Identifier: MIT
"""W3C context enters a real GnuCOBOL host, Python sends an overlapping sibling."""
import os, time, json, subprocess, secrets, sys, urllib.request
from pathlib import Path
trace, parent, scenario = sys.argv[1:]
key = Path(os.environ['TEST_KEYS'])/'collector'
env = dict(os.environ, OTEL_SERVICE_NAME='cobench', OTEL_TRACES_EXPORTER='otlp',
           COBOTEL_TOKEN_FILE=str(key), OTEL_EXPORTER_OTLP_TRACES_ENDPOINT='http://127.0.0.1:4318/v1/traces')
def op(verb, name='ARITH', remote=''):
    return f'1{verb:<8}0{remote:<55}{name:<128}\n'
commands = op('INIT') + op('START',remote=f'00-{trace}-{parent}-01') + op('START','arith.loop')
commands += op('END')*2+op('FLUSH')+op('STOP')
start = time.time_ns()
p = subprocess.run(['../cobotel/build/sdkdrive'],input=commands,text=True,capture_output=True,env=env,check=True)
assert len(p.stdout.splitlines())==7 and all(line.startswith('00 ') for line in p.stdout.splitlines())
end = time.time_ns()
item = dict(traceId=trace,spanId=secrets.token_hex(8),name='notify',parentSpanId=parent,
            startTimeUnixNano=str(start),endTimeUnixNano=str(end),status={'code':2 if scenario=='error' else 1})
if scenario=='instant':
    item.update(startTimeUnixNano=str(end),parentSpanId=secrets.token_hex(8))
data = {'resourceSpans':[{'resource':{'attributes':[{'key':'service.name','value':{'stringValue':'python'}}]},
                          'scopeSpans':[{'spans':[item]}]}]}
with urllib.request.urlopen(urllib.request.Request(env['OTEL_EXPORTER_OTLP_TRACES_ENDPOINT'],
    json.dumps(data).encode(),{'Content-Type':'application/json','Authorization':'Bearer '+key.read_text().strip()}), timeout=5) as resp:
    assert resp.status==200
