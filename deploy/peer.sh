#!/bin/sh
# SPDX-License-Identifier: MIT
set -eu
# Unix credentials in postgres:16-bookworm. Only a private socket is opened.
cat >"$PGDATA/pg_ident.conf" <<'MAP'
workers postgres postgres
workers daemon cv_read
workers bin cv_ingest
workers sys cv_ops
workers sync cv_sentry
MAP
echo 'local all all peer map=workers' >"$PGDATA/pg_hba.conf"
