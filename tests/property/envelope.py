# SPDX-License-Identifier: MIT
"""TC-SENTRY-005 TC-SENTRY-006 TC-SENTRY-007 TC-SENTRY-008 TC-SENTRY-009"""
from ctypes import CDLL, create_string_buffer, c_size_t, c_void_p
import json
import os
import random

parse = CDLL("./build/envelope.so").cv_parse
parse.argtypes = (c_void_p, c_size_t, c_void_p)
seed = int(os.getenv("PROP_SEED", "8423"))
rng = random.Random(seed)


def verify(body, code, fields=()):
    result = create_string_buffer(151)
    actual = parse(create_string_buffer(body), len(body), result)
    assert actual == code, (seed, actual, code, body[:300])
    if fields:
        record = "".join(s.ljust(n) for s, n in zip(fields, [32, 7, 64, 32, 16]))
        assert result.raw == record.encode(), (seed, fields, result.raw)


count = int(os.getenv("PROP_CASES", "5000"))
for i in range(count):
    id_ = "%032x" % rng.getrandbits(128)
    pair = "%032x" % rng.getrandbits(128), "%016x" % rng.getrandbits(64)
    ctx = {"trace": dict(zip(("trace_id", "span_id"), pair))}
    level = rng.choice(["debug", "info", "warning", "error", "fatal"])
    header = json.dumps(dict(event_id=id_)).encode() + b"\n"
    payload = dict(event_id=id_, level=level, logentry={"formatted": "JOB_FAILED"},
                   other=["\0\n\\\"😃", None, False, True, -1.23e65, {"level": "x"}])
    if i % 2:
        payload["contexts"] = ctx
    else:
        pair = "", ""
    body = json.dumps(payload, ensure_ascii=bool(i % 3), indent=2 if i % 4 == 1 else None).encode()
    item = b'{"type":"event","length":%d}\n' % len(body)
    if i % 4 == 0:
        item = b'{"type":"event"}\n'
    verify(header + item + body + rng.choice([b"", b"\n"]), 200,
           (id_, level, "JOB_FAILED", *pair))
    verify(header + item + body + b"\nx", 400)
    verify(header + item + body[:-1], 400)

prefix = header + b'{"type":"event"}\n{"event_id":"' + id_.encode() + b'","x":'
for bad in (b'{"a":0,"\\u0061":1}', b'{"\\u0000":1,"\\u0000":2}', b'1e',
            b"trueX", b"+1", b"0.", b"02", b"[,]", b"[1,]", b'{"a":true,}',
            b'"\xff"', b'"\xc0\x80"', b'"\xed\xa0\x80"', b'"\xf4\x90\x80\x80"',
            b'"\\uDC00"', b'"\\uD800"', b'"\\x00"', b'"\t"'):
    verify(prefix + bad + b"}", 400)
for depth in (31, 32):
    verify(prefix + b'[' * depth + b']' * depth + b'}', 200 if depth == 31 else 413)
for size in (8192, 8193):
    verify(header[:-1].ljust(size) + b'\n' + item + body, 200 if size == 8192 else 413)
    verify(header + item[:-1].ljust(size) + b'\n' + body, 200 if size == 8192 else 413)
for n in (b"0", b"01", b"1.0", b"-1", b"12345678901234567890", b"null", b'"42"'):
    verify(header + b'{"type":"event","length":' + n + b'}\n' + body, 400)
for t in (b"span", b"transaction", b"attachment", b"session", b"client_report", b"unknown"):
    verify(header + b'{"type":"' + t + b'"}\n' + body, 400)
print("Verified", count, "envelopes and rejection boundaries, seed", seed)

# TC-SENTRY-010. Exercise the COBOL call boundary with alternating policies.
import subprocess
approved = ["COBOL_ERROR", "JOB_FAILED", "IO_ERROR", "JOB_WARNING"]
levels = ["debug", "info", "warning", "error", "fatal"]
vectors = [(rng.choice(levels + ["warn", "ERROR", ""]), rng.choice(
    approved + ["private", "", "io_error", "JOB_FAILED!", "x"*64])) for _ in range(count)]
got = subprocess.run(["build/cvproject"], check=True, text=True, capture_output=True,
                     input="".join(f"{level:7}{label:64}\n" for level, label in vectors),
                     timeout=10).stdout.splitlines()
assert len(got) == count
for i, ((level, label), line) in enumerate(zip(vectors, got)):
    expected = ("00" if level in levels else "01") + (label if label in approved else "redacted")
    assert line.rstrip() == expected, (seed, i, level, label)
