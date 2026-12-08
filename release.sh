#!/usr/bin/env bash
# Build the release artifact: a static linux binary (OpenSSL + CA roots bundled) and its digest,
# named as `rafale update` expects: rafale-<os>-<arch> and rafale-<os>-<arch>.sha256.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh >/dev/null
mkdir -p dist
machin build rafale.mfl --static -o dist/rafale-linux-amd64 2>/dev/null
file dist/rafale-linux-amd64 | grep -q "statically linked" || { echo "not static" >&2; exit 1; }
(cd dist && sha256sum rafale-linux-amd64 | cut -c1-64 > rafale-linux-amd64.sha256)
dist/rafale-linux-amd64 version
