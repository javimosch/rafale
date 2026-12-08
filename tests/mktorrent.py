# usage: mktorrent.py <outdir> -> writes seed/blob.bin and t.torrent (11 pieces, no network)
import hashlib, os, sys
d = sys.argv[1]; os.makedirs(d + "/seed", exist_ok=True)
data = bytes((i * 13 + 5) % 256 for i in range(700_000))
open(d + "/seed/blob.bin", "wb").write(data)
pl = 65536
pieces = b"".join(hashlib.sha1(data[i:i + pl]).digest() for i in range(0, len(data), pl))
def b(x):
    if isinstance(x, int): return b"i%de" % x
    if isinstance(x, bytes): return b"%d:" % len(x) + x
    if isinstance(x, str): return b(x.encode())
    if isinstance(x, list): return b"l" + b"".join(b(i) for i in x) + b"e"
    return b"d" + b"".join(b(k) + b(x[k]) for k in sorted(x)) + b"e"
info = {"name": "blob.bin", "length": len(data), "piece length": pl, "pieces": pieces}
open(d + "/t.torrent", "wb").write(b({"announce": "http://127.0.0.1:1/announce", "info": info}))
