---
status: In Progress
estimation: 1
source: work-session report from a consumer repo A (2026-12-16), filed on the owner's "L385 yes"
related: T20261215-363036
description: The 7.16.0 claim step writes claimed_session, which a consumer's pinned older task lint rejects; decide keep-and-document, skip-when-rejected, or fold into claimed_by
type: bug
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261216-857937: `claimed_session` in the claim breaks a consumer's pinned task lint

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

## Design options (to decide in `/drive` Phase 2; recommendation last)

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
- Open for Phase 2: probe default when the lint is found but cannot be loaded (recommend: skip the key); whether `claimed_role` and `claimed_takeover_from` go through the same probe (recommend yes, one helper `_tc_key_allowed <repo> <key>`); whether the lint should also downgrade an unknown `claimed_*` key to a warning (helps only consumers after their next bump).

## Done criteria

- [ ] The reporter's pin is identified (action tag or vendored copy, its allowlist) and the diagnosis above is confirmed or corrected in this file; no write in any Synx repo.
- [ ] `repo-conventions/templates/task.md` lists every tooling-written key (`scheduled`, `iteration`, `claimed_by`, `claimed_role`, `claimed_session`, `claimed_takeover_from`) as runtime, with the one-line meaning of each.
- [ ] `upgrades.md` section 10 (and the next release notes skeleton) carries the upgrade note: consumers with a pinned task lint must bump it to the release that allows the key; no deprecation row (nothing is removed).
- [ ] The claim step stamps `claimed_session` only when the target repo's lint allows it, per the probe above; a repo with a rejecting lint gets a claim that lints clean without it, and a repo with no lint, or a current lint, behaves as today.
- [ ] `claimed_by` is unchanged (format and meaning); `claimed_session` readers (`_tc_host_state`, `address-pr` claim-takeover check) treat an absent key as they do today.
- [ ] Tests and `claude plugin validate .` pass; the change ships through the normal PR gates, release and tag stay the owner's call.

## Test plan

- Unit (`tests/task_claim.bats`, new cases):
  - fixture repo with a vendored `lint_tasks.py` whose `ALLOWED` lacks `claimed_session`: `acquire` writes `claimed_by` and `claimed_role` but no `claimed_session`, and `lint_tasks.py --changed` from that vendored copy exits 0 on the result;
  - same with the current allowlist: key written (existing tests keep passing);
  - no lint found: key written; lint found but unloadable: key skipped, one stderr line;
  - workflow-ref case: a fixture `.github/workflows/lint.yml` naming `lint-tasks@<ref>` with the ref resolved from a local git fixture of this repo (no network in tests);
  - `release` and `acquire` on an already-mine claim keep `claimed_session` absent when it was skipped.
- Regression: replay the reported failure with the 7.15.0 `lint_tasks.py` (`git show ccxp-skills--v7.15.0:repo-conventions/scripts/lint_tasks.py`) as the vendored copy; red before the fix, green after.
- Docs: `python3 repo-conventions/scripts/lint_tasks.py --changed` on this task, and the doc lints from `gcpr` Step 1.5 on the touched markdown.
- Manual, read-only: run the probe against the reporter's repo through an ephemeral clone with no push; record the result in the task, then delete the clone.
