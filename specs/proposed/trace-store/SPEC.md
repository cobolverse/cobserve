---
id: trace-store
title: Store a trace batch atomically and inspect it through a live waterfall
status: approved
owner: "@iladin"
approved_by: "@iladin"
interfaces: [cobserve, trace-ingest, trace-read, CVTIME]
---

# The first trace from receiver to operator

## Problem

An operator needs to find a recent COBOL job, follow calls across services and
distinguish an actual failure from incomplete telemetry. The same batch may
arrive more than once if the collector lost a response. An accepted batch
must survive a restart without duplicate spans in a retained trace.

## Behaviour

### Deployment and access

Run separate `build/cobserve ingest` and `build/cobserve read` processes on
Linux with PostgreSQL 16. Each reuses one database connection with a distinct
role. Bind IPv4 loopback ports 4320 and 8080 respectively. In Compose use a
shared private network namespace with an ingress proxy. Only expose the UI
on host loopback for local development. Require HTTPS at the trusted proxy
before any remote access. Use a local PostgreSQL socket or verified TLS.

Use the following process configuration. Reject unsupported COBSERVE_
settings and extra arguments before binding. Exit 0 on orderly shutdown and
1 on unrecoverable runtime failure. Terminate gracefully on SIGINT or SIGTERM.

| Variable | Meaning |
|---|---|
| COBSERVE_TOKEN_FILE | Required absolute path to a private regular non-symlink file, worker-owned with no permissions for other users. |
| COBSERVE_ORIGIN | Required exact UI origin for the read process, HTTPS or the literal local development origin http://127.0.0.1:8080. No paths or trailing slash. |
| COBSERVE_ALLOW_FILE, COBSERVE_DENY_FILE | Optional absolute paths for ingest. Missing settings mean empty lists. Configured but unreadable files fail startup. |
| COBSQL_DB | PostgreSQL target required, no embedded secret. Reject SQLite, remote plaintext, unverified TLS and role overrides. Use the matching role and protected PGPASSFILE when necessary. |

Authenticate each API request before parsing its body. Require a single
`Authorization: Bearer <token>` header with a role-specific, randomly generated
64-character lowercase hexadecimal token. Read tokens from private mounted
files with at most one terminal LF. Deployment preflight rejects equal tokens.
Missing, malformed or unknown credentials return 401 with a Bearer challenge.
Keep credentials isolated by process. A valid credential for the other
process is unknown here. Deny cross-origin requests, return 403 for a
mismatched UI Origin or any ingest Origin, and set no permissive CORS headers.
Keep the static shell
and health probes free of telemetry. Disable caching of API responses.

`GET /live` reports 200 while the process responds. `GET /ready` reports
200 only with a usable role connection, a supported schema and, on ingest,
a partition for today. Otherwise return 503. Both probes have empty bodies.
Exit 2 before listening for invalid mode, bind or configuration. A transient
database failure leaves readiness false and reconnects with a delay doubling
from one second to 30 seconds, reset on success.

Limit each listener to 16 connections, 8 KiB of headers, a 2 KiB request
target, a four-second ingest or ten-second read deadline and one active DB operation. Enforce
a process-wide token bucket of 20 requests/second, burst 40 excluding probes.
Return 431 for oversized headers, 414 for long targets, 408 for an incomplete
request at deadline when writable, 429 for rate limiting and 503 for exhausted
worker capacity. At the hard socket cap refuse additional connections. Include
`Retry-After: 1` on 429 and 503. Unknown paths give 404. Known paths with
unsupported methods give 405 and Allow. Never log headers, URLs with query
strings, IDs, payloads, SQL, SQLERRMC, secrets or connection strings. Log a
fixed route identifier, response class, elapsed time and aggregate counts.

### Ingest

`POST /v1/traces` accepts the collector's sanitized subset of
[OTLP/HTTP JSON](https://opentelemetry.io/docs/specs/otlp/). This contract
is deliberately narrower than the public collector receiver.

* Accept UTF-8 `application/json` with optional UTF-8 charset, identity
  encoding only. Return 415 otherwise. Limit actual body bytes to 1,048,576
  including whitespace, even for streaming requests. Excess gives 413.
* Reject malformed UTF-8, duplicate keys after unescaping, ambiguous HTTP
  framing, nesting beyond 16 containers, or values outside the declared
  projection with 400. Never process a prefix of a rejected request.
* Require nonempty `resourceSpans`, each with a resource carrying exactly
  one string attribute `service.name` and nonempty `scopeSpans`. Each scope
  group has optional `scope.name` and `scope.version` and nonempty `spans`.
  Require 1 to 128 spans in total. Accept no additional fields in this
  private projection. Do not forward arbitrary attributes, events, links,
  status messages, SQL parameters or record contents into storage.
* Require nonzero lowercase hex `traceId` (32 digits) and `spanId` (16).
  Omit `parentSpanId` at a root. Otherwise it must be a nonzero 16-digit
  hex ID distinct from this span. A parent may arrive later. Require quoted canonical decimal
  `startTimeUnixNano` and `endTimeUnixNano` in 1..9223372036854775807 with
  end >= start. Optional integer `kind` 0..5, `status.code` 0..2 and
  `flags` 0..4294967295 default to zero.
* Require a span `name`. Validate service, scope, version and span labels
  against `[A-Za-z0-9_.:/-]{1,128}`. An empty optional scope field is absent.
  Use the collector's exact, case-sensitive ASCII LF files of up to 1,024
  `field=value` distinct LF-terminated lines per file with fields service, scope, version or span.
  Deny overrides allow. Replace every unapproved value with reserved
  `redacted`. An empty allowlist allows nothing. Malformed lists fail startup.

Validate the whole request before a single database transaction. First committed
value for each retained (trace ID, span ID) wins, with first occurrence in wire
order winning within a batch. Ignore even conflicting duplicates, count them
as duplicate IDs, never replace values or renew their lifetime. On successful
commit return 200 `{}`, including for all-duplicate requests. On database
failure, timeout or unknown commit outcome return 503 if connected. Discard
an uncertain connection. A resend after expiry may create a new record.

Ingest success and errors use JSON. Errors use a fixed, non-reflecting
`google.rpc.Status` message and code 3 for malformed input, 16 for authentication,
7 for denial, 5 for unknown paths, 12 for unsupported media or methods,
8 for limits, 4 for deadline and 14 for unavailability. No partial acceptance.

### Search and lookup

Read-only API results are JSON. Errors return a single `error` string
of the form `http_NNN`, where NNN is the decimal status code. Reject
duplicate, unknown or malformed parameters with 400. Use hex IDs as above.
Represent **all nanosecond values as decimal strings**, including durations.

| GET path | Query | Result |
|---|---|---|
| `/api/v1/traces` | Required `from` inclusive and `to` exclusive in receipt Unix seconds, positive integers through 9223372036, window 1..86400 seconds. Optional exact `service` label and `before` trace ID. | `items` sorted by trace ID descending, strictly below `before`. Each item contains `traceId`, `startNs` (minimum start), `endNs` (maximum end), `spanCount` and `errorCount` (status 2). Aggregate only matching spans. Empty search gives 200 with an empty array. |
| `/api/v1/traces/{traceId}` | Optional `after` as start ns, a dot and span ID, exclusive in ascending (start ns, span ID) order. | All retained services. Each item contains `traceId`, `spanId`, nullable `parentSpanId`, `name`, `service`, nullable `scope` and `version`, `startNs`, `endNs`, `durationNs`, `kind`, `status` and `flags`. Unknown trace gives 404. Exhausted page of a known trace gives 200 with an empty array. |

Both accept integer `limit` in 1..100, default 50. Fetch at most limit + 1
result rows. Return `next` as the last emitted key when more exist and null
otherwise. Cursors describe live ordering with no snapshot across requests.
Bound statements to two seconds. Timeouts and unavailability return 503.

### Operator experience and lifecycle

The read worker serves `/`. Hold the reader token in memory only. Clear it on
sign-out or 401. Start with the last hour of receipt time, allow range and
service filters, exact ID lookup, explicit refresh, next page and optional
15-second refresh with one request in flight. Show loading, empty, error and
stale states. Never replace failed results with synthetic data.

Selecting a trace opens the waterfall and a keyboard-operable span table with
the same data. Position a bar relative to the earliest loaded start, scale by
the loaded time envelope, mark zero duration with a tick and identify errors
with text and color. Display exact duration, service, scope, parent and status
on selection. Preserve distinct rows for overlapping calls. Link only loaded
parents, flag missing parents and cycles, and bound traversal by loaded row
count. Mark incomplete pages and cap the loaded trace at 1,000 spans. Provide
reduced motion, text-only operation and a narrow screen layout. Insert all
data as text. The public Pages site receives no live data or credentials.

Keep today and six prior UTC receipt dates by default. A maintenance operator
can set 1..30 dates. Require a dry run listing affected partitions and explicit
confirmation before shortening retention. Run maintenance at least daily.
Hide expired days immediately from queries and retire their data and ID
claims together. Stop admission on shutdown, allow requests up to ten seconds
to finish, roll back unfinished work and close connections.

## Compatibility

All four interfaces are new and experimental. Removing the template's stable
`cardchk` and `LUHNCHK` interfaces needs separate explicit owner approval
for the breaking replacement, a major version decision and protected-path
review. This proposal makes no changes to either interface.

## Non-goals

General-purpose OTLP compatibility, multiple tenants, arbitrary attribute
search, logs, metrics, events, links, alerts, profiling, 3D Pages, live
streaming, Kubernetes and automatic upgrades require additional proposals.
No throughput, delivery guarantee beyond the stated transaction contract or
cross-compiler compatibility is claimed here.
