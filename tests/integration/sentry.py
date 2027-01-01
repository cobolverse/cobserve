# SPDX-License-Identifier: MIT
"""Disposable database and real loopback HTTP. Never use an existing cluster."""
import http.client
import json
import os
import secrets
import subprocess as sp
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack, contextmanager
from pathlib import Path

import store

ROUTE = "/api/42/envelope/"
API = "/api/v1/events"
MARK = "<script>alert('synthetic-canary')</script>"
TRACE = secrets.token_hex(16)
SPAN = secrets.token_hex(8)
BIN = "build/cobserve"
interop = "--interop" in sys.argv


def sql(text, role=None, db="cv", ok=True):
    args = ["psql", "-XAt", "-d", db, "-v", "ON_ERROR_STOP=1"]
    p = sp.run(args + (["-U", role] if role else []) + ["-c", text],
               text=True, capture_output=True, timeout=8)
    assert (p.returncode == 0) == ok, p.stderr
    return p.stdout.strip()


def pgctl(action):
    sp.run(["pg_ctl", "-D", str(tmp/"data"), "-l", str(tmp/"pg.log"),
            "-o", f"-k {tmp} -h ''", "-w", action], check=True, timeout=30)


def migrate(db="cv", ok=True):
    p = sp.run(["scripts/migrate.sh"], env=dict(os.environ, PGDATABASE=db),
               capture_output=True, timeout=15)
    assert (p.returncode == 0) == ok, p.stderr


def migrations():
    # TC-SENTRY-012. Force a collision half way through the v1 upgrade.
    import hashlib
    one = Path("migrations/001.sql").read_text()
    digest = hashlib.sha256(one.encode()).hexdigest()
    sp.run(["createdb", "upgrade"], check=True)
    def old(q):
        return sql(q, db="upgrade")
    old("BEGIN; CREATE TABLE public.cv_versions(version int PRIMARY KEY,digest text NOT NULL);"
        + one + f"INSERT INTO public.cv_versions VALUES (1,'{digest}'); COMMIT")
    old("INSERT INTO cv.stats VALUES (current_date,123,0); CREATE TABLE cv.events(x int)")
    migrate("upgrade", False)
    assert old("SELECT to_regclass('cv.project') IS NULL") == "t"
    old("DROP TABLE cv.events")
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(migrate, ["upgrade", "upgrade"]))
    assert old("SELECT received FROM cv.stats") == "123"
    old("UPDATE public.cv_versions SET digest='bad' WHERE version=1")
    migrate("upgrade", False)
    old("DELETE FROM public.cv_versions WHERE version=1")
    migrate("upgrade", False)
    sp.run(["createdb", "cv"], check=True)
    migrate()
    migrate()
    assert sql("SELECT version FROM public.cv_versions ORDER BY version") == "1\n2"
    # TC-SENTRY-013. Denials through actual role sessions, including PUBLIC.
    sql("CREATE ROLE cv_guest LOGIN")
    for role in ("cv_guest", "cv_sentry", "cv_ingest", "cv_read", "cv_ops"):
        for query in ("SELECT * FROM cv.events", "DELETE FROM cv.events"):
            sql(query, role, ok=False)
        sql("SELECT * FROM cv.visible_events", role, ok=role == "cv_read")
        if role != "cv_sentry":
            sql("SELECT cv.bind_project('42')", role, ok=False)
            sql("SELECT cv.record_event(NULL,NULL,NULL,NULL,NULL,NULL)", role, ok=False)
    sql("SELECT cv.ingest('','','')", "cv_sentry", ok=False)


def request(path=ROUTE, body=b"", status=200, port=4321, extra=None, omit=False):
    headers = {"Content-Type": "application/x-sentry-envelope"}
    if port == 4321 and not omit:
        headers["X-Sentry-Auth"] = auth
    if port == 8080 and not omit:
        headers["Authorization"] = "Bearer " + store.keys[8080]
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=7)
    try:
        connection.request("POST" if body is not None else "GET", path, body,
                                headers | (extra or {}))
        response = connection.getresponse()
        data = response.read()
        assert response.status == status, (path, status, response.status, data[:100])
        assert response.getheader("Cache-Control") == "no-store"
        if status in (429, 503):
            assert response.getheader("Retry-After") == "1"
        if status == 405:
            assert response.getheader("Allow") == "POST"
        if port == 4321 and status >= 400:
            assert not data
        return json.loads(data) if data else None
    finally:
        connection.close()


def get(path, status=200, **kw):
    return request(API + path, None, status, 8080, **kw)


def envelope(eid, **values):
    event = dict(event_id=eid, message=MARK, exception={"values": [MARK]}) | values
    return (json.dumps(dict(event_id=eid)) + '\n{"type":"event"}\n' +
            json.dumps(event) + '\n').encode()


def credentials():
    global key, auth, env
    key = secrets.token_hex(16)
    auth = f"Sentry sentry_key={key}, sentry_version=7"
    path = tmp/"sentry"
    env = dict(os.environ, COBSQL_DB="dbname=cv user=cv_sentry",
               COBSERVE_SENTRY_KEY_FILE=str(path), COBSERVE_SENTRY_PROJECT="42")
    path.write_text(key + "\n")
    path.chmod(0o600)


def invalid(**changes):
    assert sp.run([BIN, "sentry"], env=env | changes, timeout=4).returncode == 2


def startup():
    # TC-SENTRY-003
    credentials()
    path = tmp/"sentry"
    (tmp/"link").symlink_to(path)
    invalid(COBSERVE_SENTRY_KEY_FILE=str(tmp/"link"))
    invalid(COBSERVE_SENTRY_KEY_FILE=str(tmp/"absent"))
    invalid(COBSQL_DB="dbname=cv user=cv_ingest")
    for value in ("0", "01", "1"*11, "-1", ""):
        invalid(COBSERVE_SENTRY_PROJECT=value)
    assert sp.run([BIN, "sentry", "extra"], env=env, timeout=3).returncode == 2
    path.chmod(0o644)
    invalid()
    path.chmod(0o600)
    for value in (key[:-1], key+"1", key+"\n\n", key[:-1]+"G"):
        path.write_text(value)
        invalid()
    credentials()


@contextmanager
def worker():
    with open(tmp/"log", "ab") as log:
        p = sp.Popen([BIN, "sentry"], env=env, stderr=log)
        try:
            for _ in range(150):
                assert p.poll() is None
                try:
                    request("/ready", None)
                    break
                except OSError:
                    time.sleep(.02)
            else:
                raise AssertionError("worker never ready")
            yield
        finally:
            store.stop(p)
            assert p.returncode == 0, (tmp/"log").read_text()[-200:]


def protocol():
    # TC-SENTRY-004 TC-SENTRY-007 TC-SENTRY-008 TC-SENTRY-009
    eid = secrets.token_hex(16)
    body = envelope(eid).rstrip()
    request(ROUTE.replace("42", "43"), status=404)
    request("/unexpected", status=404)
    request(body=None, status=405)
    request(ROUTE+"?x=2", body, 400)
    request(body=body, status=403, extra={"Origin": "http://localhost"})
    request(body=body, status=401, omit=True)
    for wrong in (auth+", sentry_secret=x", auth+", sentry_version=7", auth[:-1]+"6",
                  "Sentry sentry_version=7", auth+", unknown=1"):
        request(body=body, status=401, extra={"X-Sentry-Auth": wrong})
    request(body=body, status=401, extra={"Authorization": "Bearer "+store.keys[8080]})
    request(body=body.replace(b"{", b'{"dsn":"x",', 1), status=401)
    for h in ({"Content-Encoding": "gzip"}, {"Content-Encoding": "br"},
              {"Content-Type": "text/plain"}):
        request(body=body, status=415, extra=h)
    for change in ({"event_id": "0"*32}, {"event_id": "A"*32}, {"event_id": "ff"},
                   {"event_id": secrets.token_hex(16)}, {"type": "transaction"},
                   {"level": "error "}, {"level": "x"}, {"contexts": {"trace": {}}}):
        request(body=envelope(eid, **change), status=400)
    request(body=body + b'\n{"type":"span"}\n{}', status=400)
    request(body=body.ljust(262145), status=413)
    assert sql("SELECT count(*) FROM cv.events") == "0"
    # TC-SENTRY-010 TC-SENTRY-011
    assert request(body=body.ljust(262144)) == {"id": eid}
    original = get("/"+eid)
    assert original["label"] == "redacted" and original["level"] == "error"
    with ThreadPoolExecutor(3) as pool:
        results = pool.map(lambda level: request(body=envelope(eid, level=level)),
                           ["warning", "debug", "info"])
        assert all(x == {"id": eid} for x in results)
    assert original == get("/"+eid)
    assert sql("SELECT count(*) FROM cv.events") == "1"
    assert MARK not in sql("SELECT * FROM cv.events")
    assert MARK not in (tmp/"log").read_text()
    return original


def reading():
    # TC-SENTRY-016 TC-SENTRY-017
    now = int(time.time())
    q = f"?from={now-60}&to={now+60}"
    for path in (q, "/"+TRACE):
        get(path, 401, omit=True)
        for wrong in (key, store.keys[4320]):
            get(path, 401, extra={"Authorization": "Bearer "+wrong})
        get(path, 403, extra={"Origin": "http://localhost"})
    assert get("?from=1&to=2") == {"items": [], "next": None}
    get("/"+TRACE, 404)
    get("/bad", 400)
    request("/api/v1/%65vents"+q+"&service=x", None, 400, 8080)
    get("/"+TRACE+"?limit=1", 400)
    for bad in ("&level=bad", "&level=error&level=info", "&limit=101", "&limit=0",
                "&before=1."+"0"*32, "&before=1", "&service=x", "&after=1."+"1"*16):
        get(q+bad, 400)
    tied = [secrets.token_hex(16) for _ in range(3)]
    for eid in tied:
        request(body=envelope(eid, level="fatal"))
    sql(f"UPDATE cv.events SET received=to_timestamp({now}) WHERE level='fatal'")
    assert not get(f"?from={now-1}&to={now}&level=fatal")["items"]
    before, seen = "", []
    while True:
        page = get(f"?from={now}&to={now+1}&level=fatal&limit=1"+before)
        seen.append(page["items"][0]["eventId"])
        if page["next"] is None:
            break
        before = "&before="+page["next"]
        assert len(seen) < 4
    assert seen == sorted(tied, reverse=True)


def retention(eid):
    # TC-SENTRY-014
    sql("UPDATE cv.events SET received=(date_trunc('day',now() AT TIME ZONE 'UTC')"
        f" - interval '7 days') AT TIME ZONE 'UTC' WHERE event_id=decode('{eid}','hex')")
    get("/"+eid, 404)
    assert sql("SELECT cardinality(cv.maintain(NULL,false,false))", "cv_ops") == "1"
    sql("SELECT cv.maintain(1,true,false)", "cv_ops", ok=False)
    assert sql("SELECT cardinality(cv.maintain(1,true,true))", "cv_ops") == "1"
    assert sql("SELECT cardinality(cv.maintain(1,true,false))", "cv_ops") == "0"
    request(body=envelope(eid, level="info"))
    assert get("/"+eid)["level"] == "info"


def resilience():
    # TC-SENTRY-015
    request("/"+"a"*2048, None, 414)
    request(status=431, extra={"X-Test": "a"*8192})
    pgctl("stop")
    request("/ready", None, 503)
    request(body=envelope(secrets.token_hex(16)), status=503)
    pgctl("start")
    time.sleep(1.1)
    request("/ready", None)
    for _ in range(80):
        conn = http.client.HTTPConnection("127.0.0.1", 4321)
        conn.request("GET", ROUTE)
        response = conn.getresponse()
        conn.close()
        if response.status == 429:
            assert response.getheader("Retry-After") == "1"
            break
    else:
        raise AssertionError("missing overload response")


def producers():
    # TC-SENTRY-001. Drive the external COBOL SDK's existing caller fixture.
    sdkdir = Path(os.getenv("COBSENTRY_DIR", "../cobsentry"))
    dsn = f"http://{key}@127.0.0.1:4321/42"
    lines = ["1INIT", f"1{'CAPTURE':8}{'COBOL_ERROR':64}{'warning':7}00-{TRACE}-{SPAN}-01",
             f"1{'CAPTURE':8}{'COBOL_ERROR':64}error", "1STOP", ""]
    result = sp.run([sdkdir/"build/sdkdrive"], input="\n".join(lines)+"\n",
                    text=True, capture_output=True, timeout=10, check=True,
                    env=dict(os.environ, SENTRY_DSN=dsn))
    output = result.stdout.splitlines()
    assert len(output) == 4 and all(x.startswith("00 ") for x in output)
    assert all(x.startswith("00 200 ") for x in output[1:3])
    cases = {output[1].split()[-1]: ("warning", "COBOL_ERROR", TRACE, SPAN),
             output[2].split()[-1]: ("error", "COBOL_ERROR", None, None)}
    assert len(cases) == 2

    # TC-SENTRY-002. Inspect generated IDs before send without editing events.
    import sentry_sdk as sdk
    from sentry_sdk.consts import VERSION
    assert VERSION == "2.78.0"
    def observe(event, hint):
        pair = event["contexts"]["trace"]
        cases[event["event_id"]] = (event["level"], "redacted",
                                    pair["trace_id"], pair["span_id"])
        return event
    sdk.init(dsn=dsn, http_proxy="", https_proxy="", default_integrations=False,
             send_client_reports=False, auto_session_tracking=False,
             release="test@1", server_name="fixture", before_send=observe,
             _experiments={"transport_compression_level": 0})
    for level in ("warning", "info"):
        assert sdk.capture_message(MARK, level=level)
    assert sdk.capture_exception(ValueError(MARK))
    sdk.flush(timeout=5)
    assert len(cases) == 5
    assert {v[0] for v in cases.values() if v[1] == "redacted"} == {"warning", "info", "error"}
    assert MARK not in sql("SELECT * FROM cv.events")
    return cases


def browser(cases):
    # TC-SENTRY-018 TC-SENTRY-019. Validate after restarting both processes.
    rows = []
    for eid, expected in cases.items():
        row = get("/"+eid)
        assert tuple(row[k] for k in ("level", "label", "traceId", "spanId")) == expected
        rows.append(row)
    # Force a second page while keeping the SDK IDs available for lookup.
    sql("INSERT INTO cv.events(event_id,received,level,label) SELECT "
        "decode(md5(i::text),'hex'),now(),'debug','redacted' FROM generate_series(1,101) i")
    sp.run(["node", "tests/browser/events.cjs"], check=True, timeout=75,
           input=json.dumps(dict(rows=rows, token=store.keys[8080])), text=True)


def execute():
    # TC-SENTRY-020. Independent OTLP round trips with the new mode off and on.
    sp.run([sys.executable, "tests/integration/store.py"], check=True, stderr=sp.DEVNULL)
    startup()
    (tmp/"allow").write_text("service=cobench\nspan=ARITH\n")
    with worker(), ExitStack() as stack:
        store.run("read", 8080, tmp, stack)
        store.run("ingest", 4320, tmp, stack)
        first = protocol()
        time.sleep(.8)
        reading()
        store.send({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name",
                   "value": {"stringValue": "cobench"}}]}, "scopeSpans": [{"spans": [
                   dict(traceId=TRACE, spanId=SPAN, name="ARITH", startTimeUnixNano="1",
                        endTimeUnixNano="2")]}]}]})
        assert store.http(8080, "/api/v1/traces/"+TRACE)["items"][0]["spanId"] == SPAN
        cases = producers() if interop else []
    old = auth
    invalid(COBSERVE_SENTRY_PROJECT="43")
    credentials()
    with worker(), ExitStack() as stack:
        store.run("read", 8080, tmp, stack)
        request(status=401, extra={"X-Sentry-Auth": old})
        assert get("/"+first["eventId"]) == first
        retention(first["eventId"])
        if interop:
            browser(cases)
        sql("ALTER TABLE cv.events RENAME TO unavailable")
        request("/ready", None, 503)
        sql("ALTER TABLE cv.unavailable RENAME TO events")
        request("/ready", None)
        resilience()


if __name__ == "__main__":
    for name in list(os.environ):
        if name.startswith(("PG", "COBSERVE_", "SENTRY_", "COBSENTRY_")):
            del os.environ[name]
    with tempfile.TemporaryDirectory(prefix="cv-events-") as directory:
        tmp = Path(directory)
        os.environ.update(PGHOST=directory, PGDATABASE="cv", NO_PROXY="127.0.0.1")
        sp.run(["initdb", "-D", str(tmp/"data"), "--auth-local=trust", "--auth-host=reject",
                "--no-locale", "-E", "UTF8"], check=True, stdout=sp.DEVNULL)
        pgctl("start")
        try:
            migrations()
            execute()
        finally:
            if (tmp/"data"/"postmaster.pid").exists():
                pgctl("stop")
print("PASS Sentry migration, isolation, event storage, API, replay, privacy, retention, recovery")
