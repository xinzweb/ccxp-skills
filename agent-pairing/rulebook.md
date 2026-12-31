# Customer rule book (optional)

A team can point the plugin at a rule book file it owns, so the ccxp-agent persona and the hooks follow it. Generic users set nothing and see no change.

## The config key

- **Default**: unset. Nothing reads, creates or reports a rule book.
- **Where**: one of these, first match wins:
  - env `CCXP_RULEBOOK_FILE` (also what the tests use)
  - `{"path": "<file>"}` in `<profile>/ccxp-rulebook.json` (profile dir per `_session/profile-dir.sh`)
- **Value**: a file path, absolute, `~/...`, or relative. A relative path resolves against `CCXP_RULEBOOK_BASE`, else the git top level of the current directory, else the current directory.
- **Reader**: `scripts/rulebook-path.sh` prints the resolved path, or nothing when unset, empty or the JSON is unreadable. It always exits 0 and never touches the file.

## Slices (umbrella T20261112-143063)

- Config key and reader: this page (T20261211-414345).
- Generic renderer from `ccxp-decisions.json` (`decisions.md` format): `scripts/render-rulebook.sh` (T20261211-106390), see below.
- Pending-export marker and hook: `scripts/rulebook-pending.sh`, `hooks/rulebook-hook.sh` (T20261211-419206), see below.
- Persona dispatch rule: `assets/ccxp-agent.md`, "Decisions log" (T20261211-412627), see below.

## The renderer

- `scripts/render-rulebook.sh [--decisions <file>] [--config <file>] [--scope <s>] [--out <file>]` writes the rule book as markdown, to stdout or atomically to `--out`. It needs `jq`; beside the decisions log it notes a checksum of each `--out` it writes. An `--out` file that is not what was last written there is copied to `*.bak-<time>` first, and the copy is named.
- **Input**: `--decisions`, else `CCXP_DECISIONS_FILE`, else `<profile>/ccxp-decisions.json`. A missing file, invalid JSON or a `schema` newer than 1 exits non-zero and writes nothing.
- **Which entries**: all active ones (not `superseded` or `retired`; an unknown status reads as active, like the writer); `--scope` keeps exact scope matches. The archive is never read.
- **Tier code**: a leading `[CODE]` in the decision text (`[A-Za-z0-9._-]+`), for example `[T1] Never push to main`. The marker is dropped from the rendered line. The log has no tier field and its writer drops unknown keys, so the prefix is the convention; an entry without one is untiered.
- **Config** (optional JSON): `{"title", "intro", "untiered_title", "tiers": [{"code", "title", "description"}]}`.
  - The order of `tiers` is the section order. A configured tier with no active decision is left out.
  - With a config only configured codes are tiers; any other prefix stays in the text and the entry lands in the untiered section (default title `Other`), last.
  - Without a config every code found is a tier, sorted in byte order (case-sensitive, so `T10` sorts before `T2`; list codes in a config for another order).
- **Output**: entries sorted by ref number, `- **d3**: text`, with nested `Scope:` (not `global`), `Quote:` and `Enforced by:` bullets when set. No dates or counters: the same input gives byte-identical output. No decisions left means the title line only.

## The pending-export marker

- **Set**: `ledger.sh decision add|supersede|retire`, and `enforce`, write `<decisions log>.rulebook-pending` (beside `ccxp-decisions.json`), only when the config key is set. Key unset: no file, no output.
- **Surfaced**: `hooks/rulebook-hook.sh` runs at session start (`startup|resume`) and on each reply. It adds one context note per marker change telling the agent to dispatch one export job; later replies stay silent until the log changes again (a `.surfaced` stamp tracks this; with the session registry it is one stamp per session id, `.surfaced.<session id>`, so one session's note does not hide it from the others).
- **Cleared**: `scripts/rulebook-pending.sh export` renders the rule book to the configured path and removes the marker; a failed render keeps it. `clear` removes it by hand; `status` prints `pending` when set.
- **Safe**: hooks exit 0 and stay silent on any failure (no `jq`, bad input, unwritable dir).

## The persona rule

- When the hook note `Rule book export pending` appears, the ccxp-agent persona dispatches ONE background job that runs `scripts/rulebook-pending.sh export`, then tells the owner. The export clears the marker, so the note does not repeat until the log changes again.
- Key unset: the hook is silent, the note never appears, and the persona behaves as before.

Tests: `bats tests/rulebook_pending.bats`, `bats tests/agent_pairing.bats` (persona rule), `bats tests/rulebook_path.bats tests/render_rulebook.bats` (synthetic fixtures `tests/fixtures/rulebook-decisions.json`, `rulebook-tiers.json`).
