# Inspect Sentry errors alongside traces

Cobserve accepts a single uncompressed Sentry `event` per envelope from
trusted local workloads. It stores the server receipt time, event ID,
severity, a reviewed label and optional trace and span IDs. A free-text
message displays as `redacted`. No Sentry cloud account is required.

## Run locally

Use a dedicated PostgreSQL 16 database named `cv`. Back it up before
upgrading and verify restoration on a copy. Run `scripts/migrate.sh` from
the checkout as the migration administrator with `PGDATABASE=cv` and an
absolute socket directory in `PGHOST`. It verifies every existing migration
digest before applying missing versions under one lock and transaction.
A failed upgrade rolls back. Restore the backup to roll back a completed
upgrade. Older migration scripts reject the new ledger.

Use PostgreSQL peer authentication with separate OS users for `cv_read`,
`cv_sentry`, `cv_ops` and `cv_ingest`. Keep the reader and Sentry workers
in the same private network namespace as their trusted clients. Provision
a private, regular, worker-owned key file with 32 random lowercase hex
characters, optionally followed by one LF. Keep it separate from the
64-character reader and OTLP bearer tokens.

Run these commands in separate shells, each as its own worker. Keep
`PGHOST` set to the local socket directory in both shells.

```sh
COBSQL_DB='dbname=cv user=cv_sentry' \
COBSERVE_SENTRY_PROJECT=42 \
COBSERVE_SENTRY_KEY_FILE=/run/private/sentry/key \
build/cobserve sentry
```

```sh
COBSQL_DB='dbname=cv user=cv_read' \
COBSERVE_ORIGIN=http://127.0.0.1:8080 \
COBSERVE_TOKEN_FILE=/run/private/reader/token \
build/cobserve read
```

Check `GET /ready` on ports 4321 and 8080. Configure
[cobsentry](https://github.com/cobolverse/cobsentry) with the DSN
`http://<public-key>@127.0.0.1:4321/42` through its deployment environment.
The public key routes events for one project. It cannot establish a
trusted sender identity. Isolate the network, leave port 4321 unpublished,
and never expose the key to the browser. Restart both sender and receiver
after rotating the key. The first successful worker startup binds the
database to its project for life.

For the supplied Compose deployment use `docker compose --profile sentry up --build`.
This adds the receiver to the existing private namespace, with project 42
and a key in its private volume. Run the sender in the same namespace
(`network_mode: service:gateway`) with its DSN provisioned separately.
The example remains an OTLP producer. The PostgreSQL initialization
script installs the Sentry peer mapping only for fresh volumes. On an
existing volume add `workers sync cv_sentry` to the existing PostgreSQL
`pg_ident.conf` map and reload PostgreSQL before starting the receiver.
The mapping assumes UID 4 is `sync` in the pinned PostgreSQL image.

## Read back an event

Sign into `http://127.0.0.1:8080/` using the reader token. Choose **Events**
and select a time window and severity, or enter an exact event ID. The
default range covers the last hour. **Open trace** highlights the matching
span when loaded. A trace can arrive after the event or expire before it.

The authenticated JSON endpoints are `GET /api/v1/events?from=…&to=…`
and `GET /api/v1/events/{eventId}`. Times in the query are Unix seconds
with an exclusive end. Keep the same filters and use `before=<next>` for
the next page. Results use decimal microsecond strings and UTC server
receipt time. A replay does not change the original fields or receipt
time. Event expiry follows the existing `cv.maintain` policy. Run the
maintenance job even when only the Sentry worker is active.

See the [wire contract](../specs/implemented/sentry-ingest/SPEC.md) for
bounds, authentication and error handling. SDK defaults may enable gzip,
client reports or sessions. These inputs are rejected. The tested Python
client configuration is in [the interoperability test](../tests/integration/sentry.py).

## Reproduce the checks

Use a non-root user with `initdb`, `pg_ctl`, `psql` and `createdb` on PATH
or available through `pg_config --bindir`. The tests own a temporary
cluster with a private socket directory and no TCP listener. Reserve
loopback ports 4320, 4321 and 8080 in a disposable network namespace.

* `make sentry-test` runs the migration, permission, live protocol, replay,
  retention and recovery suites without contacting any external service.
* `make sentry-interop` adds real clients, restart readback and the live UI.
  Build `make -C ../cobsentry build/sdkdrive` first or set `COBSENTRY_DIR`
  to the built checkout. Use `PYTHON=/path/to/venv/bin/python` with
  `sentry-sdk==2.78.0` and Node with `playwright-core`. Chrome is the default.
  Set `BROWSER_EXE` for a local Chromium executable. These clients are
  test dependencies only.
