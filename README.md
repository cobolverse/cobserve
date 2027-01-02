# Cobserve

Experimental PostgreSQL-backed trace storage and inspection for COBOLverse. This branch is under active review and is not production ready.

The ingestion process accepts a restricted, privacy-filtered OTLP/HTTP JSON projection. The read process serves an authenticated search and waterfall UI. The static Pages explorer uses a synthetic cross-language capture and has no live backend connection.

## Sentry events

The optional [Sentry receiver and Events view](docs/SENTRY.md) accept
single, uncompressed error events from trusted local workloads. Run
`make sentry-test` for the disposable database suite. Use
`make sentry-interop` for live cobsentry, Python SDK and browser checks.

## Current status

GnuCOBOL 3.2 unit, seeded property and mutation tests pass. A local test sent nested COBOL spans through Cobcollect to PostgreSQL and retrieved them through the authenticated API. Java, COBOL and Python trace relationships were also captured. The five Cobserve-specific agent evaluation tasks pass their selfchecks. A fresh Compose database migrated and stored the example spans after health probes were run manually. Automatic Podman health scheduling failed in the test environment, so unattended startup is not yet verified. The approved store specification remains proposed because its full acceptance suite is incomplete. Do not use for production or sensitive data.

See [trace-store specification](specs/proposed/trace-store/SPEC.md) for the intended contract. All limits, shutdown behavior, recovery guarantees and security requirements remain under verification.

## Development

Install GnuCOBOL 3.2, a C compiler, libpq, libmicrohttpd, OpenSSL, Python with PyYAML and jsonschema, and ShellCheck. Run `make build`, `make test`, `make validate`, and `FULL=1 make validate`. PostgreSQL integration requires an isolated disposable PostgreSQL 16 cluster and `scripts/migrate.sh`. Browser checks additionally require Chrome and Playwright.

The `compose.yaml` deployment is experimental. Generated credentials are local secrets and must not be committed. The supplied allowlist contains only example names.

[SDK](https://github.com/cobolverse/cobotel) · [instrumenter](https://github.com/cobolverse/cobinstrument) · [collector](https://github.com/cobolverse/cobcollect)

### Isolated PostgreSQL integration checks

For a disposable PostgreSQL 16 cluster, set `PGHOST` to its absolute Unix socket directory and run `make test-postgres-migrations`. The current database user must be allowed to create and drop a temporary database and set the `cv_*` roles. The test creates a randomly named database, verifies concurrent and repeated migrations, checksum rejection, role permissions, batch rollback and first-write-wins behavior, and drops that database afterward. Never point the test at a production cluster.
