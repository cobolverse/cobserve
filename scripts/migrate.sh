#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."
hash=$(sha256sum migrations/001.sql | cut -d' ' -f1)
psql -X -v ON_ERROR_STOP=1 -v hash="$hash" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(9876123);
SET LOCAL search_path = pg_catalog,pg_temp;
CREATE TABLE IF NOT EXISTS public.cv_versions(version int PRIMARY KEY,digest text NOT NULL);
SELECT count(*)=0 AS fresh FROM public.cv_versions \gset
\if :fresh
\i migrations/001.sql
INSERT INTO public.cv_versions VALUES (1,:'hash');
\endif
SELECT 1/(count(*)=1 AND bool_and(version=1 AND digest=:'hash'))::int FROM public.cv_versions;
COMMIT;
SQL
