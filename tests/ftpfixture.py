# Minimal passive FTP server (one file /pub/f.bin), enough for USER/PASS/TYPE/SIZE/PASV/REST/RETR.
import socket, socketserver, sys, threading
DATA = bytes((i * 7 + 3) % 256 for i in range(3_000_000))
class H(socketserver.StreamRequestHandler):
    def handle(self):
        w = lambda s: self.wfile.write((s + "\r\n").encode())
        w("220 fixture"); rest = 0; pasv = None
        for raw in self.rfile:
            cmd, _, arg = raw.decode().strip().partition(" ")
            c = cmd.upper()
            if c == "USER": w("331 pw")
            elif c == "PASS": w("230 ok")
            elif c == "TYPE": w("200 ok")
            elif c == "SIZE": w("213 %d" % len(DATA)) if arg == "/pub/f.bin" else w("550 nope")
            elif c == "PASV":
                pasv = socket.socket(); pasv.bind(("127.0.0.1", 0)); pasv.listen(1)
                p = pasv.getsockname()[1]; w("227 Entering Passive Mode (127,0,0,1,%d,%d)" % (p // 256, p % 256))
            elif c == "REST": rest = int(arg); w("350 ok")
            elif c == "RETR":
                if arg != "/pub/f.bin": w("550 nope"); continue
                w("150 go"); d, _ = pasv.accept(); d.sendall(DATA[rest:]); d.close(); pasv.close(); w("226 done"); rest = 0
            elif c == "QUIT": w("221 bye"); break
            else: w("502 no")
if __name__ == "__main__":
    socketserver.ThreadingTCPServer.allow_reuse_address = True
    socketserver.ThreadingTCPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
