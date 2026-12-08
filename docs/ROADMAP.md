# rafale — roadmap (M0 → M10)

**Status (local, unpublished):** M0–M9 shipped as v0.1.0–v0.7.0; M10 hardening shipped as v0.8.0.
**v1.0.0 released 2026-12-08; gates all passed.** A real AriaNg 1.3.15 session against `/jsonrpc` (2026-12-08) worked end to end after adding getOption/changeOption/changeGlobalOption/saveSession and mid-transfer pause. Also done: a published release (`update` verified, v0.9.0) and
the throughput benchmark (docs/BENCHMARK.md, 2026-12-08: parity with aria2c on a ~1 Gbit link; it found and fixed a ~5 GB memory leak, v0.9.1).

A **release is cut at a breakthrough** — a milestone after which rafale can do
something it could not before. Non-breakthrough milestones land on `main` without
a tag. Versions are pre-1.0 until M10.

| M | Name | Delivers | Release |
|---|------|----------|---------|
| M0 | Foundation | repo, output contract, `guide`/`help-json`/`version`, `get <url>`: single-stream HTTP(S) download to `.part`, resume via Range, sha256 verify, atomic finish | **v0.1.0** — first verified download |
| M1 | Segments | range probe, `-x/-s` parallel segments (goroutines), per-segment retry, bitmap resume, mirrors (`--mirror`) | **v0.2.0** — parallel + resumable |
| M2 | Ledger | durable task records, `add/ls/status/pause/resume/rm/wait`, JSONL event stream | — |
| M3 | Daemon | cli-daemon-spec lifecycle, REST API on loopback+token, queue with `--max-active` | **v0.3.0** — fire and forget |
| M4 | Limits | token-bucket `--limit` (global + per task), connection caps per host, retry/backoff policy | — |
| M5 | Integrity | sha1/sha256 `--checksum`, Metalink 4, conditional GET / ETag, redirects, `Content-Disposition` | **v0.4.0** — verified multi-source |
| M6 | Torrent | `.torrent`/magnet via vendored essaim engine, shared queue and ledger | **v0.5.0** — BitTorrent |
| M7 | Auth & net | headers, cookies, netrc, proxy, basic/bearer, TLS options, FTP (read-only) | — |
| M8 | Self-care | update, feedback, telemetry (disclosed, opt-out), install/uninstall | **v0.6.0** — spec-complete |
| M9 | aria2 compat | JSON-RPC shim (HTTP + WebSocket) so AriaNg-style front ends work | **v0.7.0** — drop-in front ends |
| M10 | Hardening | conformance green, fault-injection (kill -9, truncation, lying servers), rbm4 benchmarks, docs | **v1.0.0** (gated, see above; v0.8.0 is the hardening cut) |

## Rules for every milestone
- Tests first-class: `tests/run.sh` under 30 s, no network (loopback fixtures).
- `guide` and `help-json` updated in the same change as the feature.
- Conformance run before a tag. Benchmarks only on rbm4.
- Tags and publishing are local until the owner approves pushing.
