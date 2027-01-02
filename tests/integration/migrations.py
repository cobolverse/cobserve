# SPDX-License-Identifier: MIT
"""TC-STORE-023, TC-STORE-026, TC-STORE-027.

Creates and drops a uniquely named temporary database on an explicitly selected
local PostgreSQL socket. Run only against a disposable test cluster as a
superuser able to create databases and set the CV roles.
"""
import json
from concurrent.futures import ThreadPoolExecutor
import os
import secrets
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
host = os.environ.get('PGHOST', '')
if not host.startswith('/') or ',' in host or os.environ.get('PGHOSTADDR') or os.environ.get('PGSERVICE'):
    sys.exit('PGHOST must name a local test cluster socket directory')
name = 'cvtest_' + secrets.token_hex(8)
base = dict(os.environ, PGDATABASE=name, PGCONNECT_TIMEOUT='2')

def run(args, *, env=base, input=None, success=True):
    result = subprocess.run(args, cwd=ROOT, env=env, text=True, input=input,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    if (result.returncode == 0) != success:
        raise AssertionError((args, result.returncode, result.stdout[-500:], result.stderr[-500:]))
    return result.stdout.strip()

def sql(text, *, success=True):
    return run(['psql', '-XAt', '-v', 'ON_ERROR_STOP=1', '-c', text], success=success)

run(['createdb', name], env=dict(base, PGDATABASE='postgres'))
try:
    # Concurrent initializers serialize before creating the schema or ledger.
    with ThreadPoolExecutor(max_workers=2) as pool:
        jobs = [pool.submit(run, ['bash', 'scripts/migrate.sh']) for _ in range(2)]
        for job in jobs:
            job.result()
    run(['bash', 'scripts/migrate.sh'])
    assert sql('SELECT count(*) FROM public.cv_versions WHERE version=1') == '1'
    original = sql('SELECT digest FROM public.cv_versions WHERE version=1')
    sql("UPDATE public.cv_versions SET digest='invalid' WHERE version=1")
    run(['bash', 'scripts/migrate.sh'], success=False)
    assert sql('SELECT count(*) FROM cv.retention') == '1'
    sql("UPDATE public.cv_versions SET digest='" + original + "' WHERE version=1")
    run(['bash', 'scripts/migrate.sh'])

    for role, forbidden in {
        'cv_ingest': ['SELECT * FROM cv.visible', 'SELECT * FROM cv.claims',
                      'SELECT cv.maintain(7,true,false)', 'CREATE TABLE cv.hijack(x int)'],
        'cv_read': ['SELECT * FROM cv.claims', 'SELECT cv.ingest(\'{}\',\'\',\'\')',
                    'SELECT cv.maintain(7,true,false)', 'CREATE TABLE cv.hijack(x int)'],
        'cv_ops': ['SELECT * FROM cv.claims', 'SELECT cv.ingest(\'{}\',\'\',\'\')',
                   'CREATE TABLE cv.hijack(x int)'],
    }.items():
        for statement in forbidden:
            sql('SET ROLE ' + role + '; ' + statement, success=False)
    assert sql('SET ROLE cv_read; SELECT count(*) FROM cv.visible').endswith('0')
    assert sql('SET ROLE cv_ingest; SELECT cv.ready()').endswith('t')

    trace = secrets.token_hex(16)
    span = {'traceId': trace, 'spanId': '1' * 16, 'name': 'JOB',
            'startTimeUnixNano': '1', 'endTimeUnixNano': '2'}
    def batch(spans):
        return {'resourceSpans': [{'resource': {'attributes': [
            {'key': 'service.name', 'value': {'stringValue': 'svc'}}]},
            'scopeSpans': [{'spans': spans}]}]}
    def ingest(spans, success=True):
        data = json.dumps(batch(spans), separators=(',', ':'))
        return sql("SET ROLE cv_ingest; SELECT cv.ingest($j$" + data + "$j$,'','')", success=success)
    ingest([span, dict(span, spanId='2'*16, endTimeUnixNano='0')], success=False)
    assert sql('SELECT count(*) FROM cv.claims') == '0'
    assert sql('SELECT count(*) FROM cv.spans') == '0'
    assert sql('SELECT count(*) FROM cv.stats') == '0'
    assert ingest([span]).endswith('1')
    assert ingest([dict(span, name='CHANGED')]).endswith('0')
    assert sql("SELECT received || chr(44) || duplicates FROM cv.stats") == "2,1"
    assert sql('SELECT name FROM cv.spans') == 'redacted'
    print('PASS migrations, least-privilege roles, atomic batches and first-write wins')
finally:
    run(['dropdb', '--if-exists', name], env=dict(base, PGDATABASE='postgres'))
