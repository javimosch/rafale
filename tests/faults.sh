#!/usr/bin/env bash
# Fault injection (M10): kill -9, lying servers, hangs, locks, absurd sizes. Separate from cli.sh
# so each script stays under the 30 s test budget. Loopback only.
set -uo pipefail
cd "$(dirname "$0")/.."
R=./rafale; W=/tmp/rafale-test-faults; rm -rf /tmp/rafale-test-faults; mkdir -p /tmp/rafale-test-faults; PORT=$((20000 + RANDOM % 20000)); fail=0
python3 tests/fixture.py $PORT 2>/dev/null & SP=$!
trap 'kill $SP 2>/dev/null; rm -rf /tmp/rafale-test-faults' EXIT
sleep 0.5
U=http://127.0.0.1:$PORT
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2' want '$3'"; fail=1; fi; }
SHA=$(python3 -c "
d=bytes((i*7+3)%256 for i in range(3_000_000))
import hashlib;print(hashlib.sha256(d).hexdigest())")
# ---- M10: hardening (fault injection) ----
# kill -9 mid-download, then resume
$R get $U/f.bin --out $W/k9.bin -x 3 --segment-size 256k --limit 4m --sha256 $SHA --quiet >/dev/null 2>&1 & KP=$!
sleep 0.5; kill -9 $KP 2>/dev/null; wait $KP 2>/dev/null
ck "kill -9 left resumable state" "$([ -f $W/k9.bin.part ] && [ -f $W/k9.bin.rafale ] && echo yes)" yes
out=$($R get $U/f.bin --out $W/k9.bin -x 3 --segment-size 256k --sha256 $SHA --quiet); ck "resume after kill -9 verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["verified"],d["resumed_from"]>0)')" "True True"
$R get $U/f.bin --out $W/k8.bin -x 1 --limit 4m --sha256 $SHA --quiet >/dev/null 2>&1 & KP=$!
sleep 0.5; kill -9 $KP 2>/dev/null; wait $KP 2>/dev/null
out=$($R get $U/f.bin --out $W/k8.bin -x 1 --sha256 $SHA --quiet); ck "single-stream resume after kill -9" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["verified"],d["resumed_from"]>0)')" "True True"
ck "stale lock taken over after kill -9" "$([ -d $W/k9.bin.lock ] && echo leftover || echo clean)" clean
# lying servers
out=$($R get $U/norange --out $W/nr.bin -x 4 --sha256 $SHA --quiet); ck "server ignoring Range -> single stream, verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["verified"],d["connections"])')" "True 1"
$R get $U/liar --out $W/liar.bin -x 3 --segment-size 1m --retries 1 --quiet >/dev/null 2>&1; ck "206 longer than asked -> refused (100)" $? 100
ck "no byte of a lying segment lands past its end" "$(python3 - $W/liar.bin.part <<'PY'
import sys
d=bytes((i*7+3)%256 for i in range(3_000_000)); p=open(sys.argv[1],'rb').read()
# every non-hole byte that exists must equal the true byte at that offset
print(all(p[i]==d[i] or p[i]==0 for i in range(0,len(p),97)))
PY
)" True
$R get $U/loop --out $W/loop.bin --max-redirects 5 --quiet >/dev/null 2>&1; ck "redirect loop -> 85" $? 85
t0=$(date +%s); $R get $U/hang --out $W/hang.bin --timeout 1000 --retries 0 --quiet >/dev/null 2>&1; rc=$?; el=$(( $(date +%s) - t0 ))
ck "hung server -> network error" "$([ $rc -eq 100 ] && [ $el -le 6 ] && echo yes || echo "rc=$rc el=$el")" yes
$R get $U/f.bin --mirror "$U/ver?v=2" --out $W/poison.bin -x 3 --segment-size 1m --sha256 $SHA --quiet >/dev/null 2>&1; pr=$?
ck "poisoned mirror never yields verified success" "$([ $pr -eq 93 ] || [ $pr -eq 0 ] && echo ok)" ok
if [ $pr -eq 0 ]; then ck "(if it succeeded the bytes are right)" "$(sha256sum $W/poison.bin | cut -c1-64)" $SHA; fi
# two concurrent runs on one destination
$R get $U/f.bin --out $W/lock.bin -x 1 --limit 1m --quiet >/dev/null 2>&1 & LP=$!
sleep 0.5; $R get $U/f.bin --out $W/lock.bin --quiet >/dev/null 2>&1; ck "second run on same destination refused (95)" $? 95
kill -9 $LP 2>/dev/null; wait $LP 2>/dev/null
# absurd advertised size must not exhaust memory
BIGP=$((PORT+7)) python3 - <<'PY' 2>/dev/null &
import http.server,sys
class H(http.server.BaseHTTPRequestHandler):
    protocol_version="HTTP/1.1"
    def log_message(self,*a): pass
    def do_GET(self):
        self.send_response(206); self.send_header("Content-Range","bytes 0-0/1000000000000000"); self.send_header("Content-Length","1"); self.end_headers(); self.wfile.write(b"x")
http.server.HTTPServer(("127.0.0.1",int(__import__('os').environ['BIGP'])),H).serve_forever()
PY
BP=$!; sleep 0.5
( ulimit -v 1500000; timeout 10 $R get http://127.0.0.1:$((PORT+7))/x --out $W/big.bin -x 2 --retries 0 --timeout 1500 --quiet >/dev/null 2>&1 ); brc=$?
ck "1e15-byte size lie: no OOM/crash (exit is a clean failure, not 137/139)" "$([ $brc -ne 137 ] && [ $brc -ne 139 ] && [ $brc -ne 124 ] && echo yes || echo "rc=$brc")" yes
kill $BP 2>/dev/null


exit $fail
