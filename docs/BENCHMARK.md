# Benchmark: rafale vs aria2c vs curl (2026-12-08)

**Task measured:** download a file **and** verify its sha-256, end to end, wall clock.
rafale `--sha256`, aria2c `--checksum=sha-256=…`, curl followed by `sha256sum -c`.
Output to tmpfs (`/dev/shm`), so disk speed is out of the picture. Median of 3 runs
unless noted.

**Machine:** a disposable LXC container on pve2 (Intel i5-13400T, 6 cores given, 6 GB,
kernel 6.17.2-1-pve), Ubuntu 24.04, aria2 1.37.0, curl 8.5.0, rafale 0.9.1 static release
build. Container, not bare metal; destroyed after the run.

## Real link: kernel.org CDN, linux-6.12.tar.xz (141 MiB)

A single curl reached ~104 MB/s, so the link is close to saturated with one connection.

| connections | curl | rafale | aria2c | rafale vs aria2c |
|---|---|---|---|---|
| 1 | 1.56 s | 1.72 s | 1.56 s | +10% |
| 4 | – | 2.88 s | 2.77 s | +4% |
| 8 (5 runs, alternating) | – | 2.29 s | 2.54 s | −10% |

Memory (max RSS): rafale 7–9 MB, aria2c 18–21 MB, curl 15 MB.

More connections are *slower* than one here for both tools: the link is already full
and the CDN spreads parallel requests. The 3-run x8 medians were noisy (rafale 2.3–6.6 s),
which is why x8 was re-run 5 times alternating tools.

## Loopback: nginx on the same box, 1 GiB random file

Measures client CPU and memory efficiency, not the network.

| connections | curl | rafale | aria2c |
|---|---|---|---|
| 1 | 1.44–2.76 s (noisy) | 1.36 s | 1.52 s |
| 4 | – | 1.01 s | 1.80 s |
| 8 | – | 1.05 s | 1.59 s |

Memory: rafale 4 MB (x1) to 54 MB (x4/x8); aria2c 17–23 MB.

## What the benchmark found (fixed in 0.9.1)

The first loopback run of **0.9.0** was 3–6× slower than aria2c and peaked at **~5 GB RSS**
for a 1 GiB download; one run was OOM-killed. Every received chunk stayed in the
goroutine's arena until the download ended. 0.9.1 reads Content-Length bodies straight from
the socket, one `arena { }` per chunk, so memory stays flat.

## Not measured

Hetzner's speed-test server answers parallel Range requests with HTTP 429 (aria2c and rafale
alike), so it could only be used for one connection. No test over a slow, lossy or
high-latency link; no file over 1 GiB; no BitTorrent or FTP throughput.
