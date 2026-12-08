# rafale

aria2 for agents: an agent-first, CLI-first download manager in MFL (machin).
One JSON object on stdout, progress on stderr, semantic exit codes, resumable and verified.

```sh
./build.sh
./rafale get https://example.com/f.iso --sha256 <hex> --dir ./dl
./rafale guide        # the manual; help-json is the command catalog
```

See `docs/VISION.md`, `docs/NORTH-STAR.md`, `docs/ROADMAP.md` (M0-M10). Contract: https://cli-specs.intrane.fr
