# AGENTS.md
- Layout: `src/*.src` in dependency order listed in `sources.txt`; `build.sh` encodes + builds `./rafale`.
- Verify: `./build.sh && tests/cli.sh` (loopback fixture, <30 s), then
  `~/ai/cli-spec-conformance/cli-spec-conformance check ./rafale --specs output,guide[,daemon]`.
- Contract: cli-output-spec exit codes (93 = checksum mismatch, a rafale choice in the 90-99 band).
- machin gaps found (file upstream, do not paper over): no incremental sha256 (hash_file reads the whole
  file, shells to sha256sum above 256 MiB); no `rename` builtin (uses `mv -f`); no md5.
- Benchmarks only on rbm4. Releases are tagged locally; pushing/publishing needs the owner's OK.
- torrents run through the essaim binary (subprocess); tests/cli.sh M6 needs ~/ai/essaim/essaim or RAFALE_ESSAIM.
- Never `rm` a variable path (user rule): test dirs are fixed literals under /tmp/rafale-test-*, lock cleanup uses remove()+rmdir.
