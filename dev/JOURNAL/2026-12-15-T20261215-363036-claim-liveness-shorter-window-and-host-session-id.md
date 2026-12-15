---
status: Done
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d248), relayed by bus note, 2026-12-15
related: T20261019-187676
type: feature
description: Claim liveness - shorter stale window, taker's own PRs not activity, encoded hostname and session id suffix in claimed_by, leftover worktrees
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261215-363036: Claim liveness: shorter stale window, hostname and session suffix in claimed_by

## TLDR

- **Type**: feature
- **Problem**: a claim by a dead same-host session or a removed worktree keeps a task `live` for 2 days, and the taker's own PRs keep resetting the window.
- **Solution**:
  - the window is in hours: 12 when liveness is unknown, 1 once the claim's session is gone, 0 once its clone is gone, and 48 (the old behavior) while the session is verified alive;
  - the taker's own PRs are not holder activity;
  - `claimed_session` (last 8 characters of the session id) rides beside `claimed_by`, and `reclaimable` reads this profile's own session registry and claimant cache for same-host claims;
  - no second lock mechanism: the pid-lock design of `T20261019-187676` plugs into the same seam later.

## Problem

- **Owner ask, verbatim** (work profile, d248): "shorter slaeness windows, and also put encoded hostname, and last N digits of session ID there, so that we can easily figure out whether that given session is alive or not."
- **Case 1** (work-repo task, id suffix 263108): claimed by `cc1-50ac6891:...`, a removed worktree on the same machine (`clone_path` missing, last seen 2026-12-14T00:34Z).
  - `task_claim.sh reclaimable` still said `live`, because both signals must be at least `TASK_CLAIM_STALE_DAYS` old (`_tc_reclaim_decide`, `_session/task_claim.sh:285-345`) and the taker's two fresh PRs matched the task id, so `pr_days` stayed 0 (`_tc_pick_pr_field`, `:420`).
  - `/address-pr` (exit 21) and `claim-takeover.sh` then refused.
- **Case 2** (work-repo task, id suffix 231381): a finished dispatcher job's worktree still existed, so no clone-gone check could see the claim was dead, and a new job from another worktree was refused.
- **Reproduction** (verified by reading the code, the live repro is on the work repo): `_tc_reclaim_decide "In Progress" cc1-aaaaaaaa:bbbbbbbbbbbbbbbb 99999 0 2 ""` prints `live` (no commit on main, PR activity 0); any open PR of the taker with the id in its branch name gives `pr_days=0`.

## Context

- **Already there** (verified):
  - the claimant cache `<profile>/ccxp/claimants.tsv` maps each id this profile computed to its clone path (`_session/claimant-cache.sh:6-14`); `whois` already prints `path=missing` (`:85`) but the doc says it never feeds `reclaimable` (`_session/README.md:118`);
  - `claimed_by` already holds an encoded host: `cc1-<machine-id>`, 8 random hex cached in `<profile>/state` (`_session/claimant-id.sh:91-96`). The hostname itself is never published (public repo, `T20260911-698434`), so "encoded hostname" is satisfied: same host is `machine-id == mine`;
  - the plugin keeps its own per-session registry, `<profile>/ccxp-sessions/<session-id>.json` (`_session/session.sh:1-70`): pid, `pid_start` (a pid-reuse guard), `cwd`, `aliases` (the ids a `/clear` rotated through) and a `live` flag from `session.sh list --all --json`. A SessionStart hook registers every session (`hooks/hooks.json:51`), and a dead record is kept 7 days (`session.sh sweep`);
  - the claim-takeover verifier allows only named claim keys (`address-pr/scripts/claim-takeover.sh:71`).
- **Overlap with `T20261019-187676`** (claimed by another session, not edited here): it keeps the id unchanged and designs a host-local clone lock (pid, boot id) feeding `_tc_reclaim_decide` as a new 7th argument. This task adds no lock. It defines the same argument as `host_state` (`gone|dead|alive|unknown`); the lock's `stale:dead`, `stale:rebooted` and `stale:incomplete` map to `dead` when it lands. Whichever lands second adapts; nothing here blocks it.

## Solution

- **S1, window in hours** (`_session/task_claim.sh`):
  - `TASK_CLAIM_STALE_HOURS`, default 12, is the window when nothing is known about the holder. `TASK_CLAIM_STALE_DAYS` still works (times 24) when the hours variable is unset; the positional `reclaimable <id> [days]` keeps meaning days, and `--hours <n>` is new.
  - `_tc_days_since_last_commit` and `_tc_pr_activity_days` become `_tc_hours_since_...`; `_tc_reclaim_decide` arguments 3 to 5 are hours (the function itself is unit-agnostic, so its existing tests stay valid).
  - `TASK_CLAIM_DEAD_HOURS`, default 1, replaces the window once the claim's session is known dead; a missing clone replaces it with 0.
  - `TASK_CLAIM_ALIVE_HOURS`, default 48, applies while the holder's session is verified alive: a live holder (idle overnight, working on an unpushed branch) keeps today's 2 days. This is the safety valve the independent review asked for; a stuck record (pid reused) still ages out.
- **S2, the taker's own PRs are not activity**: `_tc_pick_pr_field` takes a list of head branches to skip. `_tc_own_heads <id>` gives the claim branch `t<id>-claim` (claim bookkeeping, never work) and the branch checked out in the calling worktree. Used by the activity signal, the live-run signal and the `--exclude-pr` path; `--exclude-pr` stays.
  - The remote path (`_tc_reclaim_remote_facts`, the one `claim-takeover.sh` runs) gets the same: the own-heads skip, `claimed_session` read from the default branch, and `host_state` from the probe. Its `since` bound for commits is the largest window (the alive one), so a commit that only an alive holder's longer window needs is not hidden.
- **S3, `claimed_session`**: a frontmatter line beside `claimed_by`, the last 8 characters of `CLAUDE_CODE_SESSION_ID`.
  - Written by `acquire` (and a forced takeover), cleared by `release`, `release-others` and the clear-on-close paths. An unset session id writes nothing and clears a stale value.
  - The `mine` branch of `acquire` refreshes it too (a resumed or restarted session in the same clone has a new id), so the suffix follows the live holder.
  - Allowlisted in `repo-conventions/scripts/lint_tasks.py`; the takeover verifier accepts it as a claim key (empty or 8 hex).
  - `claimed_by` itself is unchanged: `_tc_decide` stays exact-match, the `cc1-` shape regex stays a one-way door.
- **S4, `_tc_host_state <claimed_by> <claimed_session>`** (impure; the decision stays pure):
  - not a current-shape id, or a machine id that is not this profile's: `unknown`;
  - no cache row for the id: `unknown`; a row whose clone path is missing and whose parent directory exists and is not empty (an unmounted volume leaves an empty mount point): `gone` (case 1). The id hashes the clone path, so a moved clone has a new identity and its old claim is orphaned by construction. `gone` is checked before the registry and wins over a live record: the claimant id is the clone, so with the clone removed no session can act under that id, whatever its process does;
  - otherwise read `session.sh list --all --json` (no `jq`, an error, or no record for the calling session itself: `unknown`, the registry is only trusted when it knows the caller):
    - a live record whose `session` or `aliases` end with the claim's suffix, or any live record whose `cwd` or `active_repo_path` is inside the cached clone path (a hub session that works in another clone through `/repo switch`): `alive`;
    - else a dead record that matches the suffix: `dead` (case 2), which is positive evidence of death, not a missing record;
    - else `unknown` (never registered, or swept);
  - a resumed session keeps its id (`--resume` reuses the session id, verified in the other task's design notes), and `/clear` is covered by `aliases`;
  - the cache row is only dropped by the manual `task_claim.sh claimants --prune` (`_session/task_claim.sh:1262`, no automatic caller); a pruned row reads `unknown`, the 12-hour window, never `gone`;
  - a profile that adopted the legacy machine id shares it with another profile; such a claim has no cache row here unless this profile wrote it, so it reads `unknown`;
  - overrides for tests: `CCXP_SESSIONS_DIR` (the registry's own).
- **S5, the decision**: `_tc_reclaim_decide` gets `host_state` as argument 7 and the two alternative windows as arguments 8 and 9 (dead, alive; empty means the base window). `T20261019-187676` also names an argument 7 (`lock_state`); this one is the shared seam, and the lock's states map onto `host_state` values when it lands. `unknown` uses the 12-hour window, `alive` 48, `dead` 1, `gone` none. The existing pre-checks (status, shape, live CI run) run first, so a live CI run on a PR that is not the taker's still wins.
- **Alternatives rejected**:
  - **Put the session suffix inside `claimed_by`**: breaks `_tc_decide` equality (a resumed or restarted session would read its own claim as foreign) and every anchored shape regex; the failure mode is the one-way-door stranding noted at `task_claim.sh:345-356`.
  - **Exclude every PR by the same GitHub login**: one account is shared by all sessions of an owner, so a live holder's PR would stop counting as activity and a live claim would be stolen.
  - **A pid or boot-id clone lock here**: that is `T20261019-187676`; two lock mechanisms is what the task forbids.
  - **A published hostname**: the PII rule of `T20260911-698434`.
- **Interpretations chosen** (owner can overrule):
  - `dead` means the session process is gone (its registry record is dead), not that the work is abandoned: a holder who quits and comes back after more than an hour of no commit and no PR may find the task taken (it then reads `claimed:<by>`);
  - "taker's own PRs" means the claim branch and the calling worktree's branch, not all PRs of the taker;
  - a live same-host session keeps the old 2 days, and a claim from another profile is `unknown` (12 hours), because each profile has its own machine id and registry;
  - the default for unknown liveness is 12 hours, short of the old 2 days as the owner asked; an overnight idle holder of another profile can lose a task with no commit and no PR.

## Test plan

- [ ] Unit (`tests/task_claim.bats`): `_tc_reclaim_decide` rows for `gone`, `dead`, `alive`, `unknown` in hours, with live-run precedence; the 12/1/48/0 thresholds at the edges.
- [ ] Unit: `TASK_CLAIM_STALE_HOURS`, the legacy `TASK_CLAIM_STALE_DAYS` and `--hours`; `_tc_pick_pr_field` skipping own heads; `acquire` writes and `release` and `release-others` clear `claimed_session`.
- [ ] Probe (`tests/task_claim.bats`): `_tc_host_state` against a fixture cache and `CCXP_SESSIONS_DIR`: clone path gone (and an empty parent is not gone), live record by suffix, by alias, by cwd, dead record, no record, caller not registered, no `jq`, foreign machine id.
- [ ] Integration: `reclaimable` end to end on a removed worktree; `reclaim_sweep.sh` frees it; the `--exclude-pr` path with the hours window and `host_state`; `claim-takeover.sh` accepts the new key (`tests/address_pr_claim_takeover.bats`, `tests/reclaim_sweep.bats`).
- [ ] Lint: `lint_tasks.py` accepts `claimed_session`. Full existing suites stay green.

## Done criteria

- [ ] A claim whose clone path is gone is `reclaimable` at once (case 1): `tests/task_claim.bats` "gone host state".
- [ ] A claim whose session is gone is `reclaimable` after the dead window and `live` before it, and a verified-alive holder keeps 48 hours (case 2): `tests/task_claim.bats` "dead host state", "alive host state".
- [ ] The default window is hours and the old variable still works: `_session/task_claim.sh` `_tc_reclaimable` and its bats rows.
- [ ] The taker's own PRs no longer reset the window: `tests/task_claim.bats` own-heads rows.
- [ ] `claimed_session` is written, cleared, linted and accepted by the takeover check: `tests/task_claim.bats`, `tests/address_pr_claim_takeover.bats`, `repo-conventions/scripts/lint_tasks.py:33`.
- [ ] Docs describe the window, the key and the probe: `_session/README.md`, `glossary.md:21`, `ccxp/SKILL.md:116`, `claim/SKILL.md`, `task/verbs/claim.md`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_session/task_claim.sh` | `285-345`, `402`, `420`, `483`, `509`, `608`, `673`, `683`, `742-800` | decision, signals, PR matcher, acquire, release, reclaimable |
| `_session/claimant-cache.sh` | `74-110` | id to clone path lookup the probe reads |
| `_session/reclaim_sweep.sh` | `73-110` | sweep, picks the new verdict up through `reclaimable` |
| `address-pr/scripts/claim-takeover.sh` | `71`, `99-107` | allowed claim keys |
| `repo-conventions/scripts/lint_tasks.py` | `33` | frontmatter allowlist |
| `_session/README.md`, `glossary.md`, `ccxp/SKILL.md`, `claim/SKILL.md`, `task/verbs/claim.md` | n/a | docs |

## Root cause

- **Mechanism**: `_tc_reclaim_decide` knows only git and PR activity (`task_claim.sh:285`); nothing in it asks whether the owner exists. The claimant cache that could answer was made informational on purpose (`T20261012-342180`, `_session/README.md:118`).
- **Git archaeology**: the 2-day window dates from `T20260611-104067` (the claim design), when the only signal on hand was git activity; `T20260622-404636` dropped the open-PR block and made PR `updatedAt` the gate, which is how the taker's own PRs entered the signal. Both were deliberate; neither considered a taker with PRs of its own (assumed from the journals, not re-verified line by line).

## Closed (2026-12-15)

- Shipped in **PR #516** (claim #507, design #509).
  - Met: every done criterion, each by the bats case named under it above (`tests/task_claim_host_state.bats`, `tests/task_claim.bats`, `tests/address_pr_claim_takeover.bats`); the docs are `_session/README.md`, `glossary.md`, `ccxp/SKILL.md`, `task/verbs/claim.md`.
  - `claim/SKILL.md` is a deprecated alias with no window text, so it needed no change.
- Quality regression (shellcheck_info, max_fn_lines, file_loc): `_tc_reclaim_remote_facts` and `_tc_reclaim_decide` carry the new windows, commit-age parsing and probe wiring in the one place that already held the decision, and `task_claim.sh` gained the probe, own-heads and windows helpers; splitting the 1500-line script is a separate task.
- Changes after the independent code review of PR #516: `dead` also needs a heartbeat older than the dead window (a hook can register the wrong pid), an unreadable PR list (in a repo with a hosted origin, ssh aliases included, and also an answer that is not a JSON array) reads as live activity instead of "no PR", windows with a leading zero are decimal, and a session id that does not end in 8 lowercase hex writes no key.
- Not verified here:
  - the real registry on a machine with a removed worktree (the case 1 and 2 repros live in the work repo); the fixtures use real processes and the real `session.sh`, and a real `gh` run of both `reclaimable` paths came back `live` as expected;
  - whether headless (`claude -p`) sessions register in the plugin registry: the SessionStart hook is declared for every session, but a headless holder that does not register reads `unknown` (12 hours), never `dead`.
- Follow-up for the owner: `T20261019-187676` (claimed by another session, not edited) keeps its own lock design; its `stale:*` states map onto the `host_state` argument added here.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): partial, run by hand as the checks above, not through the skill
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr on the PR; six independent design reviews
