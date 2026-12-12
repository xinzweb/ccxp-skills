---
estimation: 5
status: Open
source: owner chat 2026-12-12 (session isolation redesign, job #1035); supersedes the design of T20261211-307689
related: T20261211-307689, T20261211-777743, T20261211-135660, dev/JOURNAL/2026-12-12-T20261211-307689-profile-supports-multiple-concurrent-sessions.md
---

# T20261212-144625: Per-session isolation: own folder, ledger and HUD per session (multi-session v2)

> `<skills-root>` here means the plugin root; paths are repo-relative. Design only: nothing is implemented by this task's design PR. Sub-tasks are proposed below and not yet filed.

## TLDR

- **Type**: feature (redesign; replaces the shipped 7.7.0 scoping model)
- **Problem**: two sessions on one profile (ccxp-skills and reachy-mini, both `CLAUDE_CONFIG_DIR=/Users/xlj/.claude-home`) share one ledger and HUD, filtered by `repo`; the owner wants them totally separated.
- **Solution**: each session gets its own folder under `$CLAUDE_CONFIG_DIR/ccxp-sessions/<label>/` with its own `ledger.json`/`ledger.md`, context, prompts and HUD state; only decisions, authz, terms, rate limits, persona, plugins and the job/ref counters stay profile-wide.
- **Status**: design for owner review (kept `Open`: `Design` needs a scheduled iteration); the owner rejected the single filtered ledger (quotes below).

## Owner's words (verbatim)

> "here is my scenario, in this session, I want you to focus on the ccxp-skills, and with the same profile on another session, I want you to focus on reachy-mini, and I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."

> "L589, we need a redesign."

> Earlier: "my orginal expectation is that, you will create another folder under /Users/xlj/.claude-home, for each session, and each session will have their own ledger.md file."

## Problem

- The shipped design (T20261211-307689, 7.7.0, PRs #261-#273) keeps one `ccxp-ledger.json`/`.md` with `repo`/`session` fields, filtered views and a "+N in other sessions" footer.
  - Its "Alternatives considered" rejected a separate ledger per session; the owner reverses that.
- What goes wrong with filtering, anchored in the current code:
  - Both sessions read and write the same file, so rows with an empty `repo` (unscoped) show in every session (`hud/scripts/ledger.sh:73-80`).
  - Correctness depends on a registry lookup in every call (`ledger-scope-load`, `hud/scripts/ledger.sh:344-370`); any failure means "unscoped, sees everything", i.e. leakage by default.
  - The HUD, `ccxp-ledger.md`, line counter, idle-wake stamp and context dir are still one set per profile.
- Impact: the owner cannot hand a session to a repo and trust that its HUD, Next list and jobs belong to that repo alone.

## Design

### Decision recorded (d85)

- Owner chat decision, verbatim: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another." and "L589, we need a redesign."
- Consequence: isolation is by location (a folder per session), not by a filter over shared rows. A bug in resolution must fail toward "own empty ledger", never toward "someone else's rows".

### 1. Folder layout and key

- **Root**: `$CLAUDE_CONFIG_DIR/ccxp-sessions/<label>/` (never a hardcoded profile path, d82). The existing registry records `ccxp-sessions/<session_id>.json` stay beside it; files versus directories do not clash, and `.lock` stays.
- **Key = the registry label** (repo basename; `-2`, `-3` when another live session holds it), not the session id.
  - The session id changes on `/clear` and `/resume`; the label is fixed for the life of the process (`_session/session.sh` header, label allocation).
  - After a restart the same repo gets the same label again when no live session holds it, so it lands back in the same folder and finds its ledger, running rows and Next list. That is the "survives restart" property.
  - The registry record gains `slot` (= label); the folder is the "slot". Records keep `aliases` for id changes.
- **Moves into the folder** (new writes go there):
  - `ledger.json`, `ledger.md` (and its `.bak-*`, `.lock`)
  - `context/` and `prompts/` (job briefings and detached job prompt files)
  - `idle/next-at` (idle wake), `rulebook-stamp` (surfaced stamp), `line-counter`, `ledger-starts.log`
  - HUD caches keyed by profile and session today (`hud/scripts/hud-bus.sh:19` key, ledger stats cache) become files in the folder.
  - Later: bus inbox (see Bus impact).
- **Old paths keep working**: stored paths are `${CLAUDE_CONFIG_DIR}/ccxp-context/...` literals (`hud/scripts/ledger.md:132`); existing context files are not moved, only new ones land in the folder.

### 2. Resolution: how every reader and writer finds its ledger

- One resolver, `_session/session.sh slot` (prints the slot dir) and `session.sh ledger-file`. Order, first hit wins:
  1. `CCXP_LEDGER_FILE` (already the override everywhere: `hud/scripts/ledger.sh:122`, `hud/scripts/hud-lib.sh:428`, `lessons.sh:27`, `hud-redci.sh:60`, `agent-pairing/scripts/ci-failures.sh:26`).
  2. `CCXP_SESSION` (label, id or alias) from the environment.
  3. Hook JSON `session_id`, then process ancestry to the `claude` pid (the existing `whoami` order).
  4. Legacy: `<profile>/ccxp-ledger.json`.
- **Fail-safe**: once isolation is on (flag, section 6), an unresolvable caller gets the legacy file only if no slot exists; with slots present it fails with a clear error rather than guessing. Hooks and the HUD never fail the session: they show an empty ledger.
- **`ledger.sh`**: `ledger-file` calls the resolver; every sibling file (see section 4) is resolved explicitly, because today several default to "the ledger's directory" (`ccxp-decisions.json`: `agent-pairing/decisions.md:7`, `agent-pairing/scripts/rulebook-pending.sh:19-20`; `ccxp-authz.json`, `hud/scripts/ledger.sh:75`; `ccxp-repos.json` already uses the profile dir). With a per-session ledger those must be pinned to the profile dir, or decisions would split per session.
- **HUD (statusline)**: it receives `session_id` on stdin; it reads `ccxp-sessions/<id>.json` directly (a file read, no process spawn), takes `slot`, and renders that slot's ledger. Cache files carry the slot in their name. No `+N other sessions` footer.
- **Hooks** (`hooks/hooks.json`): `session.sh touch` already runs per prompt; the same call creates the slot folder at register time. Idle-wake and rule-book hooks resolve their own slot via the same resolver.
- **Persona (`agent-pairing/assets/ccxp-agent.md`, NOT changed by this PR)**: the `L=...` line locates the script only (unchanged); the ledger is found by `ledger.sh` itself via the resolver, so the persona's `bash "$L" reply` works as is. The `Ledger:` footer line becomes `bash "$L" file --md` (new, prints the absolute path of this session's `ledger.md`) instead of the hardcoded `echo "${CCXP_LEDGER_FILE:-...}"` at line 207. That persona edit ships in its own owner-approved sub-task.
- **Agent jobs inherit nothing**: the dispatcher already writes the two-line `start`/`finish` text into every job prompt (persona line 151). Resolve the ledger path once in the dispatcher session and put it in the prompt: `CCXP_LEDGER_FILE=<abs path> bash "$L" start <n> ...` and the same on `finish`. An absolute path is exact and needs no registry in the job. A job that spawns nested jobs repeats it.
- **Detached `claude --bg` jobs**: `agent-pairing/scripts/job-launch.sh --env NAME` already forwards named variables; the launcher always forwards `CCXP_SESSION` and `CCXP_LEDGER_FILE` (value from the launching session). Detached jobs run in a non-git cwd by design (`agent-pairing/bg-jobs.md:60`), so env is the only reliable channel.
- **Context files**: a job's context file goes under the dispatching session's `context/`; the path is passed in the prompt as today (absolute, stored with the `${CLAUDE_CONFIG_DIR}` marker).

### 3. HUD

- Each session shows only its slot's running jobs, Next, Parked and threads; the `ccxp-ledger.md` it links is its own.
- No cross-session footer by default. Optional explicit peek: `ledger.sh sessions` (one line per slot: label, live or not, running and Next counts) for the owner who asks; see open questions.
- Profile-wide HUD cells stay as they are (rate limits, CI, version, nightly): they describe the profile or the repo, not a session.

### 4. Profile-wide versus per session

| Stays profile-wide (`$CLAUDE_CONFIG_DIR`) | Per session (`ccxp-sessions/<label>/`) |
|---|---|
| Decisions (`ccxp-decisions.json/.md`), authz, terms (`wtf.json`) | `ledger.json`, `ledger.md`, threads (they live in the ledger) |
| Rate limits, persona file, plugins, settings | `context/`, `prompts/` (new files) |
| Repo registry (`ccxp-repos.json`), routines, rituals markers | Idle-wake `next-at`, rule-book surfaced stamp |
| Alerts watch (`ccxp-alerts/last-check`, one duty owner) | Line counter, start log (`stats` become per session) |
| Session registry `ccxp-sessions/<id>.json`, counters file | HUD caches that embed a session or the ledger |

- **Counters: global.** One `ccxp-counters.json` (job, `n`, `s`, `k`, decision numbers), read-modify-write under `ccxp-counters.lock`, replacing the per-ledger counters.
  - Why: job numbers appear as `#<n>` in Agent descriptions and in `r<job>` context file names; refs appear in context file names `n<k>-r<job>-t<id>-<slug>.md` (`hud/scripts/ledger.md:60`). With per-session counters `n12` or `r1230` would name different things in two folders, and any file or message that crosses sessions (bus notes, the owner's chat) becomes ambiguous. Gaps in a session's own numbering are harmless.
  - `ledger.sh job next` and `ref next` keep their locking (the 7.7.0 lock stays), now on the counters file; the ledger write stays under the slot's own lock for parallel jobs within one session.
- Decisions stay global (d98, d82 respected): a decision recorded in either session is visible in both; `repo:<name>` decisions keep showing only where they apply.

### 5. What happens to the shipped 7.7.0 pieces

- **Filtered views** (`--repo`, `--mine`, `--all`, footer, `thread default` in scope): remove once isolation is on; with one ledger per session there is nothing to filter. `--all`/`CCXP_LEDGER_ALL` become a no-op alias for one release, then are deleted.
- **Reconcile session filter**: simplify. `reconcile` touches only the resolved ledger, so another session's rows are unreachable by construction. Rows still `running` in a slot whose session is dead are reported to the next session that registers into that slot (same label), which is the restart case; no cross-session ownership logic.
- **`scope-migrate`** (T20261211-777743, already applied to the live ledger): keep for one release as the input of the migration (it set `repo` per row); then remove. The `session`/`session_label` stamping stops; `repo` stays readable. Schema 5 files still load.
- **`job next` lock**: keep, retargeted to the global counters file (section 4).
- **Session registry** (`_session/session.sh`, hooks): keep and extend with `slot`, `slot`/`ledger-file` commands, folder creation.

### 6. Migration, backup, rollback

- Today's single ledger (`/Users/xlj/.claude-home/ccxp-ledger.json`, already `scope-migrate`d; backup `ccxp-ledger.json.bak-20261212T134740Z-70422`) is the ccxp-skills session's.
- New explicit, idempotent command `session.sh migrate-isolation [--dry-run] [--home <label>]`:
  1. Back up the ledger and counters to `.bak-<UTC>-<pid>`.
  2. Create `ccxp-sessions/<home>/ledger.json` (home = `ccxp-skills`, from `--home`; recommend the label of the session running the command) with every row whose `repo` is empty or the home repo (unscoped rows stay with ccxp-skills).
  3. For each other `repo` in the ledger, create `ccxp-sessions/<label>/ledger.json` by the existing target-first `move --to-ledger` machinery (`hud/scripts/ledger.sh:1260`), so each slot's counters and locks apply; label = repo basename, which the registry also allocates.
  4. Write `ccxp-counters.json` from the old ledger's counters (max across all, so no number is reused).
  5. Write the flag `ccxp-sessions/.isolation` last. Before the flag exists everything behaves exactly as today (byte-identical).
  6. Rename the old `ccxp-ledger.json/.md` to `*.migrated-<date>` (via `mv`, never deleted) so nothing keeps writing to it.
- Rollback: move the `.migrated-<date>` files back and remove the flag (trash); the slot folders can stay or be trashed. Test it in bats on a scratch profile dir (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR` set); tests never touch `/Users/xlj/.claude-home`.
- The owner's real migration is run by the owner (or on explicit request), never by CI or a test.

### 7. Bus impact (T20261211-135660)

- Option A of the shipped design stands and gets simpler: address `profile/label` (`main/ccxp-skills`), inbox in the slot folder (`ccxp-sessions/<label>/inbox.jsonl`), label from the registry; a bare `--to main` goes to the oldest live session unless the owner chooses broadcast. The registration guard becomes "label held by a live pid". T20261211-135660 should be re-based on the slot after sub-task 1 lands.

### 8. Compatibility

- **Single session / no registry / flag absent**: legacy path, byte-identical output, no new folders.
- **Flag on, one session**: its slot ledger is the only one; the HUD looks the same.
- **Old plugin copy** (cached version, older worktree) with the flag on: it reads and writes the profile-level `ccxp-ledger.json`, which was renamed away, so it would start a fresh empty legacy ledger.
  - Mitigation: the new `ledger.sh` warns when a legacy ledger reappears next to the flag.
  - Accepted risk; sub-task 4 documents it.

### Alternatives considered

- **Keep 7.7.0's single filtered ledger**: rejected by the owner; also leaks by default (unscoped rows, resolution failure means unscoped) and shares HUD, `ledger.md`, line counter and idle stamp.
- **Key by session id**: rejected; `/clear` and `/resume` change it, so a session would lose its ledger mid-work.
- **Key by repo `owner/name` or cwd hash**: rejected as the folder name; basename collisions are handled by the label allocator already, and a hash is unreadable when the owner opens the folder. (The repo stays a record field.)
- **A separate profile per repo**: rejected; decisions, authz, terms and plugins are meant to be shared.
- **Per-session counters**: rejected; makes `n12`/`r1230` ambiguous across folders (section 4).
- **One shared `sessions.json`**: still rejected (hot locked file).

### Open questions for the owner (recommendation first)

1. **Second concurrent session on the same repo**: own slot `ccxp-skills-2` (recommended, matches "totally separated") or share the slot? Empty `-2` slots are swept after 30 days idle.
2. **Cross-session visibility**: none in the HUD (recommended) plus the explicit `ledger.sh sessions` peek; or a "+N elsewhere" chip like 7.7.0?
3. **Counters global** (recommended) or per session with the slot label in every ref?
4. **Folder name**: label (`ccxp-skills`, recommended) or `<owner>-<repo>`?
5. **Home slot for unscoped rows**: ccxp-skills (as you said); anything cross-repo (retro, IPM, release Next items) lands in whichever session runs it.
6. **Context and prompts into the slot** (recommended) or leave in the profile `ccxp-context/` with the slot in the file name?
7. **Bare bus address**: oldest live session (recommended) or broadcast?
8. **Retire `scope-migrate`, `--repo/--all` after one release** (recommended) or keep as diagnostics?

### Proposed sub-tasks (not filed yet)

| # | Task | Est | Depends on |
|---|---|---|---|
| 1 | Resolver and slots: `session.sh slot`/`ledger-file`, registry `slot` field, folder creation at register, `.isolation` flag, fail-safe rule | 2 | none |
| 2 | `ledger.sh` on slots: path resolution, pin decisions/authz/repos to the profile dir, global `ccxp-counters.json` under lock, `file --md`, `sessions` peek | 3 | 1 |
| 3 | HUD, hooks and per-session files: statusline slot lookup, idle-wake, rule-book stamp, line counter, start log, HUD caches | 2 | 1, 2 |
| 4 | `migrate-isolation` with backup, rollback bats on a scratch profile, old-plugin stray-ledger warning; owner runs it on the live profile | 2 | 2 |
| 5 | Remove 7.7.0 filtered views and reconcile filter, docs (`ledger.md`, `hud-ledger.md`), retire `scope-migrate` after a release | 1 | 4 |
| 6 | Persona and job prompts: `CCXP_LEDGER_FILE` in start/finish lines, `job-launch.sh` forwards `CCXP_SESSION`, `Ledger:` footer via `file --md` (persona change, owner-approved) | 1 | 2 |
| 7 | Bus on slots: T20261211-135660 re-based (address `profile/label`, inbox in the slot) | 2 | 1 |

- Rough total: 13 points across 7 tasks; 1 then 2 are the foundation, 6 can ship once 2 does, 4 is the only step that touches live state.

## Test plan (for the implementation tasks)

- All tests use scratch dirs (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `/Users/xlj/.claude-home`.
- Two simulated sessions on one scratch profile: each `reply`/`render`/HUD shows only its own rows; a job started with `CCXP_LEDGER_FILE` writes only to its slot; `/clear` (new id, same pid) keeps the slot; restart of the same repo reuses the folder.
- Migration dry-run and real run on a copy of a schema 5 ledger; rollback restores byte-identical files.

## Done criteria (design PR)

- Owner reviews this design and answers the open questions; then the sub-tasks are filed. The design PR is left open until then.
