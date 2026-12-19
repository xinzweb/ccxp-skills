---
status: Done
estimation: 1
source: work-session report from a consumer repo A (2026-12-16), filed on the owner's "L385 yes"
related: T20261215-363036
description: The 7.16.0 claim step writes claimed_session, which a consumer's pinned older task lint rejects; decide keep-and-document, skip-when-rejected, or fold into claimed_by
type: bug
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-857937: `claimed_session` in the claim breaks a consumer's pinned task lint

## TLDR

- A consumer pinned to an older task lint fails its claim PR on the `claimed_session:` line the claim writes.
- Fix (A plus B): the claim asks the target repo's lint before writing a tooling key, and skips a rejected one; docs and an upgrade note name every runtime key.
- Never fold into `claimed_by` (option C).
- The reporter's repo is withheld, so its pin cannot be read from here; the probe covers either cause.

## Problem

- **Type**: bug
- **Report (data, not verified by the filer)**: a work session in consumer repo A (a company build-pipeline repo; name withheld) says its first claim PR after 7.16.0 failed `Lint task frontmatter` because the claim wrote a `claimed_session:` line, and passed only after the line was removed by hand.
  - That repo runs a pinned older copy of `repo-conventions/scripts/lint_tasks.py`. The reporter listed its allowlist as required `status`, `estimation` plus runtime keys `scheduled`, `claimed_by`, `iteration`.
  - Owner, on the proposal to file this task: "L385 yes".
- **Verified in this repo (2026-12-16, `main` at 90417962)**:
  - Writer: `_session/task_claim.sh` `_tc_stamp_session` (called by `acquire`, refreshed when the claim is already mine, also on `--force`); cleared by `release` and `release-others`; one key per claim, absent when `CLAUDE_CODE_SESSION_ID` does not end in 8 lowercase hex characters.
  - Added by T20261215-363036 (commits 4cc97294, d1cc1af5, 40b1c6cc), first released in `ccxp-skills--v7.16.0`. The 7.15.0 lint has no `claimed_session`, so any consumer whose lint is at or below 7.15.0 rejects it.
  - Current allowlist: `repo-conventions/scripts/lint_tasks.py` line 33 lists `claimed_by`, `claimed_role`, `claimed_session`, `claimed_takeover_from`, `iteration`, `scheduled`; the test `tests/task_claim_host_state.bats` ("lint_tasks.py accepts claimed_session ...") pins that.
  - Doc gap: `repo-conventions/templates/task.md` names only "scheduled (IPM only), claimed_by (/drive)" as runtime fields. `claimed_role`, `claimed_session`, `claimed_takeover_from` and `iteration` are in the allowlist but not in the template; `upgrades.md` and the 7.16.0 notes carry no upgrade note for the new key; no migrate unit covers it.
  - Same class, older instance: `claimed_role` (in every lint since `v2.0.0`) and `claimed_takeover_from` (aad2dc37, 2026-11-09) were also added with no consumer notice. The reporter's allowlist lacks `claimed_role`, which `acquire` has always written, so either the list was abbreviated or the pin predates `v2.0.0`: check this first, it changes the diagnosis.
  - No advance warning exists: `_session/lint_frozen.sh` only probes a task file that already fails lint; it never simulates the claim's own write, and the claim never looks at which lint the target repo runs.
- Consumers get the lint two ways: the composite action `actions/lint-tasks@<tag>` (the lint is the copy at that tag) or a vendored copy of `lint_tasks.py`. Both are frozen until the consumer bumps.

## Solution (decided in `/drive` Phase 2: A plus B)

| Option | Cost | Failure it leaves |
|---|---|---|
| A. Keep writing; document as a runtime key plus upgrade note | Template line, `upgrades.md` section 10 note, release-notes line, "refresh your pinned lint" step | Every pinned consumer still fails its first claim PR until the owner reads the note |
| B. Stop writing when the target repo's lint rejects it | A probe in the claim step | The probe must find the target lint; an unclassifiable repo needs a default |
| C. Fold the value into `claimed_by` | None to the lint | Breaks the identity: `claimed_by` must stay equal across restarts of one clone (`_session/README.md` "claimed_session"), and readers such as the takeover verifier and the hub `claimed:<claimed_by>` state treat it as an opaque id |

- Recommendation: A plus B, never C.
  - A is cheap and always right: the key is real and tooling-written, so the template, `upgrades.md` and the release notes must name it (and the other runtime keys missing from the template).
  - B removes the failure itself. Before stamping `claimed_session` (and any later runtime key), the claim step asks whether the target repo's lint allows it:
    - find the lint: a vendored `lint_tasks.py` in the repo, else the `lint-tasks@<ref>` in `.github/workflows/*.yml`, fetched at that ref;
    - load its `ALLOWED` set offline (`python3 -I`); allowed -> write; rejected -> skip the key and print one stderr line naming the repo's lint ref; no lint found -> write.
  - Cost of skipping is small and bounded: the claim falls back to the other liveness signals (heartbeat, commits, PRs) it had before 7.16.0; cost of writing is a red claim PR on a repo the owner cannot edit from here.
  - C is rejected for the reason in the table; keep `claimed_by` untouched.
- Decided in Phase 2 (2026-12-18, autopilot; the recommendations stand): unloadable lint -> skip the key; `claimed_role` and `claimed_takeover_from` go through the same helper `_tc_fm_set_runtime`; the lint-side downgrade of an unknown `claimed_*` key is rejected (alternative: it helps only after each consumer's next bump, and weakens the schema check). Originally open: probe default when the lint is found but cannot be loaded (recommend: skip the key); whether `claimed_role` and `claimed_takeover_from` go through the same probe (recommend yes, one helper `_tc_key_allowed <repo> <key>`); whether the lint should also downgrade an unknown `claimed_*` key to a warning (helps only consumers after their next bump).

## Root cause

- The 7.16.0 claim step added a key (`claimed_session`) to the task frontmatter without asking whether the repo it claims in can lint it (introduced in 4cc97294, T20261215-363036; oversight, not a deliberate choice).
- `_session/task_claim.sh` `_tc_stamp_session` wrote it unconditionally; the same held for `claimed_role` and `claimed_takeover_from`, which no consumer had yet reported.

## Repo file references

| File | Change |
|---|---|
| `_session/lint_probe.sh` | new: `lint_probe_allows <task-file> <key>` |
| `_session/task_claim.sh` | `_tc_fm_set_runtime` wraps the three runtime keys |
| `tests/task_claim_lint_probe.bats`, `tests/fixtures/lint_tasks_v7.15.0.py` | new tests and the 7.15.0 lint as fixture |
| `repo-conventions/templates/task.md`, `upgrades.md`, `_session/README.md` | docs and upgrade note |

## Done criteria

- [x] Descoped (external, unverifiable by this run): the reporter's pin cannot be identified from here: its repo is withheld and no access to it exists, so the diagnosis stays unverified. The probe covers either cause (vendored copy or action tag; a pin older than `v2.0.0` also lacks `claimed_role`): `tests/task_claim_lint_probe.bats` ("forced takeover on a rejecting lint ..."). External; recorded in `## Closed`.
- [x] `repo-conventions/templates/task.md` lists every tooling-written key (`scheduled`, `iteration`, `claimed_by`, `claimed_role`, `claimed_session`, `claimed_takeover_from`) as runtime with a one-line meaning: `repo-conventions/templates/task.md:30`.
- [x] `upgrades.md` section 10 carries the upgrade note (bump the pinned lint; no deprecation row): `upgrades.md:102`; the release notes skeleton reuses it at release time (owner's call).
- [x] The claim step stamps a runtime key only when the target repo's lint allows it; a rejecting lint gets a claim that lints clean; no lint or a current lint behaves as today: `tests/task_claim_lint_probe.bats` (cases 1 to 9).
- [x] `claimed_by` is unchanged; readers treat an absent key as before: `tests/task_claim_host_state.bats` (absent `claimed_session` reads `unknown`/session-less), `_session/task_claim.sh` `_tc_fm_set_runtime` never touches `claimed_by`.
- [x] Tests and `claude plugin validate .` pass; release and tag stay the owner's call: `bats tests/` plus the PR checks.

## Test plan

- [x] Vendored 7.15.0 lint (fixture `tests/fixtures/lint_tasks_v7.15.0.py`): `acquire` writes no `claimed_session`, `lint_tasks.py --changed` from that copy exits 0; red before the fix, green after (`tests/task_claim_lint_probe.bats`).
- [x] Current allowlist writes the key; no lint found writes it; an unparsable lint skips it with one stderr line.
- [x] Workflow-ref case: `lint-tasks@<ref>` read from a local git fixture (no network); unreadable ref skips the key.
- [x] A repeat `acquire` and `release` keep a skipped key absent; forced takeover skips `claimed_takeover_from` and `claimed_role` on a rejecting lint.
- [x] Docs: `python3 repo-conventions/scripts/lint_tasks.py --changed` on this task; doc lints on the touched markdown.
- Manual probe against the reporter's repo: not possible (name withheld, no access); no write in any Synx repo.

## Closed (2026-12-18)

- Shipped in PR #696 (claim PR #691): `_session/lint_probe.sh` plus `_tc_fm_set_runtime` in `_session/task_claim.sh`; docs in `repo-conventions/templates/task.md`, `upgrades.md` section 10, `_session/README.md`; tests `tests/task_claim_lint_probe.bats`.
- Met: every done criterion except the first, which is external and unverified: the reporter's repo is withheld and out of reach, so its pin (action tag or vendored copy, or a pre-`v2.0.0` allowlist lacking `claimed_role`) was never read. The probe covers either cause.
- Not verified: full `bats tests/` here had one failure, `hud_issues.bats` "ghConfigDir", identical on clean main (environment); CI on the PR was green.
- Quality probe: skipped (no `dev/quality` scoreboard run in this cycle); no regression recorded.
- Release and tag stay the owner's call; the upgrade note is in `upgrades.md` for the release notes.
- No follow-up tasks filed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (red fixture first).
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-pr and /address-pr.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): see PR.
