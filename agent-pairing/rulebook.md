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
- Pending-export marker and hook: T20261211-419206.
- Persona dispatch rule: T20261211-412627.

## The renderer

- `scripts/render-rulebook.sh [--decisions <file>] [--config <file>] [--scope <s>] [--out <file>]` writes the rule book as markdown, to stdout or atomically to `--out`. It only reads its inputs and needs `jq`.
- **Input**: `--decisions`, else `CCXP_DECISIONS_FILE`, else `<profile>/ccxp-decisions.json`. A missing file, invalid JSON or a `schema` newer than 1 exits non-zero and writes nothing.
- **Which entries**: all active ones (not `superseded` or `retired`; an unknown status reads as active, like the writer); `--scope` keeps exact scope matches. The archive is never read.
- **Tier code**: a leading `[CODE]` in the decision text (`[A-Za-z0-9._-]+`), for example `[T1] Never push to main`. The marker is dropped from the rendered line. The log has no tier field and its writer drops unknown keys, so the prefix is the convention; an entry without one is untiered.
- **Config** (optional JSON): `{"title", "intro", "untiered_title", "tiers": [{"code", "title", "description"}]}`.
  - The order of `tiers` is the section order. A configured tier with no active decision is left out.
  - With a config only configured codes are tiers; any other prefix stays in the text and the entry lands in the untiered section (default title `Other`), last.
  - Without a config every code found is a tier, sorted in byte order (case-sensitive, so `T10` sorts before `T2`; list codes in a config for another order).
- **Output**: entries sorted by ref number, `- **d3**: text`, with nested `Scope:` (not `global`), `Quote:` and `Enforced by:` bullets when set. No dates or counters: the same input gives byte-identical output. No decisions left means the title line only.

Tests: `bats tests/rulebook_path.bats tests/render_rulebook.bats` (synthetic fixtures `tests/fixtures/rulebook-decisions.json`, `rulebook-tiers.json`).
