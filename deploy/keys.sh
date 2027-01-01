#!/bin/sh
# SPDX-License-Identifier: MIT
set -eu
umask 077
for path in /reader/token /writer/token /collector/client; do
    if ! test -s "$path"; then openssl rand -hex 32 >"$path"; fi
    grep -Eq '^[0-9a-f]{64}$' "$path"
done
! cmp -s /reader/token /writer/token || exit 2
! cmp -s /reader/token /collector/client || exit 2
! cmp -s /writer/token /collector/client || exit 2
cp /writer/token /collector/upstream
cp /collector/client /example/token
chmod 600 /reader/token /writer/token /collector/* /example/token
chmod 700 /queue
chown 1:1 /reader/token
chown 2:2 /writer/token
chown 10001:10001 /collector/* /queue /example/token
if ! test -s /sentry/key; then openssl rand -hex 16 >/sentry/key; fi
grep -Eq '^[0-9a-f]{32}$' /sentry/key
chmod 600 /sentry/key
chown 4:4 /sentry/key
