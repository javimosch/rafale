# Loopback fixture: Range-aware file server with fault modes (no network needed).
#   /f.bin full file | /redir -> /f.bin | /cut sends half then closes | 404 elsewhere
import http.server, sys, os
DATA = bytes((i * 7 + 3) % 256 for i in range(3_000_000))
DATA2 = DATA[::-1]
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n)
        open(os.environ.get("POST_LOG", "/dev/null"), "ab").write(body + b"\n")
        self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"ok")
    def do_CONNECT(self):
        open(os.environ.get("CONNECT_LOG", "/dev/null"), "a").write("connect:" + self.path + "\n")
        self.send_response(403); self.send_header("Content-Length", "0"); self.end_headers()
    def do_GET(self):
        if self.path.startswith("http://"):  # proxy absolute-form
            self.path = "/" + self.path.split("/", 3)[3]
            open(os.environ.get("CONNECT_LOG", "/dev/null"), "a").write("proxied:" + self.path + "\n")
        if self.path == "/loop":
            self.send_response(302); self.send_header("Location", "/loop"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if self.path == "/hang":
            import time; time.sleep(8); return
        if self.path == "/norange":
            self.send_response(200); self.send_header("Content-Length", str(len(DATA))); self.end_headers(); self.wfile.write(DATA); self.close_connection = True; return
        if self.path == "/liar":
            rng = self.headers.get("Range")
            if rng:
                a = int(rng.split("=")[1].split("-")[0]); b = int(rng.split("-")[1])
                body = DATA[a:b + 1 + 4096]   # more bytes than asked, claims the asked length
                self.send_response(206); self.send_header("Content-Range", "bytes %d-%d/%d" % (a, b, len(DATA)))
                self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body); self.close_connection = True; return
        if self.path == "/xredir":
            self.send_response(302); self.send_header("Location", "http://localhost:%d/auth" % self.server.server_port); self.send_header("Content-Length", "0"); self.end_headers(); return
        if self.path == "/basic":
            ok = self.headers.get("Authorization") == "Basic dTpw"
            self.send_response(200 if ok else 401); body = b"basic-ok" if ok else b""
            self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body); return
        if self.path == "/auth":
            ok = (self.headers.get("Authorization") == "Bearer s3cr3t" and self.headers.get("Cookie") == "sid=abc" and self.headers.get("X-Test") == "1")
            self.send_response(200 if ok else 401); body = b"secret-data" if ok else b""
            self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body); return
        if self.path == "/redir":
            self.send_response(302); self.send_header("Location", "/f.bin"); self.send_header("Content-Length", "0"); self.end_headers(); return
        base = self.path.split("?")[0]
        if base == "/ver" or base == "/cd":
            D = DATA2 if self.path.endswith("v=2") else DATA
            rng = self.headers.get("Range"); start = 0; end = len(D)
            if rng:
                a, b = rng.split("=")[1].split("-"); start = int(a); end = min(int(b) + 1, len(D)) if b else len(D)
                self.send_response(206); self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end-1, len(D)))
            else:
                self.send_response(200)
            self.send_header("ETag", '"v2"' if D is DATA2 else '"v1"')
            if base == "/cd": self.send_header("Content-Disposition", 'attachment; filename="../named.bin"')
            body = D[start:end]; self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body); self.close_connection = True; return
        if self.path not in ("/f.bin", "/cut", "/flakyseg", "/liar"):
            self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        start = 0; rng = self.headers.get("Range")
        if self.path == "/flakyseg" and rng and int(rng.split("=")[1].split("-")[0]) >= 2097152:
            self.send_response(503); self.send_header("Content-Length", "0"); self.end_headers(); return
        if rng and self.path in ("/f.bin", "/flakyseg"):
            start = int(rng.split("=")[1].split("-")[0])
            if start >= len(DATA):
                self.send_response(416); self.send_header("Content-Length", "0"); self.end_headers(); return
            e = rng.split("=")[1].split("-")[1]
            end = min(int(e) + 1, len(DATA)) if e else len(DATA)
            self.send_response(206); self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end-1, len(DATA)))
        else:
            end = len(DATA)
            self.send_response(200)
        body = DATA[start:end]
        self.send_header("Content-Length", str(len(body))); self.end_headers()
        self.wfile.write(body[: len(body)//2] if self.path == "/cut" else body)
        self.close_connection = True
if __name__ == "__main__":
    s = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H)
    s.serve_forever()
