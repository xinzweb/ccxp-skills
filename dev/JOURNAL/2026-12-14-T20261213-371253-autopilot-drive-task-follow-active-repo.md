---
status: Done
estimation: 1
source: Owner chat 2026-12-13, decisions d100000031, d100000033 and d100000034 (repo:ccxp-skills; d100000034 supersedes d100000032)
description: /autopilot, /drive and /task follow the session's active repo; soft switch only within one profile and account, refused while an autopilot binding exists; autopilot state keyed by repo slug
related: T20261209-117117
type: feature
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261213-371253: /autopilot, /drive and /task follow the active repo

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- After `/repo switch <name>`, `/task next` and the HUD show that repo's queue, but `/autopilot`, `/drive` and the mutating `/task` verbs still act on the session cwd repo.
  - Owner: "this maybe misleading, since if I "switch" to a new repo, and I run "autopilot", then I expect the "autopilot" to run from that "repo"'s queue"
  - Owner: "L82 option A, and you don't need to ask, since /autopilot will always run on the <active repo>"
- Evidence for today's behaviour:
  - `repo/SKILL.md:28`: "Mutating work (`/drive`, `/task stage`, `/task top`, `/task bottom`, `/task sweep`, `/autopilot`) still acts on the repo of the session cwd, never on the pointer."
  - `task/verbs/stage.md:19`, `top.md:25`, `bottom.md:17`: a real run always acts on the cwd repo "(a pointer set by another session must never redirect `/drive` or `/task new`)"; `_repos/README.md:39`: "the pointer is per profile".
  - `repo/SKILL.md:55`, `todo/scripts/todo-next.sh:68`: `--skip-gated`, `--check`, `--ids`, `--tier`, `--exclude` ignore the pointer.
  - `autopilot/scripts/autopilot-state.sh:130-132`: `_ap_root` is the cwd's `git rev-parse --show-toplevel`; the state file is `<root>/dev/.autopilot-state.json`.
- Done looks like: after a soft switch, `/autopilot`, `/drive` and `/task` all act on the active repo, the owner always sees which repo that is, and a switch can never move a running autopilot.

## Design

### Terms

- Defined in `glossary.md` (added by this task), used verbatim in the task, the skill docs and the refusal messages: **soft switch**, **active repo**, **target repo**, **autopilot binding**; **hard switch** is the deferred new-session route.
- Collision to note: a task's `target-repo:` frontmatter field (where a cross-repo change lands) is a different thing from the **target repo** of a run; the glossary entry says so.

### Owner decisions this task carries

- d100000031 (repo:ccxp-skills): `/autopilot`, `/drive` and `/task` all act on the active repo; `/repo switch` is refused while this session's autopilot is on or paused; autopilot binds at `on` and keeps the binding until `off`.
  - Owner: "yes, and "/drive" and "/task" will follow the active repo."
  - Owner: "if the AP is on, we don't allow /repo switch, e.g. AP has to be off in order to switch the repo."
- d100000033 and d100000034 (repo:ccxp-skills; d100000034 supersedes d100000032, the per-clone state file design): the trimmed design below, "go".
  - Owner: "L204 go, we can remove "member repo" requirements now"
  - Owner: "I don't want to over complicate the design ... only keep /repo switch as soft, ... and refuse to switch a repo that can use different CLAUDE_CONFIG_DIR and Github account"
- Dropped designs, nothing carried: per-cycle follow, state in the session slot, state files in each clone, a member-repo (`dev/HUB.md`) gate, a profile-check question at switch.

### Phase 1: soft switch rule, autopilot binding, per-slug state, HUD

**1. `/repo switch` is a soft switch only.**

- Allowed only when the target repo resolves to the same `CLAUDE_CONFIG_DIR` AND the same GitHub account as this session. No member-repo or `dev/HUB.md` gate. Naming the cwd repo (or `-`/`--clear`) is always allowed while no autopilot binding exists (section 2 refuses every form of switch while one does): it is the default and crosses nothing.
- Profile: `agent-pairing/scripts/repo-profile.sh <path>` prints `same|other|unknown <dir>` from the nearest `.envrc` setting `CLAUDE_CONFIG_DIR` (with `source_up` chains) or `direnv exec`; no network.
- GitHub account (new `repo-account.sh <path>`, same `same|other|unknown` output, no network): compare `GH_CONFIG_DIR` values, since each account has its own gh config dir.
  - Target side: the `GH_CONFIG_DIR` a shell started in the target would have: `direnv exec <path> printenv GH_CONFIG_DIR` (local, 2 s timeout, as `hud/scripts/hud-lib.sh` `sl-gh-config-dir`), else the nearest `.envrc` with its `source_up`/`source_up_if_exists` chain (`sl-gh-config-dir-from-envrc`, `hud-lib.sh:132-153`).
  - Session side: the session's own `GH_CONFIG_DIR` environment value, else the same resolution from the session's cwd.
  - Normalise (`~`, `$HOME`, trailing `/`); no assignment anywhere in the chain means the gh default (`$HOME/.config/gh`), which equals another unassigned side. A value the parser cannot resolve (`$VAR`, command substitution) is `unknown`. Equal gives `same`, different gives `other`. Different directories may still be one account; that is refused too, deliberately (safe side).
  - Implementation: move the two resolvers out of `hud-lib.sh` into one sourceable file under `_repos/` that the HUD and `repo-account.sh` both source (one home for the rule, `dev/guidelines.md` Multi-repo).
- `other` or `unknown` on either check: refused, nothing written (neither the pointer file nor `active_repo`), exit non-zero, and the message prints the exact command to run in a new tmux window (owner uses tmux in iTerm2, d86):
  - `soft switch refused: <name> uses a different CLAUDE_CONFIG_DIR or GitHub account (profile: <same|other|unknown>, gh account: <same|other|unknown>); open it yourself: cd <path> && ccx --anchor <anchor>`
  - `<anchor>` is the repo folder name lowercased with characters outside `[a-z0-9-]` turned into `-`, at most 32 (the `ccx --anchor` plugin-name rule, as in the `setup-ccx` skill).
- Deferred, not in this task: `/repo open` (a **hard switch** that launches ccx in a new tmux session), and the owner's idea that ccx sessions register themselves on the bus (a separate task, filed by another job). Possible follow-ups only.

**2. The switch is refused while this session has an autopilot binding.**

- Binding = the target repo's slug and clone path stored in this session's record, from `/autopilot on` until `/autopilot off` (on or paused). Written only through one new single-field command next to `active-repo` (`session.sh autopilot-bind <slug> <path> | --clear | (no arg: print)`; `session.sh:506-523` is the model: one record, the registry lock, nothing else changes).
- `repo.sh switch` in every form checks the session's own record first: with a binding it exits non-zero and says `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first`. The check never looks at a state file or another session, so a new session after a crash (new record) is not blocked, and a switch in session A is not blocked by session B. No resolvable record (no registry, no jq): no binding, the check passes.

**3. The target repo of `/autopilot on` and the binding.**

- `on` resolves the active repo: the record's `active_repo`, else the cwd repo. `active_repo` is per session (one file per session, `<profile>/ccxp-sessions/<session_id>.json`, `session.sh:37`; written only for the caller's own record, `session.sh:506-523`); the profile pointer file is not used.
  - It stores a folder name, not a path (characters outside `[A-Za-z0-9._-]` become `-`, at most 80; `_repos/active.sh` `active-record`). `on` resolves it through the registry (`_repos/resolve.sh` `repo-resolve`: exact, prefix, substring; ambiguous or none is an error). Unresolvable (unknown, ambiguous, folder gone, no `dev/TODO`): use the cwd repo and say why. Never guess.
  - Implementation choice: `/repo switch` may also write an additive `active_repo_path` into the record and `on` prefers it.
- `on` stores the binding, then runs as today. Every helper call and every wake runs against the bound clone (and its slug), whatever the cwd: the target override is the new `AUTOPILOT_TARGET_ROOT` (tests), then the session binding, then the cwd toplevel. `AUTOPILOT_REPO_ROOT` keeps its meaning (the dispatch clone, `ap-work-root`).
- While the binding exists `on` (typed or a wake) never re-resolves. `status` names the target repo (`bound` or `not bound (target <repo>)`). `config show|set|reset` act on the bound repo, or the resolved one when unbound; they never bind.

**4. `/autopilot off` and stale cases.**

- `off` clears the binding inside `autopilot-state.sh off` (every route clears it) and tolerates: a missing dispatch clone (skip the pull, final report from the repo root), a missing wake (`ScheduleWakeup(stop: true)` with nothing armed is not an error), a missing or already-off state (`noop`, binding still cleared), and a bound folder that is gone. It also clears a stale binding in a restarted session. There is no "overdue" escape: `off` always works.
- Stale `on` state with no live session behind it (the state is keyed by slug, so it is the repo's): `/autopilot on` in a new session binds that session; `start` prints `dispatch` once `next_wake_at` has passed (the run is adopted, the new session arms its own wake) and `already-on` before that (bound, no wake armed, says `already on, next cycle at <time>`; type `on` again after that time). `paused` prints the resume hint. `/autopilot off` in a new session resolves the active repo and clears that repo's state; if the stale run belongs to another repo, soft switch there first (no binding blocks it), then `off`.

**5. State, config, history, holds and cursors are keyed by repo slug under the profile folder.**

- Path: `<profile>/ccxp-autopilot/<owner>--<repo>/` (the `owner/repo` slug from origin, `repos-slug` in `_repos/repos.sh:104`, with `/` written `--`), holding `state.json` (status, counters, `holds`, `cursors`, `slots`, `dispatch_clone_paths`, lifetime fields), `config.json` and `history.jsonl`. Profile dir: `_session/profile-dir.sh`. Modes 600, atomic writes, as today. Nothing autopilot writes goes inside any clone; there are no `dev/.autopilot-*.json` files any more.
  - No origin remote (no slug): key `local-<folder>-<8-char hash of the path>`.
  - Every clone of the repo shares the data and it survives clone changes. Each repo still has its own config and history; nothing is shared across repos.
  - The dispatch clone path is hashed from the slug, not the clone path (`ap-clone-path`), so all clones of a repo reuse one dispatch clone.
  - Test overrides stay: `AUTOPILOT_STATE_FILE`, `AUTOPILOT_CONFIG_FILE`, `AUTOPILOT_HISTORY_FILE`, plus `AUTOPILOT_DATA_DIR`.
- One resolver, `ap-data-dir <repo-root>`, in a sourceable file that `autopilot-state.sh` and the HUD both use.
- Migration (a unit in `migrate/migrations/<version>-autopilot-data-by-slug.sh`, contract in `migrate/SKILL.md`; the release notes list it):
  - For each clone in the registry with `dev/.autopilot-state.json`, `.autopilot-config.json`, `.autopilot-history.jsonl`: copy once into that clone's slug directory when the destination file is missing. Several clones of one slug: the newest file wins for state and config; history lines are merged, unique by line, sorted by `ts`.
  - A state saying `on` or `paused` is skipped and reported (an old-plugin loop may still write it; run `/autopilot off` first, then `/migrate` again).
  - The clone's old files are never deleted, rewritten, staged or ignored by the unit: they are the clone's own untracked or ignored files, and git status is unchanged. Nothing reads them afterwards. A marker `migrated.json` in the slug directory lists the sources, so a re-run changes nothing.
- HUD: `hud-data.sh` already shows identity and queue from `id_root` (`:98-105`, `:134`), but reads the autopilot cell, stats, config (`:124-128`) and trend (`:189`) from `$repo_root`, the cwd clone; this matches `repo/SKILL.md:59` ("autopilot, ledger, CI and trend stay with the session's clone"). Change: those four read the slug directory of `id_root`; ledger and CI stay with the session's clone.
  - Safe because a session's autopilot is bound to its active repo while it runs, and the switch cannot move it. Caveat for the docs: another session's autopilot on the same repo shows as that repo's run (state is per repo).
- `overdue`: `ap-overdue` and the `report` line "overdue: no wake fired since ..." (`autopilot-state.sh:376`, `:1090`) read the slug directory's `state.json`, same logic. A wake belongs to the session that armed it, and the binding is in that session's record, so a restarted session finds its own binding and clone and `/autopilot on` recovers it.

### Phase 2: `/task` verbs follow the active repo

- Reads (`/task list`, `/task next`, `todo-next.sh --skip-gated|--check`) come from `origin/<default>` of the active repo (`git show` / `git archive`, as `todo-hub.sh` already does), never from its working tree, which may hold another session's uncommitted edits. A rate-limited detached `git fetch origin <default>` is allowed (the HUD already does this); nothing else touches that clone.
- Writes (`/task stage|top|bottom|sweep|claim|release|new|migrate`): `top` and `bottom` run in their own worktree or clone like `/task stage` (self-isolation, `task/verbs/stage.md`), in the active repo; the queue edit, claim and PR happen there. Claims key on the worktree path, so `claim status` looks in the active repo's worktrees.
- Source of the active repo: the session record (name to path as in Phase 1), never the profile-wide pointer file (the reason the docs forbid following it today). Read-only verbs use the same resolver, so the HUD, `/task list` and `/task stage` cannot disagree. The HUD's repo source (`hud-data.sh` reads `active-get`, the profile pointer today) moves to the same record-first resolver. What the fallback is when no session record resolves is an open question (undecided; Phase 1 meanwhile uses the cwd repo).
- The cwd repo's `CLAUDE.md` and `dev/guidelines.md` are what the session loaded: before the first write in the active repo, read that repo's own.
- No per-verb profile check: the soft switch already guaranteed the same `CLAUDE_CONFIG_DIR` and GitHub account (d98 ownership of repos is handled by that refusal). The rule text changes: "Mutating work stays in the launch repo" (`dev/guidelines.md:99`, `repo-conventions/templates/guidelines.md:101`; `repo/SKILL.md:57` says it in other words) becomes "in the cwd repo or the active repo, always in a worktree or ephemeral clone, never in another live session's working tree"; `agent-pairing/assets/ccxp-agent.md:112` ("never for a job that writes") changes with it.

### Phase 3: `/drive` follows the active repo

- A bare `/drive` pick and `/drive T<id>` resolve in the active repo. When it differs from the cwd repo, `/drive` treats it like Phase 1.5 (cross-repo dispatch): a fresh clone or a self-isolation worktree of the active repo (decide at drive time; the fresh clone is the safe default), claim, design, PR and `/address-pr` from there. `_taskid/in-this-repo.sh` and `_taskid/url.sh` (cwd-based) take the repo.
- Autopilot already dispatches `/drive` in its own clone with `--no-isolate`; the dispatch clone is now keyed by slug, nothing else changes for it.
- Phases 2 and 3 are larger than phase 1 and may be split at drive time (phase 1 first: it fixes the reported surprise). No extra task is filed now.

### Docs, terms and tests to update

- `glossary.md`: new section `## Repos & sessions`, entries `**term** — definition (source).` sorted, one sentence each: **active repo**, **autopilot binding**, **hard switch** (deferred), **soft switch**, **target repo** (with the `target-repo:` note).
- `repo/SKILL.md` (`:22-28`, `:55`, `:57`, `:59`; the refusal messages), `_repos/README.md`, `autopilot/SKILL.md` (binding, `on`/`off`/stale, "Helper and files": the slug directory), `task/SKILL.md` and `task/verbs/*.md` "Active repo" paragraphs, `drive/SKILL.md`, `dev/guidelines.md` and its template, `agent-pairing/assets/ccxp-agent.md`, `hud/README.md`.
- Release note: MINOR; behaviour changes only for a session that has used `/repo switch`; list the migration.

### Open questions for the owner

- **Two sessions on one repo.** The slug key makes them share one `state.json`, `config.json` and history. The busy marks and the task claim (peer mode) arbitrate, best-effort, as for two sessions in one clone today. Add the owning session id to the state and refuse `on` when it names another live session?
- **Source when no session record resolves** (no registry, no jq): fall back to the profile pointer file for `/task` and `/drive`, or to the cwd repo only? The cwd-only answer keeps `/task`, the HUD and `/autopilot on` in agreement.
- **No `.envrc` chain** (`repo-profile.sh` prints `unknown`): the gh check treats no `GH_CONFIG_DIR` as the default (`same`) but the profile check refuses `unknown`, so a repo with no `.envrc` can never be soft-switched to. Intended, or mirror the gh rule?
- **`off` for a stale run in a repo the soft switch refuses** (same state folder, other account): allow `/autopilot off <repo>` with an explicit repo, or accept the limit and soften "always works"?
- **Stored `active_repo` name resolution** may match by prefix or substring: require an exact match for this lookup (or make `active_repo_path` mandatory) so a vanished folder falls back to cwd instead of binding the wrong repo?
- **`/autopilot resume` in a new session**: does it bind like `on`? Proposed: yes.

## Split at drive time (2026-12-14)

- Split into five sub-tasks, each carrying its slice of the design above; this task closes when all five are merged (`depends_on`).
  - A: soft switch, `repo-account.sh`, shared gh resolver, glossary: T20261214-664125
  - B: autopilot binding, target resolution, switch refusal, `off`/stale/`resume`: T20261214-213302 (after A)
  - C: state, config, history keyed by repo slug, migration, HUD and `overdue`: T20261214-220182 (after B)
  - D: `/task` verbs follow the active repo (Phase 2): T20261214-100864 (after B)
  - E: `/drive` follows the active repo (Phase 3): T20261214-565295 (after D)
- Defaults chosen for the open questions (owner may veto; each sub-task applies them):
  - Two sessions on one repo: share one state; no owner-session refusal (the task's own stated default: busy marks and the task claim arbitrate best-effort).
  - No session record resolves: cwd repo only, so `/task`, the HUD and `/autopilot on` agree.
  - No `.envrc` chain (`repo-profile.sh` prints `unknown`): keep refusing the soft switch (safe side, as designed).
  - `off` for a stale run in a repo the soft switch refuses: accept the limit; `off` always works for the session's own binding and the resolved active repo.
  - Stored `active_repo` lookup: exact folder-name match only, preferring an additive `active_repo_path`; a vanished folder falls back to the cwd repo with a reason.
  - `/autopilot resume` in a new session binds like `on`.

## Acceptance criteria

- Phase 1:
  - Soft switch to a repo with the same `CLAUDE_CONFIG_DIR` and same `GH_CONFIG_DIR` works; `other` or `unknown` on either is refused, writes nothing and prints `cd <path> && ccx --anchor <anchor>` with a valid anchor; the cwd repo, `-` and `--clear` always work while unbound. No `dev/HUB.md` or member-repo check anywhere.
  - While this session's autopilot binding exists, every form of `/repo switch` is refused with the `/autopilot off` message and writes nothing; after `off` it works; another session's binding, or a new session after a crash, does not block.
  - `/autopilot on` binds the active repo (cwd repo when none or unresolvable, reason printed), no prompt; every later helper call and wake uses the bound repo's clone and slug whatever the cwd; reply and `status` name it.
  - `off` clears the binding even with a missing dispatch clone, wake, state or bound folder; stale `on` state behaves as in section 4.
  - State, config, history, holds and cursors live in `<profile>/ccxp-autopilot/<owner>--<repo>/`; a run writes nothing into any clone; two clones of one repo see the same data; two repos never share any of it.
  - The migration copies existing `dev/.autopilot-*` files once, skips `on`/`paused`, leaves every clone file and `git status` untouched, and is idempotent.
  - The HUD autopilot cell, stats, config and trend and the `overdue` check read the slug directory of the active repo; ledger and CI stay with the session's clone.
- Phase 2: `/task list|next` read `origin/<default>` (a dirty working tree is invisible to them); `top`, `bottom`, `stage`, `sweep`, `claim`, `release`, `new` act in their own worktree of the active repo; read-only and mutating verbs resolve the same repo; a pointer written by another session changes nothing.
- Phase 3: `/drive` with an active repo other than the cwd works that repo's task end to end from its own clone or worktree and never writes in the live working tree of the active clone.
- Docs above updated, including the glossary entries; `repo/SKILL.md` no longer lists `/drive`, `/task` or `/autopilot` as cwd-only.

## Test plan (bats)

- `tests/repo_account.bats` (new, `repo_profile.bats` style, temp `.envrc` chains, no network): same dir is `same`; different dir `other`; no assignment on both sides is `same`; `$VAR`/command substitution is `unknown`; `source_up` chain; the session's `GH_CONFIG_DIR` env wins; direnv absent falls back to the parse. `tests/repo_profile.bats` keeps its cases.
- `tests/repos.bats`: soft switch matrix (profile same/other/unknown x account same/other/unknown): only same+same switches; the refusal text carries the exact `cd <path> && ccx --anchor <anchor>` and anchor rule (uppercase, spaces, over 32 characters); `-`/`--clear` and the cwd repo always pass while unbound; a bound session is refused with the `/autopilot off` message in every form, an unbound one (and another session's binding) is not; no resolvable record is not a refusal; docs guard that `repo/SKILL.md` no longer lists `/autopilot`, `/drive`, `/task` as cwd-only and uses the glossary terms.
- `tests/autopilot_state.bats` (temp `CCXP_PROFILE_DIR`, session record, registry fixture as `tests/repos.bats`, temp git repos with an origin):
  - target resolution: `active_repo` registered gives that clone; empty gives cwd; unknown, ambiguous, gone-folder give cwd plus a reason; the pointer file is ignored.
  - `on` writes the binding (slug and path); later calls from another cwd use the bound repo; all reads and writes are under `<profile>/ccxp-autopilot/<owner>--<repo>/` and nothing under any clone's `dev/`; no-origin repos use the `local-` key.
  - two clones of one slug share `state.json`, config, history, holds and cursors and one dispatch clone path; two slugs share nothing.
  - `off` clears the binding with a missing dispatch clone, no wake, missing or already-off state, a gone bound folder, and a leftover binding; stale `on` state: `on` before `next_wake_at` is already-on plus binds, after it dispatches, `paused` prints the hint.
  - `overdue` and `report` read the slug directory.
- `tests/session_registry.bats`: `autopilot-bind` sets and clears only its field, per record, under the lock.
- Migration test (`tests/migrate_*.bats` style): copy-once, newest wins, history merge, `on`/`paused` skipped and reported, old files byte-identical, `git status` of the clone unchanged, re-run is a no-op via `migrated.json`.
- HUD tests (`tests/hud_*`): with an active repo the autopilot cell, stats, config and trend come from its slug directory; without one, from the cwd repo's.
- Phase 2/3 (when implemented): `todo-list.sh`/`todo-next.sh` on a dirty working tree return the `origin/<default>` content; `queue-op.sh` real runs for `stage|top|bottom` use their own worktree of the active repo; a pointer file written by another session is ignored when the record resolves.
- Existing `autopilot_state.bats`, `repos.bats`, `todo_next` and HUD tests stay green (no-switch behaviour unchanged).

## Queue position

- Staged at the back of `queue.md`, no `/task top`. Move it up at the next IPM if the owner switches repos daily; phase 1 alone fixes the reported surprise.

## Closed (2026-12-14)

- Shipped in five parts, each through its own task, claim PR and reviewed implementation PR (all merged to `main`; no tag, release or version bump):
  - A: soft switch, `repo-account.sh`, shared gh resolver, glossary: T20261214-664125.
  - B: autopilot binding, target resolution, switch refusal, `off`/stale/`resume`: T20261214-213302 (PR #414).
  - C: state, config and history keyed by repo slug, migration, HUD and `overdue`: T20261214-220182 (PR #417).
  - D: `/task` verbs and the HUD follow the active repo through one resolver: T20261214-100864 (PR #419).
  - E: `/drive` follows the active repo; `_taskid` helpers take `--repo`: T20261214-565295 (PR #421).
- Defaults used for the open questions (the owner may veto; each part applied them):
  - Two sessions on one repo share one state; no owner-session refusal.
  - No session record resolves: the cwd repo only (the profile pointer file of another session never moves a session).
  - No `.envrc` chain (`repo-profile.sh` prints `unknown`): the soft switch stays refused.
  - `off` for a stale run in a repo the soft switch refuses: the limit is accepted; `off` works for the session's own binding and the resolved repo.
  - Stored `active_repo` lookup: exact folder-name match, preferring the additive `active_repo_path`; a vanished folder falls back to the cwd repo with a reason.
  - `/autopilot resume` in a new session binds like `on`; a stale `on` run is adopted once `next_wake_at` has passed (`already-on` before that).
- Choices made while implementing:
  - Part C: a legacy `on`/`paused` state is migrated as `off`; the data-dir key is lower case, drops the host and credentials, keeps subgroups, and maps `/` to `--`; a repo with no origin uses `local-<folder>-<cksum of the physical path>`.
  - Part D: the cwd repo is read from its working tree as before; only another repo is read at `origin/<default>` (a `git archive` snapshot under `$TMPDIR`, owner-checked, pruned after a week). Writes in another repo use their own worktree, one per run. The HUD reads the session record with one file read.
  - Part E: the `_taskid` helpers default to the cwd repo, not the active one (callers that `cd` into a repo rely on it); `--repo active` is explicit and `preflight.sh` does the lookup itself. Another clone of the session's own repo (same origin, alias-aware host) counts as "here", so a fresh clone and `/autopilot`'s dispatch clone need no flag. Another session's claim on a task in the active repo is `held`; `DRIVE_STRICT_CLONE=1` skips the lookup.
- Limits left: a hook payload without `session_id` shows no switched repo in the HUD; the HUD compares paths itself, so a same-origin clone still shows the switched marker; `repo=<path>` is not quoted for a path with spaces; a session with no `.envrc` chain cannot soft-switch.
- Release note (for the owner, nothing cut here): MINOR; behaviour changes only for a session that has used `/repo switch`; the migration unit `migrate/migrations/7.13.0-autopilot-data-by-slug.sh` copies `dev/.autopilot-*` into `<profile>/ccxp-autopilot/<owner>--<repo>/` once (a stale `on`/`paused` run comes over as `off`).
- Quality regression: none for the closing PR (docs only); the parts recorded theirs in their own entries (`max_fn_lines` in part D).

## Skills invoked

- `/drive` (this run, every part), `/tdd`, `/address-pr` (every claim and implementation PR), independent read-only review before each merge.
