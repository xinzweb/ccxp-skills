---
status: Done
estimation: 1
source: Split of T20261213-371253 at drive time (phase 1, part A); owner decisions d100000033 and d100000034
description: /repo switch becomes a soft switch - allowed only within one CLAUDE_CONFIG_DIR and one GitHub account, refused otherwise with the ccx --anchor command; glossary terms
related: T20261213-371253
type: feature
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261214-664125: /repo switch is a soft switch (same profile and GitHub account only)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: `/repo switch` re-points lookups at any registered repo, including one that uses another `CLAUDE_CONFIG_DIR` or GitHub account, where later work would run under the wrong identity.
- **Solution**: a soft switch gate (profile same AND gh account same), a new `repo-account.sh`, one shared `GH_CONFIG_DIR` resolver for the HUD and the gate, a refusal that prints `cd <path> && ccx --anchor <anchor>`, and the glossary terms. Part A of phase 1 of T20261213-371253.

## Problem

- Today `repos-switch` writes the pointer for any resolvable repo with no identity check (`_repos/repos.sh:563-601`); `agent-pairing/scripts/repo-profile.sh` exists but nothing calls it from the switch.
- Owner: "only keep /repo switch as soft, ... and refuse to switch a repo that can use different CLAUDE_CONFIG_DIR and Github account" (d100000033).
- Evidence the gh account side has no shared resolver: the only `GH_CONFIG_DIR`-from-`.envrc` code is `sl-gh-config-dir-from-envrc` and `sl-gh-config-dir` in `hud/scripts/hud-lib.sh:136-170`, private to the HUD.

## Context

- Parent task T20261213-371253 carries the whole design; this part is section 1 of its Phase 1 plus the glossary entries. Sibling parts: autopilot binding (T20261214-213302), state by slug (T20261214-220182), `/task` (T20261214-100864), `/drive` (T20261214-565295).
- The profile check exists: `repo-profile.sh <path>` prints `same|other|unknown <dir>` (`agent-pairing/scripts/repo-profile.sh:44-57`), tested by `tests/repo_profile.bats`.
- No member-repo or `dev/HUB.md` gate exists in `repos-switch`, and none is to be added (d100000033, verified by reading `_repos/repos.sh:563-601`).
- Dropped by the owner, nothing carried: a profile-check question at switch, a member-repo gate.

## Solution

- **Shared resolver**: move `sl-gh-config-dir-from-envrc` and `sl-gh-config-dir` out of `hud/scripts/hud-lib.sh` into `_repos/gh-config.sh` (sourceable, function-wrapped); the HUD sources it and keeps its `sl-*` names as thin wrappers so no HUD caller changes.
- **`repo-account.sh <path>`** (`agent-pairing/scripts/`, beside `repo-profile.sh`): prints `same|other|unknown <dir>`, no network.
  - Target side: `direnv exec <path> printenv GH_CONFIG_DIR` (2 s timeout), else the `.envrc` parse with its `source_up` chain.
  - Session side: the session's `GH_CONFIG_DIR` environment value, else the same resolution from the session cwd.
  - Normalise `~`, `$HOME`, trailing `/`; no assignment anywhere means the gh default `$HOME/.config/gh`; an unresolvable value (`$VAR`, command substitution) is `unknown`.
- **Gate in `repos-switch`**: after the target resolves and before `active-set`, run both checks. Anything but `same`+`same` is refused, nothing written (pointer file and `active_repo`), exit 7 (new), message `soft switch refused: <name> uses a different CLAUDE_CONFIG_DIR or GitHub account (profile: <x>, gh account: <y>); open it yourself: cd <path> && ccx --anchor <anchor>`.
  - `<anchor>`: repo folder name lowercased, characters outside `[a-z0-9-]` turned into `-`, at most 32 (the `setup-ccx` plugin-name rule).
  - The cwd repo, `-`, `--clear` and `--reset` stay always allowed (they cross nothing).
  - Test overrides: `CCXP_REPO_PROFILE_SH` and `CCXP_REPO_ACCOUNT_SH` point the gate at fixtures.
- **Glossary** (`glossary.md`, new `## Repos & sessions`): active repo, autopilot binding, hard switch (deferred), soft switch, target repo (with the `target-repo:` frontmatter note), one sentence each, sorted.
- **Docs**: `repo/SKILL.md` (soft switch rules and exit 7; its cwd-only wording for mutating verbs stays until the `/task` and `/drive` parts land), `_repos/README.md` (surface, new files).
- **Alternatives rejected**:
  - Gate on profile only: a repo in the same profile with another gh account would still run `gh` as the wrong user; the owner asked for both.
  - Treat `unknown` as allowed: fails open on a repo we cannot classify; the owner chose the safe side.
  - Keep the resolvers in `hud-lib.sh` and source the HUD from the gate: the gate would depend on HUD-only code and a 800-line file; one home under `_repos/` follows the `dev/guidelines.md` Multi-repo rule (one home for a rule).

## Root cause

- The pointer was introduced as a read-only convenience (T20261209-117117) when all repos shared one profile and account ("Every repo is assumed to belong to the same org and GitHub account", `repo/SKILL.md:56`); the owner's later multi-account setup (d98, d100000033) made that assumption false and nothing was gated: an oversight of the original assumption, not a deliberate decision.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_repos/repos.sh` | `563-601` | `repos-switch`: where the gate goes |
| `agent-pairing/scripts/repo-profile.sh` | `1-59` | profile check, model for `repo-account.sh` |
| `hud/scripts/hud-lib.sh` | `132-170` | the two resolvers to move |
| `_repos/README.md`, `repo/SKILL.md` | `switch` sections | docs |
| `glossary.md` | whole | new section |
| `tests/repo_profile.bats`, `tests/repos.bats`, `tests/hud_lib.bats` | n/a | existing tests to extend and keep green |

## Test plan

- [x] `tests/repo_account.bats` (new): same dir is `same`; different dir `other`; no assignment on both sides `same`; `$VAR`/command substitution `unknown`; `source_up` chain; session `GH_CONFIG_DIR` env wins; direnv absent falls back to the parse.
- [x] `tests/repos.bats`: soft switch matrix (profile same/other/unknown x account same/other/unknown, via the override scripts): only same+same switches; refusal text carries `cd <path> && ccx --anchor <anchor>` (uppercase, spaces, over 32 characters); refusal writes neither pointer nor `active_repo`; `-`/`--clear`/cwd repo pass; no `dev/HUB.md` read anywhere.
- [x] `tests/hud_lib.bats` and the existing HUD tests stay green after the resolver move.
- [x] Doc guards: `repo/SKILL.md` and `glossary.md` carry the new terms.

## Done criteria

- [x] Soft switch to a same-profile same-account repo works; `other` or `unknown` on either check is refused and writes nothing: `tests/repos.bats` matrix.
- [x] Refusal prints `cd <path> && ccx --anchor <anchor>` with a valid anchor: `tests/repos.bats` anchor cases.
- [x] `repo-account.sh` prints `same|other|unknown` with the stated rules: `tests/repo_account.bats`.
- [x] One shared resolver file used by the HUD and `repo-account.sh`: `_repos/gh-config.sh`, `tests/hud_lib.bats`.
- [x] Glossary has the five terms: `glossary.md` `## Repos & sessions`, doc guard in `tests/repos.bats`.
- [x] No `dev/HUB.md` or member-repo check in the switch path: `tests/repos.bats` (grep guard on `_repos/repos.sh`).

## Closed (2026-12-14)

- Shipped in the PR that adds `_repos/gh-config.sh`, `agent-pairing/scripts/repo-account.sh`, the `repos-soft-switch-gate` in `_repos/repos.sh` (exit 7) and the docs; claim PR #406, split PR #404.
- Design approved in-conversation 2026-12-14 (owner decisions d100000033 and d100000034, parent T20261213-371253); design-score 100.
- Met: all six done criteria (tests `tests/repo_account.bats`, `tests/repos.bats` soft switch section, HUD tests green after the resolver move).
- The glossary section `## Repos & sessions` already existed (added with the parent task); this part only reworded its "Planned" note.
- Quality probe: 14 files, no new shellcheck findings in the new files.
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe scores whole touched files; `hud/scripts/hud-lib.sh` (SC2066, SC2010, SC2086, SC2016) and `tests/test_helper.bash` (SC2016) carry findings that predate this change, and `_repos/repos.sh` grew by the new gate functions; `_repos/gh-config.sh` and `repo-account.sh` are shellcheck clean.
- Review round 1 (independent agent) fixed before merge: the printed `cd <path>` is shell-quoted (`printf %q`); an `.envrc` the parse cannot read (`export A=1 GH_CONFIG_DIR=x`, `source_env`, `dotenv`, `eval`) is `unknown`, so the gate fails closed; tests now run the real `repo-profile.sh` and `repo-account.sh` through the default path.
- Follow-ups: none filed; parts B to E of T20261213-371253 continue.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class (tests written red first for `repo-account.sh` and the gate)
- Verification (`ccxp-skills:verification-before-completion`): yes, per-criterion evidence run in Phase 3.6
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
