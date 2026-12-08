# aria2-compat JSON-RPC checks against a running rafale daemon. usage: rpctest.py <rpc_port> <fixture_url> <outdir> <sha256> [token]
import base64, hashlib, json, os, socket, struct, sys, time, urllib.request
port, fx, outdir, sha = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
tok = sys.argv[5] if len(sys.argv) > 5 else ""
URL = "http://127.0.0.1:%d/jsonrpc" % port
bad = 0
def call(method, params=(), raw=False, headers=None):
    p = ([("token:" + tok)] if tok else []) + list(params)
    req = urllib.request.Request(URL, json.dumps({"jsonrpc": "2.0", "id": "q", "method": method, "params": p}).encode(), {"Content-Type": "application/json", **(headers or {})})
    r = urllib.request.urlopen(req)
    return r if raw else json.loads(r.read())
def ck(name, got, want):
    global bad
    if got == want: print("ok   rpc " + name)
    else: print("FAIL rpc %s: got %r want %r" % (name, got, want)); bad += 1
ck("getVersion", call("aria2.getVersion")["result"]["version"].startswith("rafale-"), True)
gid = call("aria2.addUri", [[fx + "/f.bin"], {"dir": outdir, "out": "rpc.bin", "split": "2", "checksum": "sha-256=" + sha, "header": ["X-Test: 1"]}])["result"]
ck("gid is 16 hex", len(gid) == 16 and all(c in "0123456789abcdef" for c in gid), True)
st = {}
for _ in range(100):
    st = call("aria2.tellStatus", [gid])["result"]
    if st["status"] in ("complete", "error"): break
    time.sleep(0.2)
ck("tellStatus complete", st["status"], "complete")
ck("lengths are strings", (st["totalLength"], st["completedLength"]), ("3000000", "3000000"))
ck("tellStatus key filter", sorted(call("aria2.tellStatus", [gid, ["gid", "status"]])["result"]), ["gid", "status"])
ck("file on disk verified", hashlib.sha256(open(outdir + "/rpc.bin", "rb").read()).hexdigest(), sha)
ck("tellStopped has it", [t["gid"] for t in call("aria2.tellStopped", [0, 10])["result"]], [gid])
ck("getGlobalStat", call("aria2.getGlobalStat")["result"]["numStopped"], "1")
ck("getFiles path", call("aria2.getFiles", [gid])["result"][0]["path"], outdir + "/rpc.bin")
ck("listMethods", "aria2.addUri" in call("system.listMethods")["result"], True)
mc = call("system.multicall", [[{"methodName": "aria2.getVersion", "params": []}, {"methodName": "aria2.getGlobalStat", "params": []}]])["result"]
ck("multicall", (len(mc), "version" in mc[0][0], "numActive" in mc[1][0]), (2, True, True))
ck("unknown method -> -32601", call("aria2.nope")["error"]["code"], -32601)
ck("bad gid -> error", "not found" in call("aria2.tellStatus", ["ffffffffffffffff"])["error"]["message"], True)
bad_add = call("aria2.addUri", [["file:///etc/passwd"]])
ck("file:// refused", "error" in bad_add, True)
opt = call("aria2.getOption", [gid])["result"]
ck("getOption", (opt["out"], opt["checksum"].startswith("sha256=")), ("rpc.bin", True))
ck("changeOption unknown key refused", "not supported" in call("aria2.changeOption", [gid, {"split": "3"}])["error"]["message"], True)
ck("changeGlobalOption", call("aria2.changeGlobalOption", [{"max-concurrent-downloads": "5", "max-overall-download-limit": "2M"}])["result"], "OK")
g = call("aria2.getGlobalOption")["result"]
ck("getGlobalOption reflects change", (g["max-concurrent-downloads"], g["max-overall-download-limit"]), ("5", "2097152"))
ck("changeGlobalOption unsupported key refused", "not supported" in call("aria2.changeGlobalOption", [{"bt-max-peers": "3"}])["error"]["message"], True)
ck("saveSession", call("aria2.saveSession")["result"], "OK")
ck("removeDownloadResult", call("aria2.removeDownloadResult", [gid])["result"], "OK")
ck("batch", [r["result"]["version"][:7] for r in call("aria2.getVersion") and json.loads(urllib.request.urlopen(urllib.request.Request(URL, json.dumps([{"jsonrpc":"2.0","id":1,"method":"aria2.getVersion","params":([("token:"+tok)] if tok else [])}]).encode())).read())], ["rafale-"])
ck("no CORS by default", call("aria2.getVersion", raw=True, headers={"Origin": "http://evil.example"}).headers.get("Access-Control-Allow-Origin"), None)
if tok:
    r = json.loads(urllib.request.urlopen(urllib.request.Request(URL, json.dumps({"jsonrpc":"2.0","id":1,"method":"aria2.getVersion","params":[]}).encode())).read())
    ck("missing token -> error", r["error"]["message"], "Unauthorized")
# websocket
s = socket.create_connection(("127.0.0.1", port)); key = base64.b64encode(os.urandom(16)).decode()
s.sendall(("GET /jsonrpc HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % key).encode())
head = b""
while b"\r\n\r\n" not in head: head += s.recv(1)
ck("ws upgrade", head.split(b"\r\n")[0], b"HTTP/1.1 101 Switching Protocols")
msg = json.dumps({"jsonrpc": "2.0", "id": 7, "method": "aria2.getVersion", "params": ([("token:" + tok)] if tok else [])}).encode()
mk = os.urandom(4); s.sendall(bytes([0x81, 0x80 | len(msg)]) + mk + bytes(b ^ mk[i % 4] for i, b in enumerate(msg)) if len(msg) < 126 else bytes([0x81, 0x80 | 126]) + struct.pack(">H", len(msg)) + mk + bytes(b ^ mk[i % 4] for i, b in enumerate(msg)))
h = s.recv(2); ln = h[1] & 0x7f
if ln == 126: ln = struct.unpack(">H", s.recv(2))[0]
data = b""
while len(data) < ln: data += s.recv(ln - len(data))
ck("ws response", json.loads(data)["result"]["version"].startswith("rafale-"), True)
sys.exit(1 if bad else 0)
