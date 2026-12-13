---
estimation: 5
status: Done
scheduled: 2026-12-07
source: owner chat 2026-12-12 (session anchor, job #1079); follows T20261212-144625 (per-session isolation, merged 7.8.0)
related: T20261212-144625, T20261212-295745, T20261212-831210, T20261212-295227, T20261212-481207, T20261211-135660
description: A session's anchor is the name it is given at start, not its cwd; it keys the session folder, ledger, HUD and bus address and stays fixed across /repo switch
claimed_by:
claimed_role:
---

# T20261212-346166: Session anchor: a chosen name keys the session folder, ledger, HUD and bus address

> `<skills-root>` here means the plugin root; paths are repo-relative. Design only: nothing is implemented by this task's design PR. The sub-tasks are proposed below and not yet filed.

## TLDR

- **Type**: feature (design v3 of per-session identity; builds on the merged 7.8.0 isolation)
- **Problem**: the session folder key (`label`) is guessed from the cwd repo at register time, so a session started from a non-repo folder, from a repo that is not "its" repo, or one that later runs `/repo switch`, has no stable identity; the bus address and the ccxp-agent link inherit that.
- **Solution**: the owner names the session (`CCXP_ANCHOR=<name> ccx` or `/session anchor <name>`); the anchor keys `ccxp-sessions/<anchor>/`, ledger, HUD and bus address `<profile>/<anchor>`, is unique per profile on a machine (one live session per anchor; the same name may exist in two profiles, the bus address carries the profile), and never changes when the active repo does. A hub anchor covers its `## Members` repos; a free name covers non-repo work.
- **Status**: Design, waiting for the owner's design review.

## Owner's words (verbatim)

> "we need a way to connect the ccxp-agent with cc session, and keep the /bus to communicate between different cc sessions from different cc accounts, and we also need to distinguish multiple cc sessions under the same cc profiles. and even though I can start cc from any repo, or any other non-repo folder, I need a way to identify the anchor of the session, since this session can switch repo during it session."

Decision (d85 record; owner chat 2026-12-12): reachy-mini is its own anchor, not a member of the pointer hub:

> "since we start the "ccx" from reachy-mini directory, hence it has its own anchor."

Earlier /migrate answers kept here (d98 included): ccxp-skills rows go to `ccxp-skills`; Synx-Data-Labs rows are skipped ("at this moment, only the repos under synx org (i.e. ~/workspace/synx-data-labs/) belongs to cc work session. Everything else (including xinzweb) belongs to cc home session."); personal and Mac rows go to `pointer`; the n185 reachy row goes to `reachy-mini`; the k3 row is skipped.

## Problem

- The slot key is a guess from the start cwd, fixed once at register:
  - `session_register_locked` takes `repo="$(session_repo "$cwd")"; name="${repo##*/}"` and uses `name` (plus `-2`, `-3` on a live clash) as the label (`_session/session.sh:177-199`).
  - `session_repo` returns the git `owner/name` of the cwd, else the toplevel basename, else the folder basename (`_session/session.sh:80-91`): a home folder session is labelled `home` or the username, never "home-admin".
- The active repo can move without the session changing:
  - `/repo switch` only writes a pointer file (`_repos/active.sh:41-55`, state file `ccxp-active-repo`); the label stays the start repo's name, so a session labelled `pointer` that works in `lsc-pa` looks like a `pointer` session while its Next list, claims and PRs are about `lsc-pa`.
- Three consumers need one stable name and have none:
  - the ccxp-agent dispatcher passes the slot to jobs only because the registry resolved one (7.8.0, T20261212-295745);
  - the bus address `<profile>/<label>` (`_bus/bus.sh:312-335`, T20261212-831210) changes when the guess changes (`ccxp-skills` vs `ccxp-skills-2`);
  - a second session in the same folder gets a silent `-2`, which the owner cannot predict or address.
- Impact: the owner cannot say "this session is the pointer session" and trust the HUD, the ledger folder or a bus note to follow that name.

## Context

- **Built on (merged, 7.8.0)**: per-session isolation, design T20261212-144625 (PR #314): `ccxp-sessions/<label>/` holds ledger, context, prompts and HUD state; the flag `.isolation` turns it on; the migration unit `migrate/migrations/7.8.0-session-isolation.sh` wraps `session.sh migrate-isolation` (`_session/migrate-isolation.sh`). Follow-ups: job prompts and launch (T20261212-295745), bus on slots (T20261212-831210).
- **Reused as is**:
  - the registry record already carries `label` and `slot` (`_session/session.sh:201-205`), with `CCXP_SESSION` as the first resolver input (`_session/session.sh:263`);
  - hubs are `dev/HUB.md` with a `## Members` list (`repo-conventions/SKILL.md:56`, parser in `todo/scripts/todo-hub.sh:19`);
  - HUD chip and `others` come from the registry (`hud/scripts/hud-lib.sh:507-512`), the bus slug from the label (`_bus/bus.sh:52-57`, 32 chars, `a-z0-9-`).
- **The `ccx` launcher (verified, owner chat 2026-12-12: "ccx launcher is under ~/.local/bin/ directory")**: `~/.local/bin/ccx`, a bash script, owner-managed and outside this repo (the repo cannot edit it). Read-only inspection shows:
  - it only picks the account: `CLAUDE_CONFIG_DIR` from the folder's `.envrc` chain via direnv in a rebuilt environment, never an inherited value (`ccx:7-9`, `ccx:201-244`); it is "installed by `.claude/skills/setup-ccx` in the pointer repo" (`ccx:10`);
  - it has no session naming, no tmux and no anchor concept; every argument goes straight to claude: `exec "$real" --dangerously-skip-permissions "$@"` (`ccx:294`), after `export CLAUDE_CONFIG_DIR="$CCX_DIR"` (`ccx:292`);
  - only direnv gets a cleaned environment (allowlist, `ccx:19`, `ccx:35-42`); the final `exec` inherits the caller's environment, and the refused-variable list (`ccx:21`) does not include `CCXP_*`, so `CCXP_ANCHOR=<name> ccx` reaches claude with no change to `ccx`;
  - consequence: `ccx <name>` today passes `<name>` to claude as its first positional argument (the initial prompt), so a bare positional anchor must not be used until the owner changes `ccx`.
- **Still unverified (sub-task 1 spike)**: whether a SessionStart hook can export an env var to the session (the `CLAUDE_ENV_FILE` mechanism; no use of it exists in this repo's hooks, checked by grep).
- **Related, kept as is**: `--resume` and `/clear` change the session id but not the process; the registry keeps `aliases` for that (`_session/session.sh:200-203`).

## Solution

### 1. The anchor

- **Anchor = the session's chosen name, not its cwd.** Set once per live session:
  - at start: `CCXP_ANCHOR=<anchor> ccx` (works today with the unmodified launcher, see Context); a short form `ccx --anchor <name>` is an optional owner edit of `~/.local/bin/ccx` that turns an explicit `--anchor <name>` flag into `CCXP_ANCHOR` before `ccx:294` (a documented snippet, section 9);
  - inside: `/session anchor <name>` renames or sets it for a session started without one (a rename moves the folder only when no other process holds it; see section 5).
- **Default when none is given** (the owner did not object to a guessed default; asking is the rejected alternative):
  1. the start folder is a hub (it has `dev/HUB.md`): the hub's name (`pointer`);
  2. else the start folder's repo name (`reachy-mini`, `ccxp-skills`);
  3. else the start folder's basename (`home-admin`, the folder name, not a username).
  - A member repo started directly is its own anchor (owner decision for reachy-mini): hub membership never renames a session, it only routes rows (section 2).
- **The anchor never changes with `/repo switch`.** The pointer only sets the active repo; the registry record gets a separate `active_repo` field so the HUD can show it.
- **Name rules**: letters, digits, `.`, `_`, `-`, at most 40 characters, not hidden; the folder name is `session_slot_name(anchor)` (`_session/session.sh:95-112`); the bus slug is its `bus_slugify` form. Two anchors that slugify alike are one anchor to the bus, so registration rejects the second (same check as the slot-name clash at `_session/session.sh:190-197`).

### 2. Kinds and routing

| Kind | Example | Covers |
|---|---|---|
| hub | `pointer` | its own repo and every repo under `## Members` of its `dev/HUB.md` |
| repo | `ccxp-skills`, `reachy-mini` | that repo only |
| free name | `home-admin` | non-repo work (admin, travel, a folder with no repo) |

- **Row routing** (new rows, the migration, `ledger.sh move --to-ledger` suggestions): a row naming repo R goes to the live or known anchor named R when one exists; else to the hub anchor whose `## Members` lists R; else it stays in the current anchor. An exact anchor name beats membership, which is how `reachy-mini` stays out of `pointer` even if a hub lists it.
- **Membership source**: the hub's `dev/HUB.md` read from the registry-known clone (`todo/scripts/todo-hub.sh` parser; read only, no fetch). A missing or unreadable HUB.md means "no members", never an error.

### 3. Folder, ledger, HUD

- `$CLAUDE_CONFIG_DIR/ccxp-sessions/<anchor>/` is today's slot (`_session/session.sh:207-208`), chosen instead of guessed; layout, per-session counters and the profile-wide split stay exactly as in T20261212-144625 sections 1 and 4. Never a hardcoded profile path (d82).
- A restart with the same anchor lands in the same folder and finds its rows, which is what the guess only did by luck.

### 4. SessionStart hook and agent hand-off

- The SessionStart hook (`hooks/hooks.json`, `startup|resume` register entry) reads the anchor in this order: `CCXP_ANCHOR` env from the launcher, else the registry record of this session id or alias (so `--resume` and `/clear` re-bind), else the default of section 1.
- It then sets `CCXP_SESSION=<anchor>` for the session (via the hook's env-file channel, to be verified; fallback if it cannot: `session.sh` resolves the slot from the registry by session id and pid, as it does today) and creates the folder; every `ledger.sh`/`session.sh` call already resolves `CCXP_SESSION` first (`_session/session.sh:263`).
- The ccxp-agent persona passes `CCXP_SESSION` and the ledger path to every job as 7.8.0 does (T20261212-295745); nothing about that contract changes, only the value is now the anchor.

### 5. One live session per anchor

- A second session asking for a held anchor is refused at register (a SessionStart hook cannot abort a session, and the unmodified `ccx` has already exec'd claude, so "refused" means: the hook binds no anchor, injects a loud warning with the list of free anchors and `CCXP_ANCHOR=<free anchor> ccx`, and the session runs unanchored until `/session anchor <free name>`; only a launcher change could exit non-zero) with the list of free anchors (known folders with no live pid) and the hint `CCXP_ANCHOR=<free anchor> ccx`; there is no silent `-2`.
  - "Held" = a live pid with matching start time, the existing liveness test (`session_live`, `_session/session.sh:51`).
  - Unattended starts (cron, `claude --bg`) that name no anchor and hit a held default get the same refusal; the hook records the refusal in the registry log and the HUD chip shows `unanchored`.
- Child processes (a nested `claude -p` or `claude --bg`) inherit `CCXP_ANCHOR`/`CCXP_SESSION`: a child whose parent pid is the holder is treated as the same session, never refused.
- A rename (`/session anchor`) is allowed only to a free anchor and moves the folder with the ledger lock held; the old name is kept in the record's `aliases`.

### 6. Bus address

- Address = `<profile>/<anchor>` (`home/ccxp-skills`, `work/synxdb-team`), built from the registry exactly as today (`_bus/bus.sh:253`, `_bus/bus.sh:312-335`); only the source of the label changes.
- Anchors are unique per machine because the profile name is unique and one anchor is live once per profile; a note reaches exactly one session or is rejected (unknown anchor), or queued for a known dead one (T20261212-831210 rules unchanged).

### 7. HUD chip

- The chip shows the anchor, plus the active repo when it differs: `pointer · lsc-pa` (anchor `pointer`, active repo `lsc-pa`); equal or no switch shows the anchor alone.
- Data comes from the record's `anchor` and `active_repo` (section 1); the chip stays a registry file read, no process spawn (`hud/scripts/hud-lib.sh:428-433`).

### 8. /migrate

- The 7.8.0 classifier (`_session/migrate-isolation.sh:133-160`) sorts legacy rows by anchor and hub membership instead of by guessed repo: evidence names a repo, the repo maps to an anchor by section 2.
- Owner answers to bake in as defaults of the unit's review file, still confirmed by the owner:
  - ccxp-skills rows to `ccxp-skills`; personal and Mac rows to `pointer`; n185 reachy to `reachy-mini`;
  - Synx-Data-Labs rows and k3: `skip`, per d98.
- The rework includes the bug T20261212-481207 (rows starting `xinzweb/ccxp-skills` stay unplaced): fix and bats case land with it.

### 9. Launcher and shipping

- The anchor reaches the session from the ccxp side, so no change to `~/.local/bin/ccx` is required:
  - primary: the env var `CCXP_ANCHOR`, set by the caller (`CCXP_ANCHOR=pointer ccx`, a shell alias or a shell-profile export). A `.envrc` line does not reach claude through `ccx`: direnv runs only inside a captured, cleaned call and only `CLAUDE_CONFIG_DIR` is carried back (`ccx:219-243`), so that option is rejected;
  - inside a running session: `/session anchor <name>` (section 1);
  - fallback: the default of section 1, so a plain `ccx` keeps working.
- Documented snippet (this repo ships the text in `session` docs; the owner decides whether to apply it): in `ccx-main`, before `exec` (`ccx:294`), read an explicit `--anchor <name>` flag (never a bare first argument, which would swallow a real initial prompt or a subcommand such as `ccx mcp list`), export it as `CCXP_ANCHOR` and drop it from the arguments. Edit to `~/.local/bin/ccx` is an owner step, or a sub-task that edits only with the owner's explicit OK; the file is installed by `setup-ccx` in the pointer repo, so a lasting change belongs in that skill, not in a hand edit.
- Ships in two parts: this repo (hook, registry, `/session anchor`, bus, HUD, `/migrate`) needs nothing from `ccx`; the optional `ccx --anchor <name>` short form is the owner step (sub-task 6).

### Alternatives considered and rejected

- **Edit `~/.local/bin/ccx` from this repo**: rejected; the file is owner-managed outside the repo and installed by another repo's skill. The env var needs no edit.
- **Bare positional `ccx <anchor>` with the current launcher**: rejected; `ccx:294` forwards it to claude as the initial prompt.
- **Ask the owner for the anchor on every start**: rejected; the owner accepted a guessed default, and a prompt blocks unattended and cron starts.
- **Keep the guessed label, add a nickname**: rejected; two names for one session (folder, bus, chip) is the confusion we are removing.
- **Key by active repo (follow `/repo switch`)**: rejected; the ledger folder would move mid-session and the bus address would change under a sender.
- **Silent `-2` for a second session on one anchor**: rejected by the owner (decision 5); an address must name one session, so refuse and list free anchors.
- **Make every member repo fold into its hub by default**: rejected by the owner for reachy-mini; membership only routes rows, an exact anchor name wins.

## Test plan

- [ ] Unit (bats, scratch `CCXP_PROFILE_DIR` / `CCXP_SESSIONS_DIR`, never the real profile): default anchor for a hub folder, repo folder, non-repo folder; `CCXP_ANCHOR` override; invalid names rejected.
- [ ] Held anchor: second register is refused with the free list; a dead holder's anchor is takeable; `--resume` and `/clear` (new session id, same pid) keep the anchor.
- [ ] `/repo switch` changes `active_repo` only; the anchor, folder and bus address are byte-identical before and after.
- [ ] Routing: member-repo row goes to the hub anchor; exact anchor name (`reachy-mini`) wins over membership; missing HUB.md gives no members.
- [ ] Bus: `<profile>/<anchor>` delivers to one session; unknown anchor rejected, nothing written; two anchors that slugify alike are refused.
- [ ] HUD: chip text `pointer · lsc-pa` and `pointer`; no extra process spawn.
- [ ] /migrate on a fixture ledger: anchor placement, `skip` rows, the `xinzweb/ccxp-skills` row places to `ccxp-skills`; rollback unchanged.
- [ ] Post-merge, owner: start `CCXP_ANCHOR=reachy-mini ccx` and a pointer session on the live profile and check chip, folder and `/bus` address.

## Done criteria

- Test file names below are the planned (new) files unless a file of that name already exists; the sub-tasks create them.

- [ ] Default and explicit anchors resolve as in section 1 (test `tests/session_anchor.bats`, sub-task 1).
- [ ] A held anchor is refused with the free list (test `tests/session_anchor.bats` register refusal, sub-task 1).
- [ ] The anchor survives `/repo switch`, `--resume` and `/clear` (test `tests/session_anchor.bats` and `tests/repo_active.bats` cases, sub-tasks 1 and 3).
- [ ] Bus address and chip use the anchor (test `tests/bus.bats` address case and a HUD chip test, sub-tasks 3 and 4).
- [ ] Migration sorts by anchor and hub membership, and T20261212-481207 is closed with it (test `tests/migrate_isolation.bats` anchor fixture, sub-task 5).
- [ ] Owner confirmed this design in the PR review (external, review on this design PR; unchecked until the owner answers).

## Root cause

- The slot label was introduced in 7.7.0/7.8.0 as a convenience: guessed once from the cwd at register (`_session/session.sh:177-199`) with a numeric suffix on clash. It was a deliberate shortcut to ship isolation (T20261212-144625 Q4, "folder name is like the hub repo name"), not a model of what a session is; the identity question (cwd versus chosen name) was never decided, so repo switching and non-repo folders were never covered.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_session/session.sh` | 80-91, 95-112, 177-208, 263 | repo guess, folder name, label allocation and slot creation, `CCXP_SESSION` lookup |
| `_repos/active.sh` | 41-55 | `/repo switch` pointer (sets the active repo only) |
| `_bus/bus.sh` | 52-57, 312-335 | slug from label, address and live-address listing |
| `hud/scripts/hud-lib.sh` | 428-433, 507-512 | slot lookup by session id, registry session object for the chip |
| `todo/scripts/todo-hub.sh` | 19 | `## Members` parser to reuse |
| `_session/migrate-isolation.sh` | 96-125, 133-160 | evidence and classifier to rework |
| `migrate/migrations/7.8.0-session-isolation.sh` | 1-90 | unit contract the rework keeps |
| `hooks/hooks.json` | SessionStart | register hook that will read the anchor |

## Closed (2026-12-12)

- Shipped through the sub-tasks, all merged: registry anchors and the env spike (T20261212-574891, PR #363), SessionStart hook binding (T20261212-235846, PR #368), `/repo switch` `active_repo` and the HUD chip (T20261212-121402, PR #370), bus address from the anchor (T20261212-190407, PR #371), /migrate rework by anchor and hub membership (T20261212-344514, PR #373), plus the classifier bug T20261212-481207 (PR #367).
- Spike answer: SessionStart can export env through `CLAUDE_ENV_FILE` (Bash tool commands only); `CCXP_ANCHOR=<name> ccx` reaches claude unchanged.
- Not done, owner steps: the optional `ccx --anchor <name>` short form in `~/.local/bin/ccx` (sub-task 6, via `setup-ccx` in the pointer repo; never edited here); the post-merge check on the live profile (start `CCXP_ANCHOR=reachy-mini ccx` and a pointer session, check chip, folder and `/bus` address); `/migrate apply` on the real ledger.
- The dispatcher persona was not edited.
- Follow-ups: none filed.

## Skills invoked

- `/task new` (manual per `task/verbs/new.md`), `design-score`, `repo-conventions` lint.

## Proposed sub-tasks (not filed yet)

| # | Task | Est | Depends on |
|---|---|---|---|
| 1 | Anchor in the registry: `anchor` and `active_repo` fields, default rules, `CCXP_ANCHOR`, name rules, one-live-per-anchor refusal with the free list, `/session anchor` (rename), spike: env export from SessionStart; the `CCXP_ANCHOR` env path through the real `ccx` | 3 | none |
| 2 | SessionStart hook binds the anchor (resume and `/clear`), sets `CCXP_SESSION`, folder creation; agent hand-off values | 2 | 1 |
| 3 | `/repo switch` writes `active_repo`; HUD chip `anchor · repo` | 1 | 1 |
| 4 | Bus address from the anchor, slug-clash refusal; T20261211-135660 stays as the base | 1 | 1 |
| 5 | /migrate rework by anchor and hub membership, owner-answer defaults, includes T20261212-481207 | 2 | 1 |
| 6 | Owner step, optional: add the `ccx --anchor <name>` short form to `~/.local/bin/ccx` (via `setup-ccx` in the pointer repo); edits only with the owner's explicit OK | 1 | 1 |

- Rough total: 9 points (+1 for the optional owner step). The persona (`agent-pairing/assets/ccxp-agent.md`) is not edited by any of these; if the hand-off needs a persona change it becomes its own owner-approved task.

## Appendix: open points for the design review

- **Rename while live** (section 5): allowed to a free anchor only; confirm this is wanted or restrict to "set once".
- **Where the hub is found for a start folder that is a member** is not needed for naming (owner decision), only for routing; confirm the hub-clone lookup source (registry versus the autopilot `hub` key).
