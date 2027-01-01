#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."
v1=$(sha256sum migrations/001.sql | cut -d' ' -f1)
v2=$(sha256sum migrations/002.sql | cut -d' ' -f1)
psql -X -v ON_ERROR_STOP=1 -v v1="$v1" -v v2="$v2" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(9876123);
SET LOCAL search_path = pg_catalog,pg_temp;
CREATE TABLE IF NOT EXISTS public.cv_versions(version int PRIMARY KEY,digest text NOT NULL);
SELECT 1/(count(*)=0 OR
 (min(version)=1 AND max(version)=count(*) AND bool_and(
   (version=1 AND digest=:'v1') OR (version=2 AND digest=:'v2'))))::int FROM public.cv_versions;
SELECT count(*)=0 AS fresh,count(*)<2 AS upgrade FROM public.cv_versions \gset
\if :fresh
\i migrations/001.sql
INSERT INTO public.cv_versions VALUES (1,:'v1');
\endif
\if :upgrade
\i migrations/002.sql
INSERT INTO public.cv_versions VALUES (2,:'v2');
\endif
COMMIT;
SQL
