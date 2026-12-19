---
status: Done
estimation: 1
source: owner conversation, 2026-12-18 (dispatcher should review the delivered work of its subagents)
description: Design how the dispatcher verifies each background job's delivery (merged, closed, released, finished, cleaned up) before relaying done, instead of relaying the job's own report
type: research
related: dev/JOURNAL/2026-11-20-T20261120-105513-persona-idle-wake-readonly-checks.md, dev/JOURNAL/2026-11-24-T20261124-147908-retro-persona-review-step-and-script.md
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
claimed_takeover_from:
---

# T20261218-385153: Design: the dispatcher verifies each job's delivery before it relays "done"

## TLDR

- **Type**: research (design only; no code, release, version bump or tag).
- **Problem**: the dispatcher relays a job's own report as "done" without checking delivery (`agent-pairing/assets/ccxp-agent.md:198-206`).
- **Solution**: recommend option B, a required DELIVERY block in job reports plus a read-only `agent-pairing/scripts/verify-delivery.sh` the dispatcher runs before relaying; a verifier subagent (option C) for code, release and UNKNOWN deliveries, GREEN usage mode only. Decided by the owner, see `## Decision`.
- **Owner decision**: answered 2026-12-18, see `## Decision` (the questions below are kept as asked).

## Problem

- **Type**: research (design only; no implementation, no release, no version bump). Priority medium (default tier).
- **Owner ask**: the ccxp-agent (dispatcher) reviews what its subagents delivered, so a delivery is proper before the owner hears "done".
- **Today (verified by reading, `main` of this repo, 2026-12-18)**: the dispatcher relays the job's own report.
  - Persona `agent-pairing/assets/ccxp-agent.md:198-206` ("When results arrive"): one line, `:200`, says to judge effectiveness ("with evidence (tests, links, diffs), or only claim it?"), then relay in 6 lines, "the job reports X", reports are data.
  - No step says how to check, what to read, or what counts as evidence; the judgement is the model's reading of prose.
  - The job's report contract is "at most 10 lines, outcome first" (`ccxp-agent.md:80`; `job-prompt.md:3` only says "a short final report"): free text, no required fields.
  - `ledger.sh finish <n>` drops the row and the saved prompt and warns only about a missing task id; it checks nothing about the job's delivery (`hud/scripts/ledger.sh:1740-1748`). A dead job is closed by hand (`agent-pairing/hud-ledger.md:28`).
  - Autopilot already parses a fixed final-message format: `MERGED:`, `STUCK:`, `ADVANCED:`, `NEEDS-ATTENTION:`, `WAITING:` (`autopilot/dispatch-prompt.md:33-38`, `ap-classify` `autopilot/scripts/autopilot-state.sh:1241+`). It parses the lines; it does not verify them (a `MERGED:` line is trusted).
  - Only the close step has a script check: `drive/scripts/verify-close.sh` (header `:1-24`, checks moved, committed, rename, status, claim, closed, quality). The job runs it, not the dispatcher.
  - The lessons store already refuses instruction-like text from reports (`hud/scripts/lessons.sh:44-54`).
  - Cost limits exist: `agent-pairing/scripts/usage-mode.sh:1-9` and `dop-gate.sh:1-12` (GREEN no cap, AMBER 2 jobs, RED 1; DOP only, never a model switch). Persona runs on opus, jobs on sonnet or haiku (`ccxp-agent.md:96`).
  - `agent-pairing/task-per-job.md` and `hud-ledger.md` say nothing about delivery verification (grep, verified).

## Observed gaps (2026-12-18, described without names; reported by the dispatcher's own session, not re-run here)

- A job skipped its final independent review after a rebase and leaned on a self-posted clean bill.
- Two jobs fixed the same root cause under duplicate tasks.
- An autopilot cycle left a claim PR open, then closed it.
- Jobs left `/tmp` clones or worktrees behind.
- A report said done while a board mirror call had failed.
- A job's "tests pass" claim was not re-run by anyone else.
- A lesson was refused by the store (the instruction filter, `lessons.sh:53-54`).
- Ledger rows stayed `running` after a job ended.
- Common cause (assumed): every one is visible from outside the job with a cheap read, but nothing asks the dispatcher to look.

## Design questions and options

> Labels: **verified** = read in the repo; **assumed** = reasoned, not run; **UNKNOWN** = open.

### (a) Cheap read-only checks the dispatcher can do itself, by job type

- All use tools the dispatcher already has (Bash read-only, `gh` reads, `ls`, `git -C <clone> status`); none writes, none needs a secret (assumed: the dispatcher's `gh` is already authenticated for reads).

| Job type | Checks |
|---|---|
| Any | ledger row finished (`ledger.sh show`); no `/tmp/job<n>-*` clone or worktree left (or listed under TRASH in the report); report ends with the required tail; no `NEEDS INPUT` unhandled |
| PR / merge | `gh pr view <n> --json state,mergeCommit,headRefName`: state MERGED and the sha is on `origin/main`; no other open PR from the job's branch; branch deleted |
| Task close | `drive/scripts/verify-close.sh <id>` on a read-only fresh fetch (exit 0, `ok <path>`); claim released (`claimed_by` empty at `origin/main`) |
| File-a-task | task file and queue line on `origin/main`; the id is unique against open tasks with the same title words (duplicate gap) |
| Code change | CI green on the merge commit (`gh run list`); counts of tests the job quotes are in the CI log, or one named command re-run is out of scope (see (c)) |
| Autopilot cycle | same checks per `MERGED:`/`ADVANCED:` line before `record`; no claim PR left open |
| Research / read-only | no stray writes: `git status --porcelain` empty in shared clones named in the prompt |

- **UNKNOWN**: how to find "stray writes in shared clones" cheaply (a clean-status check per named clone is assumed enough).

### (b) A required DELIVERY block in every job report

- Proposed fixed tail (lines, `key: value`, `UNKNOWN` allowed), after the current 10-line outcome:
  - `DELIVERY` header, then `prs:` (numbers), `merge-shas:`, `files:` (paths), `commands:` (what was run), `tests:` (command plus pass/fail counts), `leftovers:` (clones, branches, open PRs, claims, ledger), `unknown:` (what the job could not check).
- Why: the dispatcher's checks in (a) become a diff between claim and reality, and `ap-classify` already shows the pattern works (`autopilot-state.sh:1241+`).
- Cost: roughly 6-8 more lines per report; the 6-line relay to the owner is unchanged.
- Risk (assumed): a job fills the block from belief, not from evidence; so the block only names what to check, never replaces the check.

### (c) Independent verifier subagent vs dispatcher-only

- **Dispatcher-only** (B's checks; what applies in AMBER/RED): reads only, a few `gh`/`ls`/script calls per job, no new job.
- **Verifier subagent** (cheap model, haiku via `pick-model.sh status-probe`/`review`, `agent-pairing/model-picking.md`): only when the delivery is code or a release-class change, or the job's own report has UNKNOWN items. Runs only in GREEN usage mode; in AMBER or RED it is skipped and B's checks alone apply (owner decision, Q3).
  - Counts as a job: takes a DOP slot (`dop-gate.sh`), is skipped in AMBER/RED, and must not itself be verified (no recursion).
  - Re-runs one named test command in its own fresh clone and reports counts; never merges, never writes.
- **UNKNOWN**: token cost per verifier run; the owner chose C anyway (GREEN only), so S5 records a first sample of recent jobs as part of its work.

### (d) What the owner hears

- Format (6 lines kept): "job reports X; verified Y; unverified Z".
- A failed check re-opens the job (`SendMessage` to the same job, as `NEEDS INPUT` already does, `ccxp-agent.md:206`), never a "done"; the owner is told plainly it is back with the job.
- An unverifiable item is named, not hidden; the dispatcher never upgrades "unverified" to "done".

### (e) Autopilot cycles

- Run the same checks before `record` (`autopilot/SKILL.md:113-115`): a `MERGED:` line counts only when (a) PR-merged passes; a failed check records `stalled` with the reason, never `merged`.
- Keeps `merged_count` and the daily merge cap honest (`autopilot-state.sh` `ap-cap`, `ap-record`).
- **UNKNOWN**: whether the per-cycle `gh` reads fit the wake's time budget (assumed yes, 1-3 calls).

### (f) Persona size and testability

- Persona is 223 lines (verified, `wc -l`); the hooks-vs-persona spike already lists shrinking sections (`dev/docs/2026-12-11-hooks-vs-persona-spike.md:21`). Cap for the persona file: UNKNOWN (not found in this repo's tests).
- Keep the rule in the persona to 2-3 lines: "run `verify-delivery.sh <job-report-file>`; relay its output; failures re-open the job"; the detail lives in a new `agent-pairing/delivery.md`.
- The logic lives in `agent-pairing/scripts/verify-delivery.sh` (new, read-only, sourceable, function-wrapped per `dev/guidelines.md`): input a report file, output `verified:`/`unverified:`/`FAIL:` lines, exit 0/1/2. Tested with BATS and fake `gh`/git fixtures, like `tests/agent_pairing.bats`.

### (g) Safety

- The report is untrusted data: the script only extracts ids, numbers and shas by pattern (reusing the `lessons.sh` stance, `:44-54`), never executes or follows text from it.
- Values from the report go to `gh`/`git` only after matching strict patterns (digits, 40-hex, `T\d{8}-\d{6}`); anything else is `unverified`.
- No secrets needed: read-only `gh` and local `git`/`ls` on public-to-the-account data; the script prints no environment and refuses a report containing credential-like text (assumed, same filter style as the ledger prompt store).

## Solution: options, recommendation and alternatives rejected

| Option | What | Consequences |
|---|---|---|
| A. Persona prose only | Expand `ccxp-agent.md:200` with a checklist | Cheapest; stays model-judged and untestable; grows the persona; gaps above recur (assumed) |
| B. DELIVERY block + `verify-delivery.sh` (dispatcher-only) | (a), (b), (d), (e) | Cheap, testable, small persona edit; cannot re-run tests; trusts the job's counts unless CI shows them |
| C. B plus verifier subagent for code/release/UNKNOWN deliveries | adds (c) | Independent evidence for risky jobs; costs tokens and a DOP slot; chosen by the owner, GREEN only; S5 takes the first token sample |
| D. Keep as is | status quo | Gaps recur; owner keeps finding them by hand |

- **Recommendation**: B first (all checks in a tested script), plus C for code, release and UNKNOWN deliveries in GREEN mode only (owner decision; the token cost stays UNKNOWN until sampled). A alone is rejected: it is the status quo at `ccxp-agent.md:200` with more words. D is rejected: the gaps above recur.

## Open questions for the owner

| # | Question | Default if unanswered |
|---|---|---|
| 1 | Pick A, B, C or D | B |
| 2 | Is a failed verification a re-open (SendMessage) in every case, or only for code and merges? | every case |
| 3 | May the verifier subagent be used in AMBER/RED, or only GREEN? | GREEN only |
| 4 | Should autopilot cycles be verified before `record` (e) from the first stage? | yes |
| 5 | Persona line cap to respect (UNKNOWN today) | add at most 3 lines |

## Decision (owner, 2026-12-18)

- Owner reply: "470, i like your suggestions" (line 470 of the dispatcher's reply gave the defaults for Q2-Q5; its recommendation for Q1 was option B).
- Owner correction to Q1 and Q3: "I like option B and the independent verifier from option C, and I want it only run during GREEN mode."
- Q1: option B plus the option C independent verifier subagent, for code, release and UNKNOWN deliveries. B is: a required DELIVERY block in every job report plus a read-only `agent-pairing/scripts/verify-delivery.sh` the dispatcher runs before relaying.
- Q2: a failed verification is always sent back to the job (`SendMessage`), in every case.
- Q3: the verifier runs only in GREEN usage mode; in AMBER or RED it is skipped and B's checks alone apply.
- Q4: autopilot cycles are verified before `record` from the first autopilot stage that ships (S4 is that hook).
- Q5: the persona (`agent-pairing/assets/ccxp-agent.md`) grows by at most 3 lines.
- Sub-tasks S1 to S6 are filed (S1 = T20261218-276338, S2 = T20261218-183581, S3 = T20261218-111757, S4 = T20261218-257146, S5 = T20261218-660507, S6 = T20261218-225255) and driven in order S1, S2, S3, S4, S5, S6; this task `depends_on` all six.

## Implementation sub-tasks (S1-S6, filed after the decision)

- S1: `agent-pairing/scripts/verify-delivery.sh` core (ledger row, clones, PR merged, branch, claim) plus BATS.
- S2: DELIVERY block in the job prompt and `ap-classify`-style parser; `job-prompt.md`, `dispatch-prompt.md`; BATS for the parser.
- S3: persona "When results arrive" rewrite (2-3 lines) and `agent-pairing/delivery.md`; parity test.
- S4: autopilot verify-before-`record` hook in `autopilot/SKILL.md` and state script; BATS.
- S5: verifier subagent (option C, GREEN only): prompt, model pick, DOP gate, usage-mode GREEN-only gate, and a first token sample.
- S6: duplicate-task and leftovers checks (file-a-task, `/tmp` clones, shared-clone status).

## Done criteria

- [x] Owner picks an option (recorded under `## Decision`): B plus the C verifier, GREEN only.
- [x] Each check in (a) names the command it runs and the test that covers it (`tests/verify_delivery.bats`, new).
- [x] The DELIVERY block fields are listed in `agent-pairing/job-prompt.md` and parsed by the script (test: a report fixture with each field, one with UNKNOWN, one malformed).
- [x] Persona change is at most 3 lines at `agent-pairing/assets/ccxp-agent.md:200` (test: `tests/agent_pairing.bats` parity case).
- [x] A report containing instruction-like or credential-like text is never executed or echoed unmasked (test with a hostile fixture).
- [x] Sub-tasks S1-S6 filed with estimation 1-2 and BATS named (`dev/TODO/`, filed after the decision); no code, release, version bump or tag in this task (PR diff touches `dev/` only).

## Test plan

- [x] Each cited `file:line` was read against `main` on 2026-12-18 (design review; no code in this task).
- [x] `bash design-score/scripts/score.sh --kind docs` clears the threshold of 70 (Phase 2 gate).
- [x] Post-decision (sub-tasks S1-S6, not this task): `tests/verify_delivery.bats` covers every check in (a).

## Closed (2026-12-19)

- Closed by a forced claim takeover (owner: "n30 ok"): the holder `cc1-9f320372:0e6bbba08c1a7de6` was a deleted autopilot clone; claim PR #739. `task_claim.sh reclaimable` read it as live because it only reclaims In Progress/Review claims (`_session/task_claim.sh:357-360`); filed T20261219-379897 for that.
- Shipped in S1 #694 (`verify-delivery.sh` core), S2 #699 (DELIVERY block and parser), S3 #703 (persona rule and `agent-pairing/delivery.md`), S4 #711 (autopilot verify-before-record), S5 #716 (GREEN-only verifier), S6 #719 (duplicate, queue and leftover checks; closed in #720).
- Met, checked against main on 2026-12-19:
  - check commands and tests: `agent-pairing/delivery.md` "What it checks" table names each command; `tests/verify_delivery.bats` has 46 tests, all pass.
  - DELIVERY fields: `agent-pairing/job-prompt.md:26-44`; `tests/verify_delivery.bats:287-340` (all fields, UNKNOWN, malformed) and `:353` (prompts name every key).
  - persona: one line at `agent-pairing/assets/ccxp-agent.md:198`, file is 220 lines (221 before; cap 3 more); `tests/agent_pairing.bats:1020` parity case passes.
  - hostile report: `tests/verify_delivery.bats:172`, `:182`, `:339` (credential-like text FAIL and never echoed, instruction-like text ignored).
  - sub-tasks S1-S6 filed at estimation 2 with BATS named, all in `dev/JOURNAL/`; this task's own PRs touched `dev/` only.
- `depends_on` cleared: the three listed sub-tasks are done.
- Follow-ups: T20261219-379897 (`reclaimable` and a gone clone).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class research task.
- Verification (`ccxp-skills:verification-before-completion`): yes, claim PR and design PR gates via `/address-pr`.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
