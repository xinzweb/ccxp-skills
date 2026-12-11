---
status: In Progress
estimation: 1
source: this conversation, 2026-10-21 (maintainer triage items k2 + k4, folded into one task)
related: T20261020-231370, T20261020-242723, T20261012-280694, T20261016-278922
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261021-164802: Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching)

## Problem

- **Type**: research
- Two linked pieces of one effort; kept as one task so the review's findings feed the redesign.
- **Part A - bash review of the current implementation**:
  - Scope: `_gh/gh.sh`, `_gh/git.sh`, and the PATH shims in `~/workspace/.bin` (`gh`, `git`) that route into them.
  - Known weakness (**verified by reading `_gh/gh.sh`, `main()`**): `main()` takes the repo slug only from `$PWD`'s `origin` (`_gh_repo_slug`, then `_gh_pick_account "$slug"`). It never looks at `--repo` / `-R`. So `gh -R other/repo ...` run from a clone of a different repo picks the account for the clone's `origin`, which can be the wrong GitHub account for the target repo. Run outside a git repo it dies with "no github 'origin' remote". `grep -n -- '--repo\| -R' _gh/gh.sh _gh/git.sh` returns nothing.
  - Other known fragilities to fold into the review (all already recorded elsewhere): text-parsing of `gh auth status` (T20261012-280694), `awk` still used for cache lookup/rewrite, shim/fake-git recursion hangs in tests (noted in T20261020-231370's stage 2 section).
- **Part B - Go gh/git wrapper redesign**:
  - Stage 1 (opt-in `CCXP_GH_GO=1` binary `ccxp-gh`, additive, bash stays default) is **merged** via PRs #384-#387 under T20261020-231370.
  - The maintainer **REJECTED the stage-2 design** (replace/shim: install under `~/.local/bin`/`~/workspace/.bin`, `argv[0]` mode, bash forwarders, shim removal). That design stays in T20261020-231370 as the record of what was rejected.
  - Wanted instead: redo it as a **separate repo** whose goal is **automatic switching between multiple GitHub accounts, per repo**.
  - Nothing from stage 2 has been installed on the machine; no shims have been removed or replaced.
- Predecessor: T20261020-231370 is the stage-1 predecessor (left as-is, `In Progress`, not edited by this filing; its stage-2 section is superseded by this task). Close or supersede it when this task is designed.

## Open questions (not a design)

- Part A: does the review stop at documenting findings, or also fix the `--repo`/`-R` account-pick bug in bash before the redesign supersedes it?
- Repo: name, owner org (Synx-Data-Labs or personal), public or private, license?
- Switching trigger: per-repo config file, git `origin` owner/host, `--repo`/`-R`/`GH_REPO`, a directory-to-account map, or the current "probe each account's push permission" approach?
- How does the wrapper relate to the existing `~/workspace/.bin` shims and the ~375 references to `_gh/gh.sh`/`_gh/git.sh` in ccxp-skills (keep forwarders, migrate callers, or leave to the new repo)?
- Distribution: build locally, release artifacts, or something else? (The stage-1 options A-D in T20261020-231370 were never chosen; the rejected stage-2 chose local build.)
- Failure behavior when the binary is missing or no account matches: fall through to real `gh`/`git` or fail loudly?
- Should the wired `git` credential helper and `url.insteadOf` rewriting stay, and how is the token kept out of argv?
- What happens to the stage-1 Go code in `_gh/go/` (move to the new repo, keep, or delete) and to `tests/gh-go.bats`?

## Part A review findings (2026-12-11, verified on main)

- **F1 `-R/--repo/GH_REPO` ignored**: confirmed. `main()` uses `$PWD` origin only (`_gh/gh.sh:178`); no flag handling anywhere. Dies outside a repo. Filed as T20261211-106051.
- **F2 shim misses alias-host origins**: `~/workspace/.bin/{gh,git}` route only when origin matches `*github.com*`, so `git@github-<alias>:` clones bypass the wrapper. Filed with F3/F4 as T20261211-329948.
- **F3 global options hide the subcommand**: git shim reads `$1`, so `git -C d push` / `git -c k=v push` bypass; `git.sh` itself ignores `-C` (`_gh/git.sh:70`). Same task.
- **F4 `insteadOf` covers `github.com` only** (`_gh/git.sh:61-63`): on alias-host clones the credential helper is never used. Same task.
- **F5 text parsing** (`_gh/gh.sh:61-87`): still parses `gh auth status` prose, github.com only (no GHES). Pure-bash since T20261012-280694, so the awk bug is closed; the structural fix is `--json hosts` (already in the stage-1 Go code `_gh/go/accounts.go`). No new task: superseded by Part B.
- **F6 `awk` still used** for cache read/rewrite (`_gh/gh.sh:112`, `:154`) despite the gawk lesson at `:65-77`. Low risk (plain `-F'\t'` match, not regex); remove when the picker is replaced. No new task.
- **F7 cache check is weak**: a cached account is accepted if its token exists (`_gh/gh.sh:113`), not if it can still reach the repo; recovery relies on the permission-error retry at `:195`, which fires only for write-shaped errors, so a stale read-only pick on a read command (404 text) is not healed. Observed by reading, not reproduced. Covered by Part B picker design.
- **F8 stderr buffered to the end** (`_gh/gh.sh:189-207`): prompts and `gh run watch` progress on stderr appear only after exit. Stage 2 design already carries the tty-passthrough answer.
- **F9 shim/fake-git recursion in tests**: shim strips its own dir and `ccw-git-*` dirs and has a depth guard (shim `_GIT_SHIM_DEPTH`); bats tests set their own PATH. Mitigated, not eliminated.
- **Counts**: `grep -rhoE '_gh/(gh|git)\.sh'` outside JOURNAL gives 262 on main today (task text says ~375, which included journal/docs).
- Answer to the open question "fix `-R` in bash first?": yes, T20261211-106051 is small and independent; the redesign needs the same slug-resolution rules anyway and can copy its tests.

## Part B design: separate-repo Go tool for per-repo account switching (design only)

Nothing below is created or installed. No GitHub repo, no binary, no shim change has been made.

- **Goal**: pick the right GitHub account per repo automatically, with no global `gh auth switch`, and never worse than plain `gh`/`git` when it cannot decide.
- **Name / owner / visibility / license**: owner decision (O5).
- **Slug resolution order** (shared with F1 fix): `-R/--repo/--repo=`, `GH_REPO`, `origin` of the `-C` dir or `$PWD`, else pass through unchanged.
- **Account selection order**: (1) per-repo override in a config file keyed by `host/owner/repo`; (2) owner-to-account map (`owner` or `host/owner`); (3) directory glob map; (4) current behavior as the default: probe each account's `permissions.push`, prefer write, accept read. Cache results (same TSV format). Triggers 1-3 are deterministic and need no network; 4 is the fallback. Which of these to ship first is owner decision O3.
- **Accounts source**: `gh auth status --json hosts`, parse stdout whatever the exit code, `state == success` only.
- **Token handling**: token only in the child env (`GH_TOKEN`), never argv; `git` mode uses `syscall.Exec`; the credential helper must resolve back to a pass-through path.
- **Failure behavior**: no binary, old gh without `--json`, no match: exec the real `gh`/`git` (a stderr note only with a debug env var). Decision O4 if the owner prefers fail-loud for explicit mode.
- **Distribution**: build locally from the new repo with an install script that self-tests then atomically moves the binary; no committed binaries. Release artifacts only if the owner asks (O6). Installing on this machine stays a manual owner step.
- **Reuse**: stage-1 Go code in `_gh/go/` (`accounts.go`, `picker.go`, `slug.go`, `gitwire.go`) is the starting point, moved by history-preserving copy.
- **Alternatives rejected**: replace-in-place with shims under `~/.local/bin` (already rejected by the owner; PATH order also makes it ineffective); keep bash and add `jq` (adds a tool-drift dependency); depend on go-gh (network dependency for two `exec`s); `gh auth switch` (global mutable state, the original problem).

### Owner decisions needed (not picked here)

- **O1 stage 2 of T20261020-231370: supersede or revive?**
  - Supersede: close the stage-2 section as rejected, point it here, keep stage 1 (`_gh/go/`, opt-in `CCXP_GH_GO=1`) as is until the new repo lands. Consequence: no work on the rejected install/forwarder path; stage 1 stays in this repo as dead-weight until O7 is decided.
  - Revive (edit and ship stage 2): faster per-call speed and no bash hop in this repo, but contradicts the rejection and duplicates the new repo's scope.
- **O2 callers of `_gh/gh.sh` / `_gh/git.sh` (262 refs outside JOURNAL; blocks T20261016-278922)**:
  - Keep `_gh` forwarders: zero caller churn; T20261016-278922's lint then targets bare `gh`/`git` only. Cost: bash stays in the path.
  - Migrate callers to bare `gh`/`git` once the new tool is installed: removes the wrappers, but breaks any machine (and CI) without the shims; large mechanical diff.
  - Leave to the new repo: this repo's skills keep calling `_gh/*.sh` unchanged, and the new repo ships its own compatible entry points. Cost: two implementations until retired.
- **O3 trigger set to ship first**: config file only; config + owner map; or all four incl. directory globs.
- **O4 explicit-mode failure**: pass through to the real binary, or fail loudly.
- **O5 new repo**: name, org (Synx-Data-Labs or personal), visibility, license. Creating it needs the owner's accounts.
- **O6 distribution**: local build only, or release artifacts.
- **O7 stage-1 Go code and `tests/gh-go.bats`**: move to the new repo and delete here, keep here, or delete.

## Done criteria

- [x] Part A findings written up (file:line evidence), including the `--repo`/`-R` account-pick case: "Part A review findings" above.
- [ ] Open questions above answered by the maintainer; design doc produced via `/drive` Phase 2.
- [ ] Decision recorded on T20261020-231370 (closed or superseded) with a pointer here.
- [ ] New repo created and implemented per the design (separate follow-up tasks once designed).
