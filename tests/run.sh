#!/usr/bin/env bash
# Whole suite: two scripts, each under the 30 s budget. Needs ./rafale (./build.sh) and python3.
cd "$(dirname "$0")/.." || exit 1
rc=0
timeout 30 tests/cli.sh || rc=1
timeout 30 tests/faults.sh || rc=1
exit $rc
