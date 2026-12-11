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
- Generic renderer from `ccxp-decisions.json` (`decisions.md` format): T20261211-106390.
- Pending-export marker and hook: T20261211-419206.
- Persona dispatch rule: T20261211-412627.

Tests: `bats tests/rulebook_path.bats`.
