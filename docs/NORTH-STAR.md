# rafale — north star

> An agent can hand rafale a list of sources and a checksum, walk away, and come
> back to a result it can branch on without parsing prose.

## The measures (a milestone moves one of these)
1. **Zero scraping.** Every command's stdout parses as JSON; `rafale help-json`
   describes every command; conformance (`cli-spec-conformance check ./rafale
   --specs output,guide,daemon`) passes.
2. **Never lie about integrity.** A task is `done` only after its bytes were hashed
   against something the user or the source committed to — or the result says
   `verified:false` and why.
3. **Resume is free.** Kill -9 at any moment; a rerun continues, loses at most one
   in-flight segment, and never corrupts a finished one.
4. **Throughput parity.** On one HTTP(S) link, within ~10% of aria2 and curl at
   the same connection count (measured on rbm4 only, never locally).
5. **Small and boring to install.** One binary, `rafale update` self-updates
   (cli-update-spec), `rafale guide` is the manual.

## Standing constraints
- Specs are the contract: https://cli-specs.intrane.fr (output, guide, daemon,
  update, feedback, telemetry).
- Machine-first: output tokens an agent must read stay minimal and stable.
- Gaps found in machin are filed upstream (gh issue + PR), not worked around
  silently.
