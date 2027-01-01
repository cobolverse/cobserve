# Design for Sentry event intake

## Components

Extend `app` to select the worker, coordinate parsing and enforce response
policy. Use `lib` for pure ID, level, label and cursor validation. Keep
`copybooks` as leaves. The existing native transport handles bounded HTTP
buffers, UTF-8 JSON scanning and libpq. Reject input before any SQL call.
Use a bounded iterative scan that tracks decoded keys per object and checks
lengths against remaining bytes before advancing. Clear buffers on reuse.
Keep the wire bytes out of business records. Update `web/` for the live
view and `tests` for protocol, database and browser coverage. No Pages
changes, new production dependencies or architecture edges.

After approval and implementation, register two entries under
`project.yaml` interfaces with maintainer permission. Keep the existing
COBSERVE entry point. Document its new mode in the CLI contract.

```yaml
- name: sentry-ingest
  kind: api
  spec: specs/implemented/sentry-ingest/SPEC.md
  stability: experimental
- name: sentry-read
  kind: api
  spec: specs/implemented/sentry-ingest/SPEC.md
  stability: experimental
```

## Interfaces

See [the HTTP and CLI contract](SPEC.md). An internal `src/copy/CVEVENT.cpy`
record carries only validated fields from the policy boundary to the writer.
No new public CALL. Space-pad strings, use spaces for absent correlation and
reset every field per request. The database assigns the receipt time.

```cobol
       01 CV-EVENT.
          05 CV-EVENT-ID     PIC X(32).
          05 CV-LEVEL        PIC X(7).
          05 CV-LABEL        PIC X(64).
          05 CV-TRACE-ID     PIC X(32).
          05 CV-SPAN-ID      PIC X(16).
```

## Upgrade and storage

Keep `migrations/001.sql` byte-for-byte. Extend `scripts/migrate.sh` to
check the exact contiguous SHA-256 ledger in `public.cv_versions` under
exclusive transaction lock 9876123. Support fresh, v1 and v2 installs.
Reject gaps, unknown versions and mismatches before changes. Apply missing
versions in order including `002.sql` and their digests in one transaction.
Verify backup and restoration on a v1 copy before upgrading. Do not drop
existing trace data on rollback.

Create a singleton project binding on first sentry startup via an atomic
insert-or-compare function. Hold readiness false until it matches. Create
`cv.events` with event ID primary key (16 bytes), received timestamptz,
constrained level and reviewed label, and nullable paired trace/span bytea
(16/8 bytes). Enforce lengths and nonzero IDs again in SQL. Index receipt
and ID descending, also prefixed by level. Use an independent table so
retention of a trace never deletes an event through a foreign key.

Grant `cv_sentry` schema usage and execution only on its readiness, binding
and insert functions. Use a non-login owner, fixed trusted search path,
no PUBLIC execute and no direct table grants. Insert via one parameterized
function under shared transaction lock 9876123 with statement timestamp and
`ON CONFLICT DO NOTHING`. Discard uncertain connections. Restrict `cv_read`
event access to a security-barrier `cv.visible_events` view using the same
UTC cutoff as `cv.visible`. Bind all search parameters. Extend `cv.maintain`
to preview expired event days alongside expired trace days and purge expired
events on confirmed apply using the existing retention and locking rules.

## Alternatives considered

A dedicated worker isolates the public DSN key from privileged OTLP writes.
Keeping raw JSON for later parsing would expose exception data to storage
and backups. Identity encoding keeps the allocation bound directly testable.

## Risks

Framing mistakes, accidental disclosure, retry races, migration drift and
misleading trace links each have acceptance cases in [TEST-CASES](TEST-CASES.md).
Use the pinned official Python client only as an isolated test dependency,
subject to review. Never install it in the production image.
