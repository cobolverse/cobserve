# Observability roadmap and integration evidence

All four products are in design review. This plan tracks the gaps before an integrated release. The inherited checks exercise a check-digit example. None measure the proposed implementations.

## Integration order

| Phase | Deliverable | Exit evidence |
|---|---|---|
| 0 | Four reviewed contracts plus one static site contract per repository | A human sets status to approved and records their handle, labels protected changes and merges. Separately approve dependencies and removal of stable sample interfaces. |
| 1 | [cobotel](https://github.com/cobolverse/cobotel/issues/1) manual traces, console, file, then OTLP/HTTP JSON | Inspect independent Java → COBOL → Python context and a direct Jaeger export. Verify disabled, unsampled, failed and partial exports. |
| 2 | [cobinstrument](https://github.com/cobolverse/cobinstrument/issues/1) program spans and source maps | Recompile original and transformed ARITH and PACKED. Compare bytes, exit codes and all output effects. Fail closed outside supported grammar. |
| 3 | [cobcollect](https://github.com/cobolverse/cobcollect/issues/1) authenticated JSON, projection, disk queue and delivery | Verify file-only operation, timeouts, saturation, durable replay and loss accounting with an independent receiver. |
| 4 | [cobserve](https://github.com/cobolverse/cobserve/issues/1) migrations, ingest, query and live waterfall | Verify storage with PostgreSQL 16, role isolation, statement limits, duplicate handling, retention, backup restore and UI pagination. |
| 5 | Reproducible Compose deployment using pinned builds, health checks, persistent volumes, migrations and a finite example job | From a clean clone run docker compose up --build. Reconcile emitted, committed and displayed IDs through restart. Separately verify the four static experiences. |
| 6 | Reliability and performance | Publish reproducible outcomes with exact sample sizes, CPU, memory, compiler, configuration, durability settings and failures. |
| 7 | Expanded signals, instrumentation and analysis | Separate proposals and test evidence for each capability below. |

The SDK does not import downstream products. Generated programs consume a pinned SDK. The collector depends on a wire contract, with a standalone file destination. Cobserve consumes the same filtered contract and may deploy the collector, never the reverse. Keep the collector's own optional SDK output on a separate sink with no route back to its receiver.

## Baseline that ran

The existing [cobol-bench runner](https://github.com/cobolverse/cobol-bench/tree/67924653088d40e861da1bbb5e9fdc94827ad4a1d1f7fe6b0051060021c437ba) already parses OTEL DISPLAY markers and uses Python to export traces and metrics. No edits were made to that project. In a private Linux environment with GnuCOBOL 3.2.0 on an AMD Ryzen 9 9900X, its existing trace exporter sent one request to local Jaeger 2.23.0 with temporary in-memory storage. This was a connectivity check under concurrent load, unsuitable for performance comparisons.

To reproduce, start a clean Jaeger instance listening only on loopback with the release's all-in-one configuration. In a fresh checkout of the pinned benchmark use a clean environment with no ambient OTEL configuration.

```sh
out=$(mktemp -d)
OTEL_EXPORTER_OTLP_TRACES_ENDPOINT=http://127.0.0.1:4318/v1/traces \
  python3 -m cobench run --compilers gnucobol --programs arith,packed \
  --warmup 1 --reps 3 --out "$out"
```

Both workloads matched their expected output. The traces POST returned HTTP 200. Retrieve the printed trace ID via Jaeger's GET /api/v3/traces/{traceId}. Flatten resourceSpans and scopeSpans across all result records. Compare the multiset of trace ID, span ID, parent (empty for roots), name, start and end nanoseconds with the local otel/traces.json. All 22 tuples matched. There was one suite, one compiler, two benchmarks, two builds, eight runs and eight inner loops. Keep raw files local because the runner includes host metadata.

This baseline bypassed all four new products. The native SDK and generated program span must be verified separately. Preserve original marker lines. Never attribute the runner's suite trace to the new SDK or join unrelated traces by time.

## Planned acceptance deployment

* In a private namespace, route jobs to 127.0.0.1 port 4318 and forward to the store on 4320. Map only the authenticated read gateway to host loopback. Do not publish database, queue or ingest ports. Mount independent private tokens for each role. Keep credentials out of command lines, build contexts and Pages.
* For the native example, choose the otlp exporter and signal endpoint, set a fixed service name and supply the collector token through COBOTEL_TOKEN_FILE. Do not set a generic base endpoint on the benchmark runner during the trace-only phase, as that also sends metrics. A local test launcher can supply its private header in memory.
* Share reviewed allowlists between collector and store for service, scope, version and span labels. Include the benchmark's seven span names, the approved program names and the exact service and scope names. An empty list deliberately redacts every label. Include a forbidden synthetic marker and assert its absence from disk, database, logs, API and public artifacts.
* For the distributed trace use official Java and Python SDKs. Propagate a W3C header into a manually instrumented COBOL child, then propagate its active context into Python. Use a pinned official OpenTelemetry Collector as a protocol bridge from protobuf to OTLP/HTTP JSON where required. Require one trace with the correct two parent edges and distinct span IDs. Test the unsampled chain too.
* Stop storage, fill the queue, restart both processes, drop an acknowledgement and reconcile accepted IDs. Confirm bounded rejection, no silent eviction and one visible retained span per key. Preserve duplicate statistics. Document at-least-once retry windows and uncertain delivery. Run a backup restore into an isolated database and compare the same IDs before upgrading.
* Keep public demos static. Publish no credentials or data from the private benchmark run. Regenerate synthetic fixtures with product binaries, check hashes and compare accessible fallback and GPU picking against the same data.

## Measurements still needed

Use at least 30 paired repetitions in randomized order on an otherwise idle pinned host. Keep warmups separate. Record medians, p95, p99, confidence intervals and failures. Subtract timer overhead only when separately measured. Include native and compiler-specific control programs. Targets below are aspirational.

| Area | Measurement |
|---|---|
| SDK | Disabled overhead below 1%, sampled in-memory span below 5 microseconds. Time unsampled calls, START, END, attribute insertion, JSON and future protobuf encoding separately. |
| Collector | 50,000 spans/s goal. Compare durable and memory modes separately, include refusals, CPU, RSS, disk sync latency, backlog, recovery time and duplicates under a 30-minute sustained load and a forced outage. |
| PostgreSQL | Sweep batch sizes, published schema and index settings. Report committed spans/s, WAL and table/index bytes per span, search and lookup percentiles, cold vs warm, and partition pruning. |
| Browser | Time first usable render, selection and replay at fixed scene sizes. Include no-GPU controls, reference images, desktop and phone viewports. |

The initial collector's 100 requests/s limit and 128 spans/request bound a single instance to **12,800 spans/s** even before disk costs. The larger goal needs a separate capacity review, such as measuring four isolated replicas against the same durable backend. Do not turn off admission controls for the comparison.

## Deferred work

* **SDK** — providers and scopes, typed attributes and resource configuration, events, links, tracestate, baggage, configurable samplers, logs, counters, up-down counters, histograms, gauges and temporality. Add durable spooling before protobuf and optional gRPC. Specify nonblocking flush, context isolation under threads and fork, and explicit queue policies.
* **Transformation** — static and dynamic CALL, sections, paragraphs, PERFORM variants, COPY and continuations, directives, recursion, alternate exits, exception handlers, SQLCODE and transactions, indexed file status, optional DISPLAY and batch boundaries. Require equivalence of files and database effects and minimized regressions for every expansion.
* **Collection** — metrics and logs endpoints, protobuf, spool input, normalization, enrichment, routing, batching, probabilistic and tail sampling, deduplication, cardinality controls, direct database and console sinks, self-observation and horizontal load evidence.
* **Storage** — typed event, link, log, metric series, point, bucket, service edge, batch, alert rule/history and ingestion tables with migrations. Compare prepared batches with COPY, inspect BRIN and selective GIN costs, enforce quotas and retention, design rollups and verify restore and upgrade runbooks.
* **Analysis** — span, log and metric search, latency, throughput, error rates, alerts and retention controls. Separate static edges from observed edges. Compute exclusive paragraph time by subtracting the union of clipped child intervals. Include flame graphs, job rates, exit codes, retries, stalls and historical windows. Store only reviewed operation metadata for PostgreSQL, embedded SQL and file I/O. Define future DB2, VSAM and TurboIMAGE adapters.
* **Modernization** — compare compilers, translated Rust, operating systems and storage backends with matched inputs. Export trace-linked, redacted paths, source locations, bottlenecks, errors and dependencies as versioned machine-readable data. Never export record contents or bind values by default.
* **Optimization experiments** — compare fixed pools and table-driven decoding against a correctness oracle before vectorized aggregation or GPU visualization. Benchmark equivalent durability and workloads against independent implementations.

## Ecosystem review

cobfront supplies positions and preprocessing. cobls is a potential source-map consumer. cobstd's bounded JSON record cannot hold a full 1 MiB request. cobsql provides a PostgreSQL path through libpq. cobpkg can lock Git revisions. The template vendors cutlass and uses cobcov with cobol2rust for coverage. cobsmith and crustsmith can generate replayable differential inputs, and cobreduce accepts a failure predicate for minimization. cobstat tracks public default-branch CI. The Pages proposals identify exact cob3d and cobgl revisions and require an explicit redistribution decision.
