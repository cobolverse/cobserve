# Sentry acceptance cases

These are proposed checks. Capture evidence against a disposable PostgreSQL
16 database and loopback listeners. No external DSN, real keys or customer
data. Require real HTTP and readback through the reader for both producers.

| ID | Exercise | Required observation |
|---|---|---|
| TC-SENTRY-001 | Run cobsentry with project 42, label COBOL_ERROR, warning and error, with and without active span. Restart both workers. | 200 and matching ID. Reader and dashboard show one persisted row per event with the expected label and optional pair. |
| TC-SENTRY-002 | Use the pinned official client below to capture free-text messages at warning and info plus an exception. | All three IDs resolve in the authenticated API and Events view. Verify the original severity and trace IDs and no free text. Ignore envelope trace metadata, SDK, timestamps, platform, message and exception data. Preserve valid event trace pairs. Labels are redacted. |
| TC-SENTRY-003 | Missing, unreadable, symlinked or exposed key file, 31/32/33 hex chars, LF and extra LF, project zero, leading zero, 1/10/11 digits, bad roles and extra arguments. | Only valid configuration binds loopback. Invalid configuration exits 2. Replacing a key invalidates the old one. Project switch fails closed. |
| TC-SENTRY-004 | Wrong project, wrong route, GET on envelope, Origin, queries, missing, repeated or conflicting auth, v6, secret, envelope DSN. Reorder valid fields. | 404, 405 with Allow, 403, 400 or 401 as specified. Valid order variations work. No rejected write. |
| TC-SENTRY-005 | Explicit multibyte length with embedded LF, implicit one-line length, terminal LF present and absent. Try short, long, negative, fractional, zero and overflowing lengths. | Valid lengths count bytes. Bad lengths and trailing data return 400. |
| TC-SENTRY-006 | Missing line, malformed JSON, invalid UTF-8, escaped duplicate key in ignored data, trailing object, wrong root. | 400 with empty body and no stored prefix. |
| TC-SENTRY-007 | Body 262144/262145 bytes, either header line 8192/8193 bytes, depth 32/33, ambiguous HTTP framing, missing length, chunked body. | At bound valid, over bound 413. Invalid framing returns 400 or transport closes before dispatch. |
| TC-SENTRY-008 | Wrong MIME, gzip, br, transaction with spans and timestamps, standalone span, session, attachment, client report, unknown type, second item after valid event. | 415 for media or encoding, 400 for unsupported items. No partial write. |
| TC-SENTRY-009 | Missing, all-zero, mixed-case, mismatched or wrong-width IDs, incomplete trace pair, bad event type, invalid level. | 400. Absent level defaults to error. All five specified levels are readable. |
| TC-SENTRY-010 | Exact reviewed labels and near misses. Seed synthetic secrets into every discarded field, headers and a rejected body. | Only reviewed labels survive. No canary in SQL parameters, tables, files, logs, metrics, error responses or UI. |
| TC-SENTRY-011 | Concurrent conflicting deliveries, lost response and restart followed by replay. | Exactly one original row including receipt timestamp. Valid retries return 200. |
| TC-SENTRY-012 | Fresh install, upgrade populated v1, repeat and concurrent migration, checksum mismatch, version gap, forced mid-migration failure. | Correct ledger and unchanged traces. Drift and gaps fail. Failure rolls back. |
| TC-SENTRY-013 | Exercise database roles directly including PUBLIC and try writes through both readers and the trace role. | Only allowed functions and views accessible. No cross-worker privileges. |
| TC-SENTRY-014 | Cross UTC midnight at retention boundary. Preview, shorten without confirmation, confirm and rerun cleanup. | Immediately hide expired rows, preview without writes, enforce confirmation, purge once, allow ID reuse after purge. |
| TC-SENTRY-015 | Database outage, reconnect, timeout, overload, oversized headers and target, partial body, termination. | Probes, Retry-After, 503, 429, 431, 414, 408 and shutdown follow trace-store budgets. |
| TC-SENTRY-016 | Try both GET routes without token, with project key, wrong role, bad Origin and valid reader. | 401, 403 or authenticated 200 with no-store and no permissive CORS. |
| TC-SENTRY-017 | Empty list, level filter, tied receipt times, both range edges, 1/100/101 limits, malformed and duplicate filters, cursor and ID. | Deterministic pagination without repeats for fixed data. Invalid inputs give 400. Missing ID gives 404. |
| TC-SENTRY-018 | Keyboard-only browser test of refresh, search, next, detail, missing trace, matching span and expired trace. | Accurate text and waterfall link, clear empty and unavailable states. Event stays accessible when trace is absent. |
| TC-SENTRY-019 | Delay a response through logout or a 401. Inject hostile message markup. | No stale data, persisted token, script execution or fabricated results. |
| TC-SENTRY-020 | Run existing OTLP round trip and reader with the optional worker disabled and enabled. | Both continue to work without credential crossover. |

Use `sentry-sdk==2.78.0`, the [built-in HTTP transport](https://github.com/getsentry/sentry-python/blob/2.78.0/sentry_sdk/transport.py)
and `_experiments={"transport_compression_level": 0}`. Disable automatic
sessions and client reports. Set the loopback DSN and flush before readback.
Do not rewrite serialized requests or substitute a mock transport. Record
the SDK version and the cobsentry revision with the implementation evidence.

## Properties

Run at least 5,000 reproducible seeded cases comparing a reference encoder
and the receiver across byte lengths, escaping, ignored fields, levels and
ID boundaries. Save failing seeds. Every rejected envelope leaves zero
changes. A successful replay preserves both content and expiry. Compare
cursor pages with a sorted fixed dataset. Keep the 95% mutation and 90%
line coverage thresholds and existing full validation checks.
