#!/usr/bin/env bash
# Black-box tests of ./rafale against the loopback fixture. Under 30 s, no network.
set -uo pipefail
cd "$(dirname "$0")/.."
R=./rafale; W=$(mktemp -d); PORT=$((20000 + RANDOM % 20000)); fail=0
python3 tests/fixture.py $PORT 2>/dev/null & SP=$!
trap 'kill $SP 2>/dev/null; rm -rf "$W"' EXIT
sleep 0.5
U=http://127.0.0.1:$PORT
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2' want '$3'"; fail=1; fi; }
SHA=$(python3 -c "
d=bytes((i*7+3)%256 for i in range(3_000_000))
import hashlib;print(hashlib.sha256(d).hexdigest())")

out=$($R get $U/f.bin --dir $W --sha256 $SHA --quiet 2>/dev/null); rc=$?
ck "get exit" $rc 0
ck "get verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["data"]["verified"],d["data"]["bytes"])')" "True 3000000"
ck "file hash" "$(sha256sum $W/f.bin | cut -c1-64)" $SHA

$R get $U/redir --dir $W --out $W/r.bin --quiet >/dev/null 2>&1; ck "redirect exit" $? 0
ck "redirect bytes" "$(stat -c%s $W/r.bin)" 3000000

$R get $U/nope --dir $W --quiet >/dev/null 2>&1; ck "404 -> 92" $? 92

$R get $U/f.bin --out $W/bad.bin --sha256 $(printf '0%.0s' {1..64}) --quiet >/dev/null 2>&1; ck "mismatch -> 93" $? 93
ck "mismatch leaves no part" "$(ls $W/bad.bin* 2>/dev/null | wc -l)" 0

$R get $U/cut --out $W/c.bin --quiet >/dev/null 2>&1; ck "truncated -> 100" $? 100
ck "part kept for resume" "$(stat -c%s $W/c.bin.part)" 1500000
head -c 1000000 $W/f.bin > $W/p.bin.part
out=$($R get $U/f.bin --out $W/p.bin --sha256 $SHA --quiet 2>/dev/null); rc=$?
ck "resume exit" $rc 0
ck "resume from" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["resumed_from"])')" 1000000
ck "resume hash" "$(sha256sum $W/p.bin | cut -c1-64)" $SHA
printf 'garbage' > $W/g.bin.part
$R get $U/f.bin --out $W/g.bin --sha256 $SHA --quiet >/dev/null 2>&1; ck "stale part prefix mismatch is caught" $? 93

ck "unknown cmd" "$($R nope >/dev/null 2>&1; echo $?)" 80
ck "stdout is one json line" "$($R get $U/f.bin --out $W/x.bin --quiet 2>/dev/null | wc -l)" 1
ck "help-json parses" "$($R help-json | python3 -c 'import sys,json;print("get" in json.load(sys.stdin)["commands"])')" True
# ---- M1: segments, mirrors, resume ----
out=$($R get $U/f.bin --out $W/s.bin -x 4 --segment-size 512k --sha256 $SHA --quiet 2>/dev/null); rc=$?
ck "segmented exit" $rc 0
ck "segmented shape" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["segments"],d["connections"],d["verified"])')" "6 4 True"
ck "segmented state cleaned" "$(ls $W/s.bin.* 2>/dev/null | wc -l)" 0
out=$($R get $U/f.bin --mirror http://127.0.0.1:1/f.bin --mirror $U/f.bin --out $W/m.bin -x 3 --segment-size 1m --sha256 $SHA --quiet 2>/dev/null); rc=$?
ck "mirrors (one dead) exit" $rc 0
ck "mirror file hash" "$(sha256sum $W/m.bin | cut -c1-64)" $SHA
$R get $U/flakyseg --out $W/k.bin -x 4 --segment-size 1m --retries 1 --quiet >/dev/null 2>&1; ck "segment failure -> 100" $? 100
ck "state kept" "$(ls $W/k.bin.rafale $W/k.bin.part 2>/dev/null | wc -l)" 2
out=$($R get $U/f.bin --out $W/k.bin -x 4 --segment-size 1m --sha256 $SHA --quiet 2>/dev/null); rc=$?
ck "segment resume exit" $rc 0
ck "segment resume skipped done" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["resumed_from"] > 0)')" True
ck "segment resume hash" "$(sha256sum $W/k.bin | cut -c1-64)" $SHA
$R get $U/f.bin --out $W/x1.bin -x 1 --quiet >/dev/null 2>&1; ck "-x 1 single stream" "$(stat -c%s $W/x1.bin)" 3000000
exit $fail
