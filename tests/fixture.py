# Loopback fixture: Range-aware file server with fault modes (no network needed).
#   /f.bin full file | /redir -> /f.bin | /cut sends half then closes | 404 elsewhere
import http.server, sys, os
DATA = bytes((i * 7 + 3) % 256 for i in range(3_000_000))
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path == "/redir":
            self.send_response(302); self.send_header("Location", "/f.bin"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if self.path not in ("/f.bin", "/cut", "/flakyseg"):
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
