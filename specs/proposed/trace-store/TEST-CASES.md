# Acceptance cases for trace-store

These are requirements for the implementation PR. No product test has run.

| ID | Suite | Input or operation | Observable result |
|---|---|---|---|
| TC-STORE-001 | cutlass | Reuse the same CVTIME record for 1..9223372036854775807, equal times, then invalid input | Exact 9223372036854775806, zero, then failure and cleared duration |
| TC-STORE-002 | cutlass | Both times bad, then just start bad. Include blanks, 0, 01, signs, spaces and max + 1 | CV-BAD-START every time |
| TC-STORE-003 | cutlass | Valid start with each bad value above as end | CV-BAD-END and zero |
| TC-STORE-004 | cutlass | End one nanosecond before start | CV-REVERSED and zero |
| TC-STORE-005 | property | At least 5,000 seeded valid and invalid time pairs, near 2^53 and BIGINT boundaries | Independent arbitrary-precision oracle agrees on status and duration. Every success satisfies start + duration = end |
| TC-STORE-006 | startup | Invalid mode, extra argument, unknown setting, inaccessible policy or bad bind | Exit 2 without a usable listener |
| TC-STORE-007 | startup | Tokens equal, file too open, symlink, CRLF, length 63 or 65, wrong case | Deployment or worker refuses startup. Distinct 64 hex with and without terminal LF works |
| TC-STORE-008 | security | No credential, repeated header, wrong token, reader posting, writer searching | 401 and Bearer challenge before body decode, no DB operation |
| TC-STORE-009 | security | Foreign Origin, ingest Origin, exact allowed UI Origin and absent Origin | First two 403, valid API calls allowed otherwise. No CORS grants or cached API responses |
| TC-STORE-010 | HTTP | Unknown path then wrong method on known path | 404 then 405 with Allow |
| TC-STORE-011 | HTTP | 8,192 then 8,193 header bytes. Targets of 2,048 and 2,049 bytes | First of each pair reaches routing. Second gives 431 or 414 respectively |
| TC-STORE-012 | HTTP | Incomplete request across deadline, ambiguous length, 16 sockets then one extra | 408 if writable, 400 and close, excess refused. No partial records |
| TC-STORE-013 | HTTP | Wrong media type, compressed body, valid JSON with UTF-8 charset | 415 before decompression for first two. Valid body accepted |
| TC-STORE-014 | HTTP | Whitespace-padded valid body exactly 1 MiB, then one byte more declared or streamed | 200 at limit. 413 beyond limit with no commit |
| TC-STORE-015 | fuzz | Mutate UTF-8, escapes, duplicate decoded keys, trailing values, nesting 16/17 | Invalid requests 400 with fixed diagnostics. No crashes, amplification or data leaks. Depth 16 passes the depth guard, 17 fails |
| TC-STORE-016 | golden | Collector-exported one-span root, then 128 spans across multiple groups | JSON 200 {}. All rows and receipt counters appear together. Nullable parent and scope, enum defaults and integer flags preserved |
| TC-STORE-017 | contract | Empty object, empty group, absent name, duplicate service.name, 129 spans, undeclared fields or status message | Reject whole request with 400, database unchanged |
| TC-STORE-018 | contract | Zero, wrong length, uppercase or malformed ID, parent equal to self, missing remote parent | Bad identifiers 400. Missing remote parent accepted |
| TC-STORE-019 | contract | Quoted max time, plain number time, 20 digits, reversed times, kind 5/6, status 2/3, flags 4294967295/4294967296 and negatives | Only canonical in-range values commit |
| TC-STORE-020 | privacy | Allow and deny the same label, change case and namespace, supply absent lists, test 128/129 bytes | Deny wins. Unknowns become redacted, oversized input rejected. Verify responses, rows and logs |
| TC-STORE-021 | privacy | Policy sizes 1024/1025, duplicate rule, illegal field, malformed label, missing terminal LF | Only valid bounded policies accepted, no partial policy activation |
| TC-STORE-022 | overload | Freeze monotonic clock, send 40 then 41 requests, advance 50 ms, occupy worker | 429 after burst, one token refills, busy worker gives 503, both carry Retry-After 1 |
| TC-STORE-023 | PostgreSQL | Fail a later chunk after 16 good rows. Inject truncation and timeout separately | 503, explicit rollback clears rows, claims and counters, next request works |
| TC-STORE-024 | PostgreSQL | Lose commit acknowledgement, restart both processes and PostgreSQL, replay conflicting batch across UTC midnight | At most one retained row per key, first committed values and dates unchanged. Duplicates counted |
| TC-STORE-025 | PostgreSQL | Conflicting repeats inside one batch, concurrent workers with reversed key order | First position wins in each batch, one committed winner per key globally. No orphan claims |
| TC-STORE-026 | migrations | Empty database, repeat migration, injected DDL failure, changed checksum, gap and newer version | Idempotent success or clean rejection without partial schema. Two migration jobs serialize |
| TC-STORE-027 | permissions | Each login attempts other roles' operations, public function access, DDL, arbitrary SELECT and adversarial search paths | Only documented grants work. Hostile objects cannot shadow trusted dependencies |
| TC-STORE-028 | operations | Kill DB, restore it, remove today's partition, inject invalid certificate and hostname | Liveness remains responsive, readiness 503 until healthy, backoff capped and reset. No insecure downgrade |
| TC-STORE-029 | retention | Insert around UTC midnight with old and future event times, expire default window and delay cleanup | Only seven receipt dates visible. Retire claims, counters and data together. Replayed key accepted after cleanup |
| TC-STORE-030 | retention | Request 0, 1, 30 and 31 days. Shorten without confirmation then confirm after dry run. Inject lock timeout | Reject invalid ranges and unconfirmed deletion. Timeout leaves old state intact. Successful run precreates two future days |
| TC-STORE-031 | integration | Restore a custom-format backup into an isolated server | Match ledger, grants, sample traces, per-day counts and ID claims before upgrade |
| TC-STORE-032 | search | Boundary receipt times, service filter, two services sharing a trace, status 2, empty range result | Half-open window, correct matching-only counts and extrema. Empty result has no cursor |
| TC-STORE-033 | API | Intervals 0/1/86400/86401 s, bad time bounds, invalid cursor, duplicate or unknown parameter and SQL metacharacters | 400 for invalid inputs, valid boundaries succeed, no SQL or values reflected |
| TC-STORE-034 | API | Limits 0/1/100/101, missing limit, equal start times, more than one page | 400 outside range, default 50. Traverse immutable data once per key with deterministic next and final null |
| TC-STORE-035 | API | Unknown trace, malformed ID, exhausted page of known trace, query timeout | 404, 400, empty 200, 503 respectively. Safe error objects only |
| TC-STORE-036 | browser | Select a span with relative interval 1..3 in envelope 0..4 at epoch above 2^53. Include overlaps and zero duration | Pixel origin 25% and width 50% within one CSS pixel, exact text and tick, distinct rows. Zero-width envelope renders |
| TC-STORE-037 | browser | Missing parent, two-node cycle, failed child, 1001 spans | No infinite walk. Visible incomplete pages, 1000 cap, unloaded parent and cycle labels, textual error |
| TC-STORE-038 | accessibility | 390x844 and 1440x900, keyboard only, reduced motion and text-only display | Reader can filter, page, select, inspect, refresh and sign out without pointer, animation or GPU |
| TC-STORE-039 | browser | Initial hour, 15-second refresh, slow response, empty result, 503, 401 and sign-out | No overlapping refresh, explicit empty/stale/error states, token cleared on auth failure or exit. No browser persistence, HTML injection or third-party requests |
| TC-STORE-040 | shutdown | SIGTERM or SIGINT while idle, writing or stalled | Admission stops, successful work persists, unfinished work rolled back or outcome reconciled by replay, process exits within grace |
| TC-STORE-041 | performance | Load seeded fixture below and measure with durable writes | Report throughput, bytes, plans and latency. Partition pruning verified and peak memory recorded under overload |
| TC-STORE-042 | interoperability | Run Java parent, COBOL child and Python child through collector. Kill and restart receiver and store. Inspect via UI | Same retained IDs and parentage across languages, no duplicate spans after replay, no unapproved labels or sensitive fixture markers |

## Measurement protocol

On PostgreSQL 16 record exact patch, compiler and driver revision, host CPU,
RAM, storage type, filesystem, connection count, durability, cache state and
workload seed. Use seed 1729 for 10,000 traces of ten spans, spread evenly
across seven simulated receipt dates in an isolated test database. No
production API may override server receipt dates. Exercise request sizes
1, 16 and 128. Measure both the configured admission cap and the database
adapter in isolation. Report committed spans/s, duplicate fraction, CPU,
resident memory, total relation size including indexes and claims, WAL
bytes, warm and cold latency separately, p50/p95/p99 over 1,000 lookups and
1,000 one-hour searches. Capture EXPLAIN (ANALYZE, BUFFERS) on sanitized
fixtures. Initial warm p95 goals are 100 ms for lookup and 500 ms for search.
Report misses, timeouts and observed limitations without dropping samples.

Run all CARS checks plus real PostgreSQL integration, official OTLP decoder
comparison, replayable malformed-input fuzzing and browser tests. Mutation
and coverage evidence must name the actual product revision. A green
template build alone supplies none of this evidence.

For the Java and Python case use an official Collector to bridge protobuf to OTLP/HTTP JSON if needed. Supply authenticated headers in the private environment. Use manual SDK context propagation in COBOL and matching allowlists at both receiver and store.
