#!/usr/bin/env bash
# Mint the canonical .mfl from the loose .src sources (sources.txt = dependency order), then build.
set -euo pipefail
cd "$(dirname "$0")"
mapfile -t SRC < sources.txt
machin encode "${SRC[@]}" > rafale.mfl
machin build rafale.mfl -o rafale
echo "built ./rafale"
