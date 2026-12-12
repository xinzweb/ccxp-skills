---
status: Done
estimation: 2
depends_on: [T20261212-150481]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 6/7: job prompts, job-launch and persona
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-295745: per-session isolation 6/7: job prompts, job-launch and persona

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 6 and sections 2 and 7. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `CCXP_LEDGER_FILE` in the start/finish lines, `job-launch.sh` always forwards `CCXP_SESSION` and `CCXP_LEDGER_FILE` and names jobs `<label>.j<job>-...`, `reconcile --alive-from-agents` label match, `Ledger:` footer via `file --md`.
- Persona (`agent-pairing/assets/ccxp-agent.md`) edits go in their OWN separate PR left open for the owner's approval; never merged by an agent, never mixed into the merged PR.
- Depends on: sub-task 2 (T20261212-150481).

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Closed (2026-12-12)

- Shipped in the implementation PR that closes this task (claim PR #326). Related bats files pass locally; CI checks gate the merge.
- **What changed (non-persona half):**
  - `agent-pairing/scripts/job-launch.sh`: with isolation on, names the job `<label>.j<job>-<slug>` and always forwards `CCXP_SESSION` and `CCXP_LEDGER_FILE` (this session's label and ledger path) through the 0600 settings env; flag off, names and env stay as before (forwarded only when already set).
  - `ledger.sh reconcile --alive-from-agents` counts only this slot's `<label>.j<N>-` jobs; plain `j<N>-` names count for the migrated slot only (`CCXP_LEGACY_JOB_SLOT`, default `ccxp-skills`). New `ledger.sh job-slot` and `agent-pairing/scripts/job-names.jq` hold the one matching rule, also used by `job-status.sh` and `job-resume.sh`.
  - Docs: `agent-pairing/bg-jobs.md`, `agent-pairing/hud-ledger.md`, `hud/scripts/ledger.md`. Tests: `tests/agent_pairing_job_slots.bats` (scratch dirs, fake `claude` shim).
- **Persona change is NOT in this PR.** The start/finish lines carrying `CCXP_LEDGER_FILE=<abs path>` and the `Ledger:` footer via `bash "$L" file --md` are the separate open PR #327 (`agent-pairing/assets/ccxp-agent.md`). **The owner must review and merge #327**; no version bump and no persona refresh were done.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the numbers come from `hud/scripts/ledger.sh`, already a very large single-dispatcher file; this change adds one small function there (`ledger-job-slot`, about 10 lines) and a jq include in `ledger-native-alive`, and the probe measures the touched file as a whole, so the delta reflects the file's existing size, not new complexity.
- Sub-task 7 (bus on slots) note: the label-qualified job name is `<slot>.j<N>-`, and `ledger.sh job-slot` prints the slot name; notes that mention jobs should use `<label>:<ref>`.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0 code-class (tests written with the change, `tests/agent_pairing_job_slots.bats`)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats files re-run before the PR and /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one test failure traced directly (stderr merged into `run` output)
- Receiving code review (`superpowers:receiving-code-review`): see PR review comment (independent reviewer)
