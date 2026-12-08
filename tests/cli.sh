#!/usr/bin/env bash
# Black-box tests of ./rafale against the loopback fixture. Under 30 s, no network.
set -uo pipefail
cd "$(dirname "$0")/.."
R=./rafale; W=/tmp/rafale-test-cli; rm -rf /tmp/rafale-test-cli; mkdir -p /tmp/rafale-test-cli; PORT=$((20000 + RANDOM % 20000)); fail=0
export POST_LOG=$W/post.log
python3 tests/fixture.py $PORT 2>/dev/null & SP=$!
trap 'kill $SP 2>/dev/null; rm -rf /tmp/rafale-test-cli' EXIT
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
# pause a RUNNING single-stream task mid-transfer (throttled so it is still active)
pid4=$($R add $U/f.bin --out $W/P4.bin -x 1 --limit 300k | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
$R exec $pid4 >/dev/null 2>&1 & EP=$!; sleep 1.2; $R pause $pid4 >/dev/null; wait $EP
ck "running task pauses mid-transfer" "$($R status $pid4 | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["state"], 0 < d["bytes"] < 3000000)')" "paused True"
$R resume $id3 >/dev/null; ck "resume queued" "$($R status $id3 | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["state"])')" queued
unset RAFALE_HOME
# ---- M9: aria2 JSON-RPC ----
export RAFALE_HOME=$W/rhome; RP2=$((50000 + RANDOM % 9000))
$R daemon start --port $RP2 >/dev/null; mkdir -p $W/rpcout
python3 tests/rpctest.py $RP2 $U $W/rpcout $SHA > $W/rpc.out 2>&1; rrc=$?; cat $W/rpc.out
ck "rpc suite" $rrc 0
$R daemon stop --port $RP2 >/dev/null
RAFALE_TOKEN=tok123 $R daemon start --port $RP2 >/dev/null; rm -rf /tmp/rafale-test-cli/rpcout; mkdir -p $W/rpcout
python3 tests/rpctest.py $RP2 $U $W/rpcout $SHA tok123 > $W/rpc2.out 2>&1; ck "rpc suite with token" $? 0; grep FAIL $W/rpc2.out
$R daemon stop --port $RP2 >/dev/null
$R daemon start --port $RP2 --rpc-allow-origin http://ariang.local >/dev/null
ck "CORS only for the named origin" "$(curl -s -i -X POST -H 'Origin: http://ariang.local' -d '{"id":1,"method":"aria2.getVersion","params":[]}' http://127.0.0.1:$RP2/jsonrpc | grep -ci 'access-control-allow-origin: http://ariang.local')" 1
ck "CORS refused for others" "$(curl -s -i -X POST -H 'Origin: http://evil.example' -d '{"id":1,"method":"aria2.getVersion","params":[]}' http://127.0.0.1:$RP2/jsonrpc | grep -ci 'access-control-allow-origin')" 0
$R daemon stop --port $RP2 >/dev/null; unset RAFALE_HOME

# ---- M8: self-care ----
mkdir -p $W/rel; cp $R $W/rel/rafale-linux-amd64; printf '\0' >> $W/rel/rafale-linux-amd64   # a "newer" build: different bytes
sha256sum $W/rel/rafale-linux-amd64 | cut -c1-64 > $W/rel/rafale-linux-amd64.sha256
python3 -m http.server $((PORT+1)) --directory $W/rel --bind 127.0.0.1 >/dev/null 2>&1 & RP=$!; sleep 0.7
cp $R $W/self; chmod +x $W/self
ck "update --check says stale" "$(RAFALE_RELEASE_BASE=http://127.0.0.1:$((PORT+1)) $W/self update --check | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["current"])')" False
ck "update swaps" "$(RAFALE_RELEASE_BASE=http://127.0.0.1:$((PORT+1)) $W/self update | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["updated"])')" True
ck "updated binary matches release" "$(sha256sum $W/self | cut -c1-64)" "$(cut -c1-64 $W/rel/rafale-linux-amd64.sha256)"
ck "backup kept" "$([ -f $W/self.bak ] && echo yes)" yes
ck "now current" "$(RAFALE_RELEASE_BASE=http://127.0.0.1:$((PORT+1)) $W/self update | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["current"])')" True
echo "tampered" > $W/rel/rafale-linux-amd64.sha256; printf '%064d\n' 0 > $W/rel/rafale-linux-amd64.sha256
cp $R $W/self2; RAFALE_RELEASE_BASE=http://127.0.0.1:$((PORT+1)) $W/self2 update >/dev/null 2>&1; ck "hash mismatch refused -> 105" $? 105
ck "binary untouched after refusal" "$(sha256sum $W/self2 | cut -c1-20)" "$(sha256sum $R | cut -c1-20)"
kill $RP 2>/dev/null
ck "install" "$($R install --dir $W/bin | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["action"])')" installed
ck "installed runs" "$($W/bin/rafale version | python3 -c 'import sys,json;print(json.load(sys.stdin)["ok"])')" True
ck "uninstall" "$($R uninstall --dir $W/bin | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["removed"])')" True
ck "uninstall twice ok" $($R uninstall --dir $W/bin >/dev/null; echo $?) 0
FEEDBACK_RELAY=$U/relay $R feedback "segment 3 times out" --kind bug >/dev/null; ck "feedback delivered" "$(grep -c 'segment 3 times out' $W/post.log)" 1
ck "telemetry off without URL" "$($R telemetry | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["enabled"])')" False
export RAFALE_HOME=$W/thm; RAFALE_TELEMETRY_URL=$U/tel $R get $U/f.bin --out $W/tel.bin --quiet 2>$W/tel.err >/dev/null; sleep 0.7
ck "telemetry notice on stderr" "$(grep -c '\[telemetry\]' $W/tel.err)" 2
ck "telemetry sent" "$(grep -c '"tool":"rafale"' $W/post.log)" 1
ck "payload is allow-listed, no url/path" "$(grep '"tool":"rafale"' $W/post.log | python3 -c '
import sys,json
d=json.loads(sys.stdin.readline())
ok=set(d)<={"tool","version","event","verb","os","arch","exit_class","install_id","ts"} and "f.bin" not in json.dumps(d) and "127.0.0.1" not in json.dumps(d)
print(ok, d["verb"], d["exit_class"])')" "True get 0"
: > $W/post.log; DO_NOT_TRACK=1 RAFALE_TELEMETRY_URL=$U/tel $R get $U/f.bin --out $W/tel2.bin --quiet >/dev/null 2>&1; sleep 0.5
ck "DO_NOT_TRACK honoured" "$(grep -c rafale $W/post.log)" 0
: > $W/post.log; CI=1 RAFALE_TELEMETRY_URL=$U/tel $R get $U/f.bin --out $W/tel3.bin --quiet >/dev/null 2>&1; sleep 0.5
ck "off in CI" "$(grep -c rafale $W/post.log)" 0
unset RAFALE_HOME

# ---- M7: headers, cookies, auth, proxy ----
H="--header X-Test:\ 1"
$R get $U/auth --out $W/au0.bin --quiet >/dev/null 2>&1; ck "no creds -> 90" $? 90
out=$($R get $U/auth --out $W/au1.bin --header "X-Test: 1" --bearer s3cr3t --cookie sid=abc --quiet); ck "headers+bearer+cookie" "$(cat $W/au1.bin)" secret-data
printf '127.0.0.1\tFALSE\t/\tFALSE\t0\tsid\tabc\n' > $W/cj.txt
$R get $U/auth --out $W/au2.bin --header "X-Test: 1" --bearer s3cr3t --load-cookies $W/cj.txt --quiet >/dev/null; ck "netscape cookie jar" "$(cat $W/au2.bin)" secret-data
mkdir -p $W/nh; printf 'machine 127.0.0.1 login u password p\n' > $W/nh/.netrc
HOME=$W/nh $R get $U/basic --out $W/au3.bin --netrc --quiet >/dev/null 2>&1; ck "netrc supplies basic auth" "$(cat $W/au3.bin)" basic-ok
$R get $U/basic --out $W/au3b.bin --user u:p --quiet >/dev/null 2>&1; ck "--user basic auth" "$(cat $W/au3b.bin)" basic-ok
$R get $U/xredir --out $W/au4.bin --header "X-Test: 1" --bearer s3cr3t --cookie sid=abc --quiet >/dev/null 2>&1; ck "creds NOT sent to another host after redirect -> 90" $? 90
$R get $U/auth --out $W/au5.bin --header $'X-A: b\r\nX-Evil: 1' --quiet >/dev/null 2>&1; ck "header injection refused -> 85" $? 85
export RAFALE_HOME=$W/nhome
sid=$($R add $U/auth --out $W/au6.bin --header "X-Test: 1" --bearer s3cr3t --cookie sid=abc --proxy http://user:pw@127.0.0.1:1 | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
st=$($R status $sid)
ck "secrets redacted in status" "$(echo "$st" | grep -c 's3cr3t\|sid=abc\|pw@')" 0
ck "redaction marker present" "$(echo "$st" | grep -c redacted)" 1
ck "ledger dir private" "$(stat -c %a $RAFALE_HOME/tasks)" 700
$R rm $sid >/dev/null; unset RAFALE_HOME
export CONNECT_LOG=$W/proxy.log; kill $SP; python3 tests/fixture.py $PORT 2>/dev/null & SP=$!; sleep 0.5
$R get http://nonexistent.invalid:80/f.bin --out $W/px.bin --proxy $U --sha256 $SHA --quiet >/dev/null 2>&1; ck "http proxy absolute-form" $? 0
ck "proxy saw request" "$([ $(grep -c 'proxied:/f.bin' $W/proxy.log) -ge 1 ] && echo yes)" yes
$R get https://secure.invalid/f.bin --out $W/px2.bin --proxy $U --retries 0 --quiet >/dev/null 2>&1; ck "https via CONNECT refused by proxy -> failure" "$([ $? -ne 0 ] && echo yes)" yes
ck "CONNECT issued for https target" "$(grep -c 'connect:secure.invalid:443' $W/proxy.log)" 1

# ---- M7b: FTP ----
FP=$((20000 + RANDOM % 20000)); python3 tests/ftpfixture.py $FP 2>/dev/null & FPID=$!; sleep 0.5
out=$($R get ftp://127.0.0.1:$FP/pub/f.bin --out $W/ftp.bin --sha256 $SHA --quiet); rc=$?
ck "ftp exit" $rc 0
ck "ftp verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["kind"],d["verified"],d["bytes"])')" "ftp True 3000000"
head -c 1200000 $W/f.bin > $W/ftpr.bin.part
out=$($R get ftp://127.0.0.1:$FP/pub/f.bin --out $W/ftpr.bin --sha256 $SHA --quiet); ck "ftp resume (REST)" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["resumed_from"])')" 1200000
$R get ftp://127.0.0.1:$FP/pub/nope --out $W/ftpn.bin --quiet >/dev/null 2>&1; ck "ftp missing -> 92" $? 92
kill $FPID 2>/dev/null

# ---- M6: torrent via essaim (local seeder, no network) ----
ES=${RAFALE_ESSAIM:-$HOME/ai/essaim/essaim}
if [ -x "$ES" ]; then
  export RAFALE_ESSAIM=$ES; python3 tests/mktorrent.py $W/tor; TP=$((30000 + RANDOM % 9000))
  $ES seed $W/tor/t.torrent --dir $W/tor/seed --port $TP --duration 25000 >/dev/null 2>&1 & ESP=$!
  sleep 1.5
  out=$($R get $W/tor/t.torrent --dir $W/tordl --peer 127.0.0.1:$TP --no-dht --quiet 2>/dev/null); rc=$?
  ck "torrent get exit" $rc 0
  ck "torrent shape" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["kind"],d["verified"],d["bytes"],d["segments"])')" "torrent True 700000 11"
  ck "torrent bytes match" "$(sha256sum $W/tordl/blob.bin | cut -c1-20)" "$(sha256sum $W/tor/seed/blob.bin | cut -c1-20)"
  export RAFALE_HOME=$W/thome
  tid=$($R add $W/tor/t.torrent --dir $W/tordl2 --peer 127.0.0.1:$TP --no-dht | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
  $R run --max-active 1 >/dev/null; $R wait $tid --timeout 30000 >/dev/null; ck "torrent as ledger task" $? 0
  ck "task kind" "$($R status $tid | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["kind"],d["state"])')" "torrent done"
  unset RAFALE_HOME; kill $ESP 2>/dev/null
  out=$(RAFALE_ESSAIM=/nonexistent $R get magnet:?xt=urn:btih:0000000000000000000000000000000000000000 --dir $W/x --quiet 2>/dev/null); rc=$?
  ck "missing engine -> 92" $rc 92
  unset RAFALE_ESSAIM
else echo "skip M6 (no essaim binary)"; fi

# ---- M5: integrity, metalink, etag, content-disposition ----
SHA1=$(python3 -c "
d=bytes((i*7+3)%256 for i in range(3_000_000))
import hashlib;print(hashlib.sha1(d).hexdigest())")
SHA2=$(python3 -c "
d=bytes((i*7+3)%256 for i in range(3_000_000))[::-1]
import hashlib;print(hashlib.sha256(d).hexdigest())")
out=$($R get $U/f.bin --out $W/a1.bin --sha1 $SHA1 --quiet); ck "sha1 verified" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["verified"])')" True
$R get $U/f.bin --out $W/a2.bin --checksum sha-256=$SHA --quiet >/dev/null; ck "--checksum sha-256" $? 0
MD5=$(python3 -c "
d=bytes((i*7+3)%256 for i in range(3_000_000))
import hashlib;print(hashlib.md5(d).hexdigest())")
out=$($R get $U/f.bin --out $W/a3.bin --checksum md5=$MD5 --quiet); ck "md5 verified" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["verified"])')" True
$R get $U/f.bin --out $W/a3b.bin --checksum md5=00 --quiet >/dev/null 2>&1; ck "short md5 refused -> 85" $? 85
$R get $U/f.bin --out $W/a3c.bin --checksum sha-512=00 --quiet >/dev/null 2>&1; ck "unsupported algo -> 85" $? 85
$R get $U/f.bin --out $W/a4.bin --sha1 $(printf '0%.0s' {1..40}) --quiet >/dev/null 2>&1; ck "sha1 mismatch -> 93" $? 93
cat > $W/t.meta4 <<EOF2
<?xml version="1.0" encoding="UTF-8"?>
<metalink xmlns="urn:ietf:params:xml:ns:metalink">
 <file name="../evil/ml.bin"><size>3000000</size>
  <hash type="md5">00000000000000000000000000000000</hash>
  <hash type="sha-256">$SHA</hash>
  <url priority="2">$U/f.bin</url>
  <url priority="1">http://127.0.0.1:1/dead.bin</url>
  <url priority="3">ftp://example.com/skip.bin</url>
 </file>
</metalink>
EOF2
out=$($R get $W/t.meta4 --dir $W --quiet -x 2 --segment-size 1m); rc=$?
ck "metalink exit" $rc 0
ck "metalink name sanitised + verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["path"].split("/")[-1],d["verified"])')" "ml.bin True"
ck "metalink file there" "$(sha256sum $W/ml.bin | cut -c1-64)" $SHA
out=$($R get $U/cd --dir $W --quiet); ck "content-disposition name (path traversal stripped)" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["path"].split("/")[-1])')" named.bin
ck "cd file in dir" "$([ -f $W/named.bin ] && echo yes)" yes
# resume validated by ETag: same etag resumes, changed etag restarts
head -c 1048576 $W/f.bin > $W/e1.bin.part; printf 'v2 3000000 1048576 "v1"\n0\n' > $W/e1.bin.rafale
out=$($R get "$U/ver?v=1" --out $W/e1.bin -x 2 --segment-size 1m --sha256 $SHA --quiet); ck "etag same -> resumed" "$(echo "$out" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["resumed_from"])')" 1048576
head -c 1048576 $W/f.bin > $W/e2.bin.part; printf 'v2 3000000 1048576 "v1"\n0\n' > $W/e2.bin.rafale
out=$($R get "$U/ver?v=2" --out $W/e2.bin -x 2 --segment-size 1m --sha256 $SHA2 --quiet); ck "etag changed -> restarted, new bytes verified" "$(echo "$out" | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"];print(d["resumed_from"],d["verified"])')" "0 True"

# ---- M4: limits ----
t0=$(date +%s%N); $R get $U/f.bin --out $W/lim.bin -x 3 --segment-size 1m --limit 3m --sha256 $SHA --quiet >/dev/null 2>&1; rc=$?; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
ck "limited exit" $rc 0
ck "limit slows segmented (>=700ms, <5000ms)" "$([ $ms -ge 700 ] && [ $ms -lt 5000 ] && echo yes || echo "no:$ms")" yes
t0=$(date +%s%N); $R get $U/f.bin --out $W/lim1.bin -x 1 --limit 3m --quiet >/dev/null 2>&1; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
ck "limit slows single stream (>=700ms, <5000ms)" "$([ $ms -ge 700 ] && [ $ms -lt 5000 ] && echo yes || echo "no:$ms")" yes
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
