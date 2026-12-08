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
# ---- M2: ledger ----
export RAFALE_HOME=$W/home
id=$($R add $U/f.bin --out $W/L.bin -x 3 --segment-size 1m --sha256 $SHA | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
ck "add returns id" "${#id}" 8
ck "ls sees queued" "$($R ls --state queued | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["count"])')" 1
$R run --max-active 1 >/dev/null; ck "run exit" $? 0
$R wait $id --timeout 20000 >/dev/null; ck "wait done -> 0" $? 0
ck "task verified" "$($R status $id | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["state"],d["verified"])')" "done 1"
ck "ledger file hash" "$(sha256sum $W/L.bin | cut -c1-64)" $SHA
ck "events recorded" "$($R events $id | python3 -c 'import sys,json;print([e["detail"] for e in json.load(sys.stdin)["data"]["events"]])')" "['queued', 'active', 'done']"
id2=$($R add $U/nope --out $W/N.bin --quiet | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
$R run >/dev/null; $R wait $id2 --timeout 20000 >/dev/null 2>&1; ck "wait failed -> 92" $? 92
$R rm $id --purge >/dev/null; ck "rm" "$($R ls | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["count"])')" 1
$R pause $id2 >/dev/null 2>&1; ck "pause terminal -> 95" $? 95
$R status ffffffff >/dev/null 2>&1; ck "unknown task -> 92" $? 92
id3=$($R add $U/f.bin --out $W/P.bin | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
$R pause $id3 >/dev/null; ck "pause queued" "$($R status $id3 | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["state"])')" paused
$R resume $id3 >/dev/null; ck "resume queued" "$($R status $id3 | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["state"])')" queued
unset RAFALE_HOME
# ---- M4: limits ----
t0=$(date +%s%N); $R get $U/f.bin --out $W/lim.bin -x 3 --segment-size 1m --limit 1m --sha256 $SHA --quiet >/dev/null 2>&1; rc=$?; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
ck "limited exit" $rc 0
ck "limit slows segmented (>=2000ms, <9000ms)" "$([ $ms -ge 2000 ] && [ $ms -lt 9000 ] && echo yes || echo "no:$ms")" yes
t0=$(date +%s%N); $R get $U/f.bin --out $W/lim1.bin -x 1 --limit 2m --quiet >/dev/null 2>&1; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
ck "limit slows single stream (>=1000ms, <6000ms)" "$([ $ms -ge 1000 ] && [ $ms -lt 6000 ] && echo yes || echo "no:$ms")" yes
ck "conn cap" "$($R get $U/f.bin --out $W/cap.bin -x 8 --max-conn-per-host 2 --segment-size 1m --quiet | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["connections"])')" 2

# ---- M3: daemon ----
export RAFALE_HOME=$W/dhome; DP=$((40000 + RANDOM % 20000))
out=$($R daemon start --port $DP); ck "daemon start" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["daemon"])')" started
ck "daemon idempotent" "$($R daemon start --port $DP | python3 -c 'import sys,json;print(json.load(sys.stdin)["daemon"])')" already_running
$R daemon status --port $DP >/dev/null; ck "status running" $? 0
did=$($R add $U/f.bin --out $W/D.bin -x 2 --segment-size 1m --sha256 $SHA | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
$R wait $did --timeout 25000 >/dev/null; ck "daemon ran the task" $? 0
ck "daemon result hash" "$(sha256sum $W/D.bin | cut -c1-64)" $SHA
ck "http list" "$(curl -s http://127.0.0.1:$DP/tasks | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["ok"],len(d["tasks"]))')" "True 1"
hid=$(curl -s -X POST -d "{\"url\":\"$U/f.bin\",\"out\":\"$W/H.bin\",\"sha256\":\"$SHA\"}" http://127.0.0.1:$DP/tasks | python3 -c 'import sys,json;print(json.load(sys.stdin)["id"])')
$R wait $hid --timeout 25000 >/dev/null; ck "http-added task completes" $? 0
ck "http task state" "$(curl -s http://127.0.0.1:$DP/tasks/$hid | python3 -c 'import sys,json;print(json.load(sys.stdin)["task"]["state"])')" done
ck "http 404" "$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:$DP/tasks/deadbeef)" 404
ck "stop" "$($R daemon stop --port $DP | python3 -c 'import sys,json;print(json.load(sys.stdin)["daemon"])')" stopped
$R daemon status --port $DP >/dev/null; ck "status stopped -> 3" $? 3
ck "stop twice ok" "$($R daemon stop --port $DP | python3 -c 'import sys,json;print(json.load(sys.stdin)["daemon"])')" already_stopped
$R serve --host 0.0.0.0 --port $DP >/dev/null 2>&1; ck "wide bind needs token -> 82" $? 82
# a worker that died mid-task gets re-queued
sid=$($R add $U/f.bin --out $W/S.bin --sha256 $SHA | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
python3 - "$RAFALE_HOME/tasks/$sid.json" <<'PY'
import json,sys; p=sys.argv[1]; t=json.load(open(p)); t["state"]="active"; t["pid"]=999999; json.dump(t,open(p,"w"))
PY
$R run --max-active 1 >/dev/null; $R wait $sid --timeout 25000 >/dev/null; ck "stale worker requeued and finished" $? 0
unset RAFALE_HOME
exit $fail
