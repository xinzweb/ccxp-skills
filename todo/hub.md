# `/todo hub` reference

One view and one ranking across the repos that share a hub repo (owner decisions d234-d237). Run `bash <skills-root>/todo/scripts/todo-hub.sh [--hub <path>] [--worktree] [--json] [--limit N]` and print its output verbatim: a deterministic read that writes nothing.

- **Shape**: a `/todo` subcommand beside `list`/`next`/`sweep`: `list` is one repo's `queue.md` order, `hub` merges many repos by another rule, and `todo-list.sh` stays golden-file stable.
- **Hub repo**: `--hub <path>`, else `TODO_QUEUE_DIR`, else the `/repo switch` pointer, else the current repo. It reads `dev/HUB.md` from that clone's `origin/<default>` (`git show`), so a clone behind origin still works; `--worktree` reads the local file instead (edit pins before pushing). Only when the hub is not a git repo or has no origin ref does it fall back to the working tree, saying so on stderr. It never fetches: it reads the last-fetched origin (the HUD's detached fetch keeps it fresh, or run `git fetch`). Format and rules in `repo-conventions/SKILL.md` ("`dev/HUB.md`").
- **Members**: found through the `_repos` registry; their tasks come from `git archive origin/<default> dev/TODO`, never the working tree, no fetch (stale `origin` shows stale data).
- **Order**: pins first in pin order, then every open task by ascending id (date leads; ties by repo name). `Done`, `Parked`, `Revisit` are left out.
- **State**: `pin`, `gated` (`Blocked by`, or a `depends_on` still open there), `claimed:<claimed_by>` (raw value, no network), else `ready`.
- **Warnings** (stderr, `warnings` in `--json`; exit stays 0): unregistered or missing member, no origin ref or no `dev/TODO` (member skipped); pin naming a non-member, a skipped member or a task not open (pin skipped). A missing `HUB.md` or malformed registry exits 2.
- `--json` prints `{hub, members, warnings, tasks}`; `--limit N` truncates the text table only.
- **Changing pins**: `/pin` (`pin/SKILL.md`, `pin/scripts/pin.sh`) edits `## Pins` in a fresh clone of the hub and opens a PR; it never writes the current repo or a member. `bash <skills-root>/todo/scripts/hub-lint.sh [--hub <path>] [--tasks]` is the warn-only lint (pins must name a `## Members` entry, no duplicates; `--tasks` adds the not-open check from the registry); a hub's CI can run it with `GITHUB_ACTIONS` annotations.
