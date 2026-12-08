<p align="center"><img src="docs/icon.svg" width="112" alt="rafale logo: a download arrow over a file cut into segments"></p>

# rafale

**aria2 for agents.** An agent-first, CLI-first download manager written in MFL ([machin](https://github.com/javimosch/machin)).
One JSON object on stdout, progress on stderr, semantic exit codes, resumable and verified. Specs: https://cli-specs.intrane.fr · Site: https://javimosch.github.io/rafale/

```sh
./build.sh                                   # needs machin + a C compiler
./rafale get https://example.com/f.iso --sha256 <hex> --dir ./dl -x 8
id=$(./rafale add https://example.com/f.iso --sha256 <hex> | jq -r .data.id)
./rafale daemon start && ./rafale wait $id   # exits 0, or the failure's code
./rafale guide                               # the manual; `help-json` is the command catalog
```

| Command | What it does |
|---|---|
| `get <src>` | download in the foreground: http(s), ftp, `.meta4`, `.torrent`, magnet |
| `add / ls / status / events / pause / resume / rm / wait` | durable task ledger (`$RAFALE_HOME/tasks/<id>.json`) |
| `run`, `daemon start\|stop\|status`, `serve` | scheduler + loopback HTTP API + aria2-compatible `/jsonrpc` |
| `install / uninstall / update / feedback / telemetry` | self-care (telemetry sends nothing without `RAFALE_TELEMETRY_URL`) |

Exit codes: `0` ok, `80` args, `85` bad value, `90` unauthorized, `92` not found, `93` checksum mismatch,
`95` conflict/busy, `100` network (retry), `105` server/timeout (retry), `110` internal.

## What it does
Segmented parallel download with Range, resume after `kill -9` (segment bitmap on disk), mirrors, ETag-validated resume,
rate limits, sha-256/sha-1/md5 verification, Metalink 4, headers/cookies/auth/netrc/proxy (credentials never leave the first
host and are redacted in all output), read-only FTP, BitTorrent through the [essaim](https://github.com/javimosch/essaim)
engine, a daemon with a REST API, and an aria2 JSON-RPC subset for AriaNg-style front ends.

## Known limits (honest list)
- **Throughput: one benchmark so far** ([docs/BENCHMARK.md](docs/BENCHMARK.md)): within ~10% of aria2c on a ~1 Gbit link at 1/4/8 connections, faster on loopback, less memory. One machine, one CDN; no slow or lossy links tested.
- md5 is accepted only to check digests others publish. No SFTP/FTPS, no HTTP/2, proxy must be plain-HTTP; no metalink v3.
- Torrents need the `essaim` binary (`--engine`, `$RAFALE_ESSAIM`, or PATH); a running torrent cannot be paused mid-flight.
- aria2 RPC: tested with AriaNg 1.3.15 over WebSocket (add, lists, detail, per-task options, pause, resume, remove, global options, save session). Still missing: push notifications, live speeds (reported as `"0"`), auto-renaming a second download of the same file name (rafale refuses it with exit 95), most aria2 options (refused by name, never silently ignored).
- Needs machin >= 0.151.0 to build (streaming `sha*_file`, `rename`, the `write_file_at` race fix).
- `update` needs `curl` and a published release; none is published yet.
- A poisoned mirror is caught only if you pass a checksum.

Tests: `./build.sh && tests/run.sh` (loopback only, no network; ~25 s). Conformance:
`cli-spec-conformance check ./rafale --specs output,guide,daemon` (34/34).
