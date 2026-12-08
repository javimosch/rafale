# rafale — vision

**rafale is aria2 for agents.** A multi-source download manager shipped as one
static-ish native binary, written in MFL (machin), whose first user is a program,
not a person.

## The problem
aria2 is excellent at moving bytes and poor at telling a machine what happened:
a human progress bar, free-text errors, a `.aria2` control file nobody can read,
and polling an RPC for state. An agent driving it has to scrape.

## The bet
Downloading is a *durable task with a verifiable result*. rafale makes that the
interface:

- **One JSON object on stdout per invocation**, everything else on stderr
  (cli-output-spec). Exit codes are semantic and equal `error.code` in the body.
- **Tasks are records**, not processes: `queued -> active -> done | failed`,
  inspectable, resumable, greppable (a plain-text ledger, not an opaque blob).
- **Verification is the default**, not a flag: a task reports what was checked
  (`sha256`, `sha1`, piece hashes, Metalink) and what was not.
- **`wait` is a verb.** Block on a task and get its exit code; no polling loop.
- **The binary documents itself**: `guide`, `help-json` (cli-guide-spec).
- **Loopback by default**; any wider bind needs `--host` AND `--token`
  (cli-daemon-spec).

## Non-goals
- Beating aria2 on raw throughput. Parity on one link is the bar; the win is the
  contract.
- SFTP, XML-RPC, a GUI. (A JSON-RPC shim for aria2 front ends is a late milestone.)
- Telemetry that is not disclosed, non-identifying and opt-out (cli-telemetry-spec).

## Who it is for
Agents and scripts that must fetch large or many files, resume them, check them,
and report precisely what failed.
