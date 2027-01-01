---
id: sentry-ingest
title: Receive a Sentry error event and inspect it alongside a trace
status: implemented
owner: "@iladin"
approved_by: "@iladin"
interfaces: [cobserve, sentry-ingest, sentry-read]
---

# Sentry error events in Cobserve

## Problem

A COBOL job reports an error through cobsentry. The operator needs to find
that event after a restart and open the matching waterfall without storing
arbitrary exception messages or introducing a second dashboard.

## Behaviour

### Deployment

Opt into `build/cobserve sentry` on Linux. Bind only 127.0.0.1:4321 in a
trusted, isolated network namespace. In Compose put the sender there too,
without publishing this port. Keep the local PostgreSQL socket, shutdown,
exit codes, health routes and request budgets of [trace-store](../../proposed/trace-store/SPEC.md).
Require the dedicated `cv_sentry` database role, `COBSERVE_SENTRY_PROJECT`
(matching `[1-9][0-9]{0,9}`) and `COBSERVE_SENTRY_KEY_FILE`. Apply the
trace-store token file rules with 32 lowercase hexadecimal characters and
at most one final LF. Reject invalid configuration before binding. Use one
project per database for its lifetime. Reject a different configured project
on restart. A replacement key takes effect on restart.

Use DSN `http://<key>@127.0.0.1:4321/<project>`. The Sentry public key
identifies a project and grants no read access. It cannot prove sender
identity. Restrict local peers to trusted workloads. Remote exposure is out
of scope and would require an authenticated TLS gateway. Never pass the
trace writer or reader token to an SDK.

### HTTP and envelope

Accept only `POST /api/<project>/envelope/`, without query parameters.
Before parsing the body, require exactly one `X-Sentry-Auth` header with
scheme `Sentry` and comma-separated name=value pairs in any order, allowing
optional spaces around commas. Require `sentry_version=7` and the matching
`sentry_key`. Allow optional `sentry_client` (1–128 printable ASCII bytes
excluding comma) and `sentry_timestamp` (1–20 digits). Reject duplicate,
unknown or empty parameters, secret keys, secondary credentials and an
envelope `dsn`. This is the header subset of
[Sentry authentication](https://develop.sentry.dev/sdk/foundations/transport/authentication/).
Reject Origin headers. Disable CORS.

Require `application/x-sentry-envelope`, absent or identity content encoding,
and one valid Content-Length. Cap the body at 262144 bytes and each header
line inside it at 8192 bytes excluding LF. Follow
[Sentry envelope framing](https://develop.sentry.dev/sdk/foundations/envelopes/).
Read a UTF-8 JSON envelope object plus LF, then one item header object plus
LF. Require item `type` equal to `event`. If `length` is present it must be
a positive decimal JSON integer counting payload bytes, including embedded
line breaks. Otherwise read up to the first LF or EOF. Permit EOF or one
terminal LF after the payload. Reject extra bytes or items atomically.
Accept only a JSON object payload. Check all JSON including ignored fields
for valid UTF-8, valid escapes and unique decoded keys per object. Limit
nesting to 32 containers, including the root.

Require identical nonzero 32-character lowercase hex `event_id` strings
in envelope and event per the [event item](https://develop.sentry.dev/sdk/foundations/envelopes/envelope-items/)
with a narrower ID syntax. Accept absent event `type` or `default` or
`error`. Accept [event levels](https://develop.sentry.dev/sdk/foundations/envelopes/event-payloads/)
`debug`, `info`, `warning`, `error` and `fatal`, defaulting to `error`.
If supplied, `contexts.trace` must contain nonzero lowercase hex `trace_id`
and `span_id` strings of lengths 32 and 16. Omission means no correlation.

### Persistence and responses

Project only the event ID, level, optional trace pair and a reviewed label.
Use `logentry.formatted` only on exact match to `COBOL_ERROR`, `JOB_FAILED`, `IO_ERROR`
or `JOB_WARNING`. Otherwise use `redacted`. Discard every other field,
including client times, messages, user data, exception text, tags and stack
frames. Never send raw input to SQL or persist it in logs, files or metrics.
Do not log credentials, request targets or event identifiers.

Insert atomically with a UTC server receipt time. First committed event ID
wins even on a conflicting valid retry. Do not refresh receipt time. Apply
trace-store retention by UTC receipt day, hiding expired rows immediately
and allowing ID reuse only after physical cleanup. On commit or a retained
duplicate return 200 JSON `{"id":"<event_id>"}`. Use no-store on all API
responses. Return fixed empty error bodies on the receiver.

| Status | Cause |
|---|---|
| 400 | Bad framing, transfer encoding, query, invalid JSON, invalid event, extra item or unsupported item type |
| 401 | Missing, conflicting or invalid credentials |
| 403 | Origin supplied |
| 404 | Wrong route or project |
| 405 | Wrong method on envelope route, with Allow POST |
| 413 | Body, envelope line or nesting exceeds a bound |
| 415 | Unsupported media type or content encoding, including gzip and br |
| 429 | Request budget exhausted, Retry-After 1 |
| 503 | Schema, database or commit unavailable, Retry-After 1 |

A lost acknowledgement can follow a successful commit. Retry the same ID.

### Authenticated events view

Reuse trace-store's reader on 8080, Bearer authentication, Origin rules,
deadline, no-store, error JSON and method policy for both GET routes.
A project key never authenticates a read.

* `/api/v1/events` uses the trace search `from`, `to`, `limit` and `next`
  rules. Allow optional exact `level` and exclusive `before` of the form
  `receivedUs.eventId`. Order by receipt microseconds descending then ID
  descending, using that pair for the cursor. Reject invalid or repeated
  parameters with 400. Return 200 with `items` and `next`, even if empty.
* `/api/v1/events/{eventId}` takes no parameters. Return a single event
  object with 200, 400 for malformed ID or 404 for unknown or expired ID.
* Each object contains `eventId`, `receivedUs` (canonical positive decimal
  Unix microseconds string through 9223372036999999), `level`, `label`,
  `traceId` and `spanId`. Both correlation fields are null when absent.

On the live dashboard add a keyboard-accessible Events view with a last-hour
default, range, level and ID controls, Refresh, Next and event details.
Show UTC time and severity in text. Offer Open trace only with correlation,
reusing the waterfall and marking the matching loaded span. Keep the event
visible if the trace is missing or expired. Show pending, empty and failed
states. Discard stale responses. Render text safely and clear telemetry and
the in-memory reader token on logout or 401.

## Compatibility

No stable interface changes. Preserve OTLP, the existing reader routes and
the offline Pages demo. Verify both cobsentry and a configured official SDK
over HTTP. SDK defaults may send unsupported compression or item types.

## Non-goals

No general Sentry compatibility, SaaS access, forwarding, browser ingestion,
multi-project tenancy, issue grouping, legacy store route, compression,
transactions, attachments, sessions, client reports or standalone spans.
