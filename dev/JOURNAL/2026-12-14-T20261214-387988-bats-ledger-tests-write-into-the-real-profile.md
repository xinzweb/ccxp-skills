---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-106261 (running the bats files from inside an agent session)
related: [T20261214-106261]
description: The ledger bats tests write fixture decisions and authorizations into the running session's profile
claimed_by:
claimed_role:
---

# T20261214-387988: bats ledger tests write into the real profile

## TLDR

- `tests/ledger.bats` and `tests/agent_pairing.bats` set only `CCXP_LEDGER_FILE`; under an isolated profile the decisions log and authorization list they write are the real ones.
- Fix in one place: `tests/test_helper.bash` gives every test a scratch `HOME` and profile and unsets the variables that redirect profile files.
- Every `.bats` file loads that helper; a test fails on a file that does not.
- A test runs the two offending files under a decoy isolated profile and fails on any change to it.

## Problem

- `tests/agent_pairing.bats` and `tests/ledger.bats` set only `CCXP_LEDGER_FILE` (`tests/ledger.bats:8`).
  - When `CLAUDE_CONFIG_DIR` names a profile that has `ccxp-sessions/.isolation`, `ledger-shared-dir` (`hud/scripts/ledger.sh:170`) puts the decisions log (`hud/scripts/ledger.sh:767`) and the authorization list (`hud/scripts/ledger.sh:1164`) in that profile, not next to the test ledger.
- A run from inside an agent session then adds fixture decisions to the real log and sets fixture authorizations to `yes` (`tagging`, `my_custom`, `customer_visible_posts`, `pushing_artifacts`, `github_issues_update_close`, `gitlab_issues_update_close`), which agents read as owner rules.
- It also changes existing entries: `tests/ledger.bats` runs `decision retire d1` and `d2`, `decision supersede d1` / `d2`, `decision enforce d9` and `authz set <key> no` against whatever holds those refs and keys, so a cleanup has to restore entries, not only remove added ones.
- Reproduced 2026-12-14 (verified, at `8574f867`): each tracked `.bats` file run on its own with a decoy isolated profile and a decoy `HOME`, comparing checksums before and after.
  - 18 of the 229 files wrote into the decoy profile, so the problem is wider than the two named:
    - decisions log and authorization list: `ledger.bats`, `agent_pairing.bats` (both files), `ledger_threads.bats` (the rendered decisions `.md`);
    - claimant identity and claimant cache (`state/`, `ccxp/claimants.tsv`): `autopilot_state`, `epic`, `reclaim_sweep`, `todo-deps`, `todo-next`;
    - identity files and HUD caches (`state/hud-*`): `hud_behind`, `hud_ci`, `hud_issues`, `hud_kpi`, `hud_nightly`, `hud_queue_hwm`, `hud_queue_source`, `hud_rca`, `hud_redci`, `hud_version`.
  - The first group is the harmful one (read as owner rules); the others add or refresh state files.

## Context

- `tests/test_helper.bash` is the one file the suite shares (T20261016-316464); 201 of 229 `.bats` files load it, 28 do not.
- CI runs the files in 4 shards through `.github/scripts/run-bats.sh`; a developer or agent also runs single files with plain `bats`, which is the path that leaked.
- `CLAUDE_CONFIG_DIR` wins in `_session/profile-dir.sh:27`; unset, the profile is `$HOME/.claude` (`_session/profile-dir.sh:37`).

## Root cause

- Introduced in `4823ad4e` (2026-12-12, T20261212-150481): with isolation on, decisions and authorizations moved from "next to the ledger" to the profile directory.
- That move is deliberate (a slot ledger must not split the profile-wide files per session). The oversight is in the tests: `CCXP_LEDGER_FILE` alone stopped being a sandbox and no shared profile sandbox existed.

## Solution

- `tests/test_helper.bash`, at load time (so `setup_file`, `setup` and every test see it):
  - unset every `CCXP_*`, `AUTOPILOT_*`, `CLAIMANT_*`, `HUD_*` and `LAST_INPUT_*` variable except `CCXP_LOCK_WAIT_SCALE` (set by the CI runner), plus `CLAUDE_DIR` and `CLAUDE_ENV_FILE`; this covers `CCXP_PROFILE_DIR`, `CCXP_DECISIONS_FILE`, `CCXP_AUTHZ_FILE` and `CCXP_SESSIONS_DIR`;
  - create and export a `HOME` per test under `BATS_RUN_TMPDIR` (`profiles/<BATS_SUITE_TEST_NUMBER>`, unique across the files of a run; `setup_file` has no test number and gets `profiles/file-<file name>`), with `CLAUDE_CONFIG_DIR=$HOME/.claude`, keeping the npm cache where it was.
- Every `.bats` file loads the helper; `_docs/` and `_slack/` files use `load ../tests/test_helper`.
- A test that drops `CLAUDE_CONFIG_DIR` (as `tests/terms.bats` and the `env -i` case of `tests/ipm_iteration_drain_check.bats` do) lands in the sandbox `HOME`, so no file needs its own guard.
- New `tests/profile_sandbox.bats` holds the proof.

Alternatives rejected:

- `setup_suite.bash`: bats reads it from the first file's directory only, so `_docs/` and `_slack/` need copies and a mixed run silently skips them.
- Setting the sandbox in `run-bats.sh` or the CI workflow: a plain `bats tests/ledger.bats` from a session, the path that leaked, stays unprotected.
- Fixing only the two files: the next file that writes a profile file has the same bug.
- Making `ledger.sh` follow `CCXP_LEDGER_FILE` again: undoes the deliberate rule in `4823ad4e`.
- Setting `CLAUDE_CONFIG_DIR` only: a test that unsets it falls back to the real `$HOME/.claude`, which only a per-file rule would catch (design review of PR 435).

## Repo file references

| File | Role |
|---|---|
| `tests/test_helper.bash` | the shared place for the sandbox |
| `tests/profile_sandbox.bats` | new: the proof |
| `tests/ledger.bats`, `tests/agent_pairing.bats` | the two files that wrote into the profile |
| `hud/scripts/ledger.sh:170` | why they wrote there (unchanged) |

## Test plan

- [x] `tests/profile_sandbox.bats`: every tracked `.bats` file loads `test_helper`.
- [x] `tests/profile_sandbox.bats`: a run of `ledger.bats` and `agent_pairing.bats` started under a decoy isolated profile exits 0 and leaves the decoy byte-identical; it is red before the helper change.
- [x] `tests/profile_sandbox.bats`: variables that redirect profile files are unset and `HOME` and `CLAUDE_CONFIG_DIR` are under the bats temp directory, whatever the caller exported.
- [x] Every tracked `.bats` file run under its own decoy profile and decoy `HOME`: no decoy changes.
- [x] CI: all 4 bats shards green.

## Done criteria

- [x] Every bats file runs against a scratch profile, set in one shared place: `tests/profile_sandbox.bats` ("every bats file loads test_helper", "the sandbox overrides what the caller exported").
- [x] A test proves that a run started under an isolated profile leaves it unchanged: `tests/profile_sandbox.bats` ("a run under an isolated profile leaves it unchanged").
- Out of scope: removing or restoring entries already written to a profile (the owner's call).

## Closed (2026-12-14)

- Shipped in PR #437 (design PR #435, claim PR #434). All 11 checks green on `da4120f4`; the proof test passes on `main`.
- Met: every bats file runs against a scratch profile set in `tests/test_helper.bash`; `tests/profile_sandbox.bats` fails when a run changes a decoy isolated profile (red with the old helper) or a file skips the helper.
- Verified locally: all 230 bats files, each under its own decoy profile and `HOME`, 4347 ok, 0 not ok, no decoy profile changed (with `~/workspace/.bin` removed from `PATH`).
- Changes beyond the design:
  - the helper also unsets `XDG_CONFIG_HOME` and `XDG_STATE_HOME`;
  - `tests/rm_guard_hook.bats` sets a `HOME` outside temp dirs, because the sandbox `HOME` is under `/tmp` on Linux.
- Not done, the owner's call: removing or restoring the fixture entries already written to a real profile (the refs and keys are listed under Problem).
- Follow-up: T20261214-184374 (gh and git bats files hang under the installed PATH shims).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, the skill was not loaded; the proof test was run red against the old helper, then green
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, not loaded; findings fixed, or left with the reason in the PR comment
