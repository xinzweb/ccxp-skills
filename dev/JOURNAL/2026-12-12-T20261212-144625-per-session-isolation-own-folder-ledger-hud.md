---
estimation: 5
status: Done
source: owner chat 2026-12-12 (session isolation redesign, job #1035); supersedes the design of T20261211-307689
related: T20261211-307689, T20261211-777743, T20261211-135660, dev/JOURNAL/2026-12-12-T20261211-307689-profile-supports-multiple-concurrent-sessions.md
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-144625: Per-session isolation: own folder, ledger and HUD per session (multi-session v2)

> `<skills-root>` here means the plugin root; paths are repo-relative. Design only: nothing is implemented by this task's design PR. Sub-tasks are proposed below and not yet filed.

## TLDR

- **Type**: feature (redesign; replaces the shipped 7.7.0 scoping model)
- **Problem**: two sessions on one profile (ccxp-skills and reachy-mini, both `CLAUDE_CONFIG_DIR=$CLAUDE_CONFIG_DIR`) share one ledger and HUD, filtered by `repo`; the owner wants them totally separated.
- **Solution**: each session gets its own folder under `$CLAUDE_CONFIG_DIR/ccxp-sessions/<label>/` with its own `ledger.json`/`ledger.md`, context, prompts and HUD state; only decisions (and their `d` counter), authz, terms, rate limits, persona and plugins stay profile-wide. Job and ref numbers are per session; anything crossing sessions says `<label>:<ref>` (`reachy-mini:r12`).
- **Status**: Done 2026-12-12; all 7 sub-tasks merged (see Closed).

## Owner's words (verbatim)

> "here is my scenario, in this session, I want you to focus on the ccxp-skills, and with the same profile on another session, I want you to focus on reachy-mini, and I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."

> "L589, we need a redesign."

> Earlier: "my orginal expectation is that, you will create another folder under $CLAUDE_CONFIG_DIR, for each session, and each session will have their own ledger.md file."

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

### Design review 2026-12-12 (d85)

Owner answers, verbatim:

> "L616, since we have session label, hence within the session, it can use the session label + line number to distinguish, right? we don't need a global line number, thoughts?"

> "L621 1 yes 2 yes, 3 no, 4 yes folder name is like the hub repo name,"

> "L622 5 you refer to existing ledger rows? well, this is one time migration logic, you should double check the content there to see if that belongs. 6 yes 7 no, every session should have a unique bus name 8 yes"

> "L797 ok all"

(L797 asked for Q9-Q12, recommendation yes on all.)

- **Q1, Q2, Q6, Q8: yes** (decided as recommended): second session on a repo gets `-2`; the HUD hides other sessions and only `ledger.sh sessions` shows them; context and prompts move into the slot; `scope-migrate` and `--repo/--all` retire after one release.
- **Q3: no, counters are per session** (section 4). The owner is right: the label plus a number identifies a row, so no global counter is needed.
- **Q4: yes**: the folder is named like the repo (`ccxp-skills`, `reachy-mini`), which is the label.
- **Q5: not a blanket default**: the one-time migration classifies every existing row by content (section 6).
- **Q7: no**: every session has its own unique bus name; no bare-profile address (section 7).
- **Q9-Q12: yes, all as recommended** ("L797 ok all"):
  - **Q9**: `ledger.sh show <label>:<ref>` reads another slot's row, read-only; writes stay `move --to-ledger` only.
  - **Q10**: detached jobs are named `<label>.j<job>-<slug>`; `--alive-from-agents` counts only this slot's label.
  - **Q11**: the `d` decision counter moves into the decisions file (profile-wide); no counters file.
  - **Q12**: `skip` leaves unplaced rows in the old `*.migrated-<date>` file, still readable.

### 1. Folder layout and key

- **Root**: `$CLAUDE_CONFIG_DIR/ccxp-sessions/<label>/` (never a hardcoded profile path, d82). The existing registry records `ccxp-sessions/<session_id>.json` stay beside it; files versus directories do not clash, and `.lock` stays.
- **Key = the registry label**, which is also the folder name (repo basename, "like the hub repo name": `ccxp-skills`, `reachy-mini`; `-2`, `-3` when another live session holds it), not the session id.
  - The session id changes on `/clear` and `/resume`; the label is fixed for the life of the process (`_session/session.sh` header, label allocation).
  - After a restart the same repo gets the same label again when no live session holds it, so it lands back in the same folder and finds its ledger, running rows and Next list. That is the "survives restart" property.
  - The registry record gains `slot` (= label); the folder is the "slot". Records keep `aliases` for id changes.
- **Moves into the folder** (new writes go there):
  - `ledger.json` (rows, threads, job and ref counters), `ledger.md` (and its `.bak-*`, `.lock`)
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
- No cross-session footer (Q2, decided). Explicit peek only: `ledger.sh sessions` (one line per slot: label, live or not, running and Next counts), and it lists rows qualified as `<label>:<ref>`.
- Profile-wide HUD cells stay as they are (rate limits, CI, version, nightly): they describe the profile or the repo, not a session.

### 4. Profile-wide versus per session

| Stays profile-wide (`$CLAUDE_CONFIG_DIR`) | Per session (`ccxp-sessions/<label>/`) |
|---|---|
| Decisions (`ccxp-decisions.json/.md`, incl. the `d` counter), authz, terms (`wtf.json`) | `ledger.json`, `ledger.md`, threads, job counter `next_job`, ref counters `n`/`s`/`k` (all in the ledger) |
| Rate limits, persona file, plugins, settings | `context/`, `prompts/` (new files) |
| Repo registry (`ccxp-repos.json`), routines, rituals markers | Idle-wake `next-at`, rule-book surfaced stamp |
| Alerts watch (`ccxp-alerts/last-check`, one duty owner) | Line counter, start log (`stats` become per session) |
| Session registry `ccxp-sessions/<id>.json` | HUD caches that embed a session or the ledger |

- **Counters: per session (Q3, decided).** Job numbers (`next_job`) and the `n`/`s`/`k` ref counters stay inside each slot's `ledger.json`, exactly where schema 5 keeps them today (`hud/scripts/ledger.md:125,133`). There is no `ccxp-counters.json`; the slot's own ledger lock already serialises `job next` and `ref next` (the 7.7.0 lock stays as is).
  - **Identity rule**: a ref (`r12`, `n5`, `k2`, `s3`) is unique within its session. Anything that crosses sessions uses `<label>:<ref>` (`reachy-mini:r12`): bus notes, the `ledger.sh sessions` view, mentions in chat or PRs. `ledger.sh show <label>:<ref>` reads another slot's row read-only; writes to another slot still go only through `move --to-ledger`.
  - **Decision numbers `d<n>` stay global**, because decisions are profile-wide; the `d` counter moves from the ledger to the decisions file header and keeps its lock.
  - **Where the design relied on global uniqueness, and how each works per session:**
    - *Prompt files* `ccxp-prompts/<n>.md` become `ccxp-sessions/<label>/prompts/<n>.md`: separate folders, no collision.
    - *Context files* `n<k>-r<job>-t<id>-<slug>.md` (d142 naming, `hud/scripts/ledger.md:60`) live in the slot's `context/`; the path is absolute and stored in the row, so a name repeated in two slots is harmless. A file that crosses slots by `move --to-ledger` keeps its path; only the ref in the target is renumbered, as today.
    - *Agent descriptions* `#<n>`: `#12` can appear in two sessions' UIs. Mitigation: each session shows `#12` only in its own UI, the statusline and `ledger.md` carry the label, and the start/finish lines name the ledger file, so a job can never write to the wrong slot.
    - *`reconcile --alive`*: the dispatcher's own ListAgents list is already per session, so it now matches the slot's numbers exactly. The 7.7.0 caveat "a job of another live session also looks dead" disappears.
    - *Detached job status*: `claude agents --json --all` is profile-wide, so `j12-` from two sessions would collide. New launches are named `<label>.j<job>-<slug>`; `--alive-from-agents` only counts names carrying this slot's label. Old `j<N>-` names without a label are read as the migrated ccxp-skills slot's.
    - *Existing numbers on migration*: the ccxp-skills slot keeps its current `next_job` and counters and continues from them; a new session starts at 1. Rows that move into another slot are renumbered by the existing move machinery, with the old ref kept in the row's `aliases`.
  - **Tradeoff**: refs are no longer globally unique, so a bare `r12` is ambiguous outside its session. The rule above (qualify when crossing) plus the label in HUD and bus headers covers it, and the cost is paid only at the few crossing points.
- Decisions stay global (d98, d82 respected): a decision recorded in either session is visible in both; `repo:<name>` decisions keep showing only where they apply.

### 5. What happens to the shipped 7.7.0 pieces

- **Filtered views** (`--repo`, `--mine`, `--all`, footer, `thread default` in scope): remove once isolation is on; with one ledger per session there is nothing to filter. `--all`/`CCXP_LEDGER_ALL` become a no-op alias for one release, then are deleted (Q8).
- **Reconcile session filter**: simplify. `reconcile` touches only the resolved ledger, so another session's rows are unreachable by construction. Rows still `running` in a slot whose session is dead are reported to the next session that registers into that slot (same label), which is the restart case; no cross-session ownership logic.
- **`scope-migrate`** (T20261211-777743, already applied to the live ledger): keep for one release (its `repo` stamps are one input of the migration classifier); then remove (Q8). The `session`/`session_label` stamping stops; `repo` stays readable. Schema 5 files still load.
- **`job next` lock**: keep as is; it already locks the (now per-session) ledger.
- **Session registry** (`_session/session.sh`, hooks): keep and extend with `slot`, `slot`/`ledger-file` commands, folder creation.

### 6. Migration, backup, rollback

- Today's single ledger (`$CLAUDE_CONFIG_DIR/ccxp-ledger.json`, already `scope-migrate`d; backup `ccxp-ledger.json.bak-20261212T134740Z-70422`) holds rows of more than one repo, and most rows carry no `repo`: Next rows have only `ref`, `text`, `context`, `added_at`; only the running rows carry `repo`. So there is **no blanket default** (Q5): each row is placed by its content.
- New explicit, idempotent command `session.sh migrate-isolation --dry-run | --apply`:
  1. **Classify** each running, Next, parked, done row and each thread. Evidence, strongest first:
     - the row's `repo` field and `session_label`, when present
     - the row's context file (and a thread's `briefing`, `links`): `dev/TODO/T<id>` links looked up in the repo registry (`ccxp-repos.json`), repo paths (`<workspace>/<org>/<repo>/`), `owner/repo` slugs, PR and issue URLs
     - the row text itself (task ids, repo names, skill paths)
     - A row is **placed** only when its evidence names exactly one repo. Evidence for two repos, or none, makes it **unplaced**.
  2. **Dry run** prints a table (kind, ref, text snippet, proposed slot, evidence, confidence) and writes `ccxp-sessions/migration-review.md` with every unplaced row. Nothing else is written.
  3. **Owner confirms**: the owner fills in the slot for each unplaced row (or `skip` to leave it in the old file); `--apply` refuses while any unplaced row has no answer. Cross-repo rows (retro, IPM, release items) are placed by what they name, not by who ran them.
  4. **Apply**: back up the ledger to `.bak-<UTC>-<pid>`; write each slot's `ccxp-sessions/<label>/ledger.json` by the existing target-first `move --to-ledger` machinery (`hud/scripts/ledger.sh:1260`) so locks and counters apply; the repo that holds the most rows keeps its refs and counters unchanged (ccxp-skills continues from `next_job` and `n`/`s`/`k` as they are), other slots start at 1 with old refs in `aliases`; the `d` counter moves to the decisions file.
  5. Write the flag `ccxp-sessions/.isolation` last. Before the flag exists everything behaves exactly as today (byte-identical).
  6. Rename the old `ccxp-ledger.json/.md` to `*.migrated-<date>` (via `mv`, never deleted) so nothing keeps writing to it.
- Rollback: move the `.migrated-<date>` files back and remove the flag (trash); the slot folders can stay or be trashed. Test it in bats on a scratch profile dir (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR` set) with a fixture ledger that has unscoped, ambiguous and cross-repo rows; tests never touch `$CLAUDE_CONFIG_DIR`.
- The owner's real migration is run by the owner (or on explicit request) after reading the review list, never by CI or a test.

### 7. Bus impact (T20261211-135660)

- Every session has its own unique bus name: its label (Q7, decided). The full address is `<profile>/<label>` (`main/ccxp-skills`), unique on the machine because the profile is unique and `-2`, `-3` separate sessions on one repo. The inbox lives in the slot (`ccxp-sessions/<label>/inbox.jsonl`).
- **There is no bare-profile address** and no "oldest live session": `--to main` is an error that lists the live labels of that profile.
- **A note to a name that is not live**:
  - *Unknown* (no slot folder, no live record): rejected at send, nothing is written, the error lists live labels.
  - *Known but dead* (slot exists, no live pid): queued in that slot's inbox with a warning to the sender ("not live, queued"); delivered when a session registers that label (the restart case), expired by the bus's existing TTL.
- The registration guard stays "label held by a live pid". Refs inside notes are written `<label>:<ref>` (section 4). T20261211-135660 should be re-based on the slot after sub-task 1 lands.

### 8. Compatibility

- **Single session / no registry / flag absent**: legacy path, byte-identical output, no new folders.
- **Flag on, one session**: its slot ledger is the only one; the HUD looks the same.
- **Old plugin copy** (cached version, older worktree) with the flag on: it reads and writes the profile-level `ccxp-ledger.json`, which was renamed away, so it would start a fresh empty legacy ledger.
  - Mitigation: the new `ledger.sh` warns when a legacy ledger reappears next to the flag.
  - Accepted risk; sub-task 4 documents it.

### Alternatives considered

- **Keep 7.7.0's single filtered ledger**: rejected by the owner; also leaks by default (unscoped rows, resolution failure means unscoped) and shares HUD, `ledger.md`, line counter and idle stamp.
- **Key by session id**: rejected; `/clear` and `/resume` change it, so a session would lose its ledger mid-work.
- **Key by repo `owner/name` or cwd hash**: rejected as the folder name; basename collisions are handled by the label allocator already, and a hash is unreadable when the owner opens the folder. The owner chose the repo-name folder (Q4). (The repo stays a record field.)
- **A separate profile per repo**: rejected; decisions, authz, terms and plugins are meant to be shared.
- **Global counters file** (the first draft): rejected by the owner (Q3); the slot label plus a per-session number is enough, and crossing points qualify the ref.
- **One shared `sessions.json`**: still rejected (hot locked file).

### Open questions

None remain. All twelve are answered (see Design review): 1 yes, 2 yes, 3 per-session counters, 4 label, 5 classify by content, 6 yes, 7 unique bus names, 8 yes, 9 yes (`show <label>:<ref>`), 10 yes (`<label>.j<job>-` names), 11 yes (`d` counter in the decisions file), 12 yes (`skip` leaves rows in the old file).

### Proposed sub-tasks (not filed yet)

| # | Task | Est | Depends on |
|---|---|---|---|
| 1 | Resolver and slots: `session.sh slot`/`ledger-file`, registry `slot` field, folder creation at register, `.isolation` flag, fail-safe rule | 2 | none |
| 2 | `ledger.sh` on slots: path resolution, pin decisions/authz/repos to the profile dir, per-session counters stay in the ledger, `d` counter to the decisions file, `show <label>:<ref>`, `file --md`, `sessions` peek | 3 | 1 |
| 3 | HUD, hooks and per-session files: statusline slot lookup, idle-wake, rule-book stamp, line counter, start log, HUD caches | 2 | 1, 2 |
| 4 | `migrate-isolation`: content classifier, dry run with review list, apply with backup, rollback bats on a scratch profile with ambiguous fixtures, old-plugin stray-ledger warning; owner runs it on the live profile | 3 | 2 |
| 5 | Remove 7.7.0 filtered views and reconcile filter, docs (`ledger.md`, `hud-ledger.md`), retire `scope-migrate` after a release | 1 | 4 |
| 6 | Persona and job prompts: `CCXP_LEDGER_FILE` in start/finish lines, `job-launch.sh` forwards `CCXP_SESSION` and names jobs `<label>.j<job>-...`, `reconcile --alive-from-agents` label match, `Ledger:` footer via `file --md` (persona change, owner-approved) | 2 | 2 |
| 7 | Bus on slots: T20261211-135660 re-based (address `<profile>/<label>`, unique names, unknown-rejected and dead-queued rules, inbox in the slot) | 2 | 1 |

- Rough total: 15 points across 7 tasks (was 13): no global counters file (smaller), but a content classifier with review list (+1) and job naming (+1). 1 then 2 are the foundation, 6 can ship once 2 does, 4 is the only step that touches live state.

## Test plan (for the implementation tasks)

- [ ] All tests use scratch dirs (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR`.
- [ ] Two simulated sessions on one scratch profile: each `reply`/`render`/HUD shows only its own rows; a job started with `CCXP_LEDGER_FILE` writes only to its slot; `/clear` (new id, same pid) keeps the slot; restart of the same repo reuses the folder.
- [ ] Migration dry-run and real run on a copy of a schema 5 ledger with unscoped, ambiguous and cross-repo rows: placed rows land in the right slot, unplaced rows block `--apply` until answered; rollback restores byte-identical files.
- [ ] Per-session numbering: two slots both issue `r1`/`n1`; `show <label>:<ref>` resolves the right one; two detached jobs with the same number but different labels do not collide in `reconcile --alive-from-agents`.
- [ ] Bus: `--to main` errors with the live labels; an unknown label is rejected with nothing written; a dead label's note is queued in its slot inbox.

## Done criteria (design PR)

- [x] Owner reviewed the revised design and answered questions 9-12 (all yes) on PR #314.
- [x] Sub-tasks 1-7 are filed (PR #315) and the design PR #314 is merged.

## Closed (2026-12-12)

- **Shipped in**: design PR #314, sub-task filing PR #315, and the 7 sub-tasks (each journaled):
  - 1 resolver and slots, T20261212-235218: PRs #316/#317
  - 2 `ledger.sh` on slots, T20261212-150481: PRs #318/#319
  - 3 HUD, hooks, per-session files, T20261212-303878: PRs #320/#321
  - 4 `migrate-isolation`, T20261212-295227: PRs #322/#323
  - 5 remove 7.7.0 filtered views, T20261212-272832: PRs #324/#325
  - 6 persona and job prompts, T20261212-295745: PRs #326/#328
  - 7 bus on slots, T20261212-831210: PRs #329/#330
- **Met**: every Done criterion of the design PR; all `depends_on` entries are done and were dropped at close.
- **External, left to the owner** (nothing here is run by this task):
  - Persona PR #327 stays OPEN for the owner's approval.
  - After the release: run `session.sh migrate-isolation --dry-run`, fill the slot answers in `ccxp-sessions/migration-review.md`, then `--apply`.
  - Later, after one release: clean up the legacy scoping code and `scope-migrate` (design section 5, Q8).
- **Follow-up tasks filed**: none at close; the cleanup above is filed when the release ships.

## Skills invoked

- `/design-score` (structure check of this file), `/new-task` (sub-task filing, later).
- Verification (`ccxp-skills:verification-before-completion`): yes, close checked with `verify-close.sh`
- TDD, diagnosing-bugs: no, docs-only close of the parent
