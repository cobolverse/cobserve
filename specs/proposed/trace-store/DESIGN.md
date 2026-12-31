# Design for trace-store

## Ownership and review

The proposed flow is collector or compatible client → HTTP binding → COBOL
validation and routing → embedded SQL → PostgreSQL. The reader reverses
that path for the local operational UI. There is no dependency on a running
collector, upstream SDK or public website.

After approval, request the following changes to protected `project.yaml`.
This document does not authorize edits, a release tag or the maintainer label.

| Component | Path | Kind | Allowed dependencies |
|---|---|---|---|
| copybooks | src/copy | copybook | none |
| lib | src/lib | subprogram | copybooks |
| transport | src/transport | subprogram | copybooks |
| postgres | src/postgres | subprogram | copybooks |
| app | src/app | main | lib, copybooks, transport, postgres |
| migrations | migrations | tool | none |
| dashboard | web | tool | none, HTTP contract only |
| tests | tests | test | app, lib, copybooks, transport, postgres, migrations, dashboard |

Replace the sample entry point with `COBSERVE` in app at `build/cobserve`.
Add experimental interfaces `cobserve` (cli), `trace-ingest`, `trace-read`
(api) and `CVTIME` (call, `src/copy/CVTIMEREC.cpy`), each pointing to
`specs/implemented/trace-store/SPEC.md` upon implementation. Retain the
existing library I/O prohibition, leaf and cycle constraints, extend no-go-to
to postgres and transport, retain mutation targets at src/lib, and add
`migrate`, `maintain` and `integration` targets as `make` commands. Register
transpiled output under generated build paths and regenerate the diagram.
Retain 5,000 properties, 95% mutation, 90% line coverage, warnings as errors,
agent eval categories and all other gates.

The architecture checker currently scans .cbl, .cob and .cpy, and cannot
account for .sqb, C imports or generated SQL runtime calls. Seek protected
`tools/` approval to check embedded source and generated calls with explicit
component-scoped dependency lists and planted violations. No blanket exclusion.
Ask separately for eval replacements, pinned workflow and container changes,
and any sample release packaging edits. Use an independent tester and reviewer.

## Dependency proposals

* Pin [cobsql](https://github.com/cobolverse/cobsql/tree/6dbbb7ac57c850852540dcedeb448b4af0cf3e34)
  under toolchain at `6dbbb7ac57c850852540dcedeb448b4af0cf3e34`. Use only
  its PostgreSQL driver with GnuCOBOL 3.2 and libpq 16. The
  [SQL guide](https://github.com/cobolverse/cobsql/blob/6dbbb7ac57c850852540dcedeb448b4af0cf3e34/docs/SQL.md)
  describes one connection and a 32,000-character host limit. The
  [driver](https://github.com/cobolverse/cobsql/blob/6dbbb7ac57c850852540dcedeb448b4af0cf3e34/src/runtime/CSQLPG.cbl#L175-L193)
  invokes PQexecParams. Do not assume persistent server-side preparation.
* Propose PostgreSQL 16, libpq 16, libmicrohttpd for HTTP framing and
  OpenSSL 3 libcrypto for constant-time comparison. Record exact package
  revisions and digest-pinned images in the implementation review. Bindings
  handle sockets, buffers and comparison only. Process isolation protects
  sequential COBOL workers from concurrent callbacks. Use fixed-size buffers
  and monotonic deadlines. Abort and recycle a stuck worker with a supervisor
  when a blocking driver call outlives the deadline.
* The current [cobstd JSON limits](https://github.com/cobolverse/cobstd#readme)
  rule out parsing an entire 1 MiB document. Propose upstream streaming
  support. Until available, constrain the COBOL reader to this projection
  with explicit byte, depth and record counters. No silent truncation or
  maintained fork. Keep HTTP, SQL and binary fields out of the pure core.

## Portable interface

`CALL "CVTIME" USING CV-TIME-REC` validates two right-space-padded canonical
decimal strings already bounded to 19 characters by the parser. Test ASCII
digits and ranges before numeric conversion. Reject empty input, leading
zeroes, signs, embedded whitespace and values above signed BIGINT maximum.
Check start before end and both before ordering. Always overwrite outputs.
On success return end minus start, otherwise zero. Status values are internal
to this interface. The API maps all three validation failures to HTTP 400.

```cobol
       01  CV-TIME-REC.
           05 CV-START-TEXT         PIC X(19).
           05 CV-END-TEXT           PIC X(19).
           05 CV-DURATION           PIC 9(19).
           05 CV-STATUS             PIC X(2).
              88 CV-OK              VALUE "00".
              88 CV-BAD-START       VALUE "10".
              88 CV-BAD-END         VALUE "11".
              88 CV-REVERSED        VALUE "12".
```

COBOL also owns input validation, sanitization, query selection, error mapping,
cursor parsing, timestamps and serialization. Browser code uses BigInt to
subtract the loaded origin before converting relative bar fractions to pixels.
Convert neither epoch timestamp to a JavaScript Number. For a zero-width
envelope show all ticks at the origin. Exact text remains available.

## Migration 0001 and ingestion

Version migrations in order with a checksum ledger and a transaction-level
advisory lock. Refuse changed checksums, gaps or newer schemas. An identical
rerun is a no-op. Execute all initial DDL in one transaction. Require UTF-8,
UTC and durable PostgreSQL commit settings. Use an isolated schema.

| Relation | Fields and constraints |
|---|---|
| span_claim | Primary key (trace_id BYTEA, span_id BYTEA), receipt_day DATE, index on receipt_day. IDs checked for length 16 and 8 bytes respectively and nonzero. |
| span | RANGE partition on receipt_day DATE, UTC derived from received_at TIMESTAMPTZ. Primary key (receipt_day, trace_id, span_id). Same ID checks, nullable parent_id BYTEA of 8 nonzero bytes. service, name TEXT required, scope, version TEXT nullable. Length and label checks follow the wire contract. start_ns, end_ns BIGINT checked positive and ordered. kind and status SMALLINT, flags BIGINT constrained to their wire ranges. |
| daily_ingest | Receipt day primary key, committed batches, inserted spans and duplicate IDs as BIGINT. No labels or per-ID counters. |
| retention_policy | Single row with keep_days constrained to 1..30 and a pending operator-approved reduction, if any. |

Use views for services, resources (service only), scopes and trace summaries
in this projection. Avoid perpetual high-cardinality dimension rows.
Per partition add B-tree (trace_id, start_ns, span_id) and BRIN (received_at).
Bind explicit day bounds for partition pruning. Add a service/time B-tree
only if measured plans justify its write cost. No JSONB index for empty
attributes. See [partitioning limitations](https://www.postgresql.org/docs/16/ddl-partitioning.html#DDL-PARTITIONING-DECLARATIVE-LIMITATIONS).
A unique key on the partitioned span table alone would allow a retry over
midnight to duplicate an earlier span.

1. Deduplicate validated rows by original position. Sort claims by key to
   reduce deadlocks between concurrent batches. Hold a shared transaction
   advisory lock against maintenance. Sample one database receipt instant
   for the request and derive its UTC date. Never use client event time as
   retention time.
2. Bind sanitized compact JSON arrays of at most 16 projected rows and
   30,000 bytes per parameter. This is transient transport to a fixed
   `jsonb_to_recordset` query. Narrow ID strings are decoded with PostgreSQL
   hex functions. Use static SQL, typed casts and host variables for every
   input including limits. No user-controlled statement fragments.
3. For each chunk insert claims with conflict do nothing, returning new keys.
   Join only those keys to the chunk for the partitioned insert in the same
   data-modifying CTE. Report inserted count from a final aggregate row.
   Duplicate count equals input count less inserted count. Update daily
   counters and commit only after every chunk succeeds. Inspect SQLCODE and
   truncation warnings after every operation, including COMMIT. Roll back
   the whole batch on any error. The driver's statement savepoints alone
   do not provide this guarantee.
4. Search and lookup use separate fixed queries with exact day bounds and
   keyset pagination. The server may materialize complete query results in
   libpq, so limit rows in SQL. Keep statement timeout at 2 s, lock timeout
   at 500 ms and idle transaction timeout at 5 s. Close cursors on all paths.

## Operations and privileges

The migration owner is a non-login role. A separately controlled migration
job creates schema objects and a constrained maintenance function. Revoke
PUBLIC privileges on the private schema and functions. Restrict search paths
to trusted schemas, qualify all objects and put pg_temp last. Give the
ingest login EXECUTE only on reviewed, fixed-input ingestion and readiness
functions. Use a dedicated non-login function owner with only necessary
table grants, including [conflict and returning columns](https://www.postgresql.org/docs/16/sql-insert.html).
Give the reader SELECT only on retained-data views and access to readiness.
Neither worker may create, alter, truncate, drop, manage roles or run
maintenance. The maintenance login may execute only the fixed daily routine.
Exclude application roles from superuser, replication and bypass-RLS grants.

Create today and two future daily partitions initially and on maintenance.
No catch-all partition. Under the exclusive maintenance lock, retire expired
claims, counters and partitions in the same transaction, retrying lock
timeouts later. Generate object names solely from server UTC dates and
quote identifiers. A missing current partition fails closed. Hide expired
data while cleanup is delayed. Until successful cleanup an expired ID claim
can still suppress replay. Monitor remaining partitions, cleanup delay and
disk space. Limit DB storage with a deployment volume quota and alert before
exhaustion. Keep PostgreSQL secrets in mounted credential files. Require
[verify-full](https://www.postgresql.org/docs/16/libpq-ssl.html) and a trusted
CA on TCP connections. Apply [REST credential handling](https://cheatsheetseries.owasp.org/cheatsheets/REST_Security_Cheat_Sheet.html)
and a self-only CSP with no inline scripts, framing or third-party assets.

Before upgrading, stop admission, drain workers, back up the database in
custom format and save role definitions securely. Restore to an isolated
instance, verify claims, counts, trace samples, privileges and migration
checksums, then migrate and smoke-test before switching. On failure keep
the old database intact. Never run an automatic destructive downgrade.
Document that backup expiry must track the operator's retention policy.

## Review decisions

Confirm the constrained collector projection, isolated worker processes,
retention by receipt date, PostgreSQL 16 baseline and the above dependencies.
A single process changing roles would increase credential exposure. A raw
document store would obstruct indexed span lookup and safe redaction.
Revisit COPY and prepared statement caching only with a representative
performance profile and compatible upstream driver support.
