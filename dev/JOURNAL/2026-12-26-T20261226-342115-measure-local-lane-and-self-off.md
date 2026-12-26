---
status: Done
estimation: 1
source: owner request, 2026-12-26
description: Do the same task both ways, record the Claude tokens, switch a lane use off by itself under 9 of 10 good
type: feature
related: T20261224-145829
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-342115: Measure local against Claude; switch off by itself under 9 of 10

## TLDR

- `local-job.py measure` records one task done both ways; `measured` prints the Claude tokens with and without the lane per use, "not measured" where none.
- Routing and local coding now use the one self-watch of the other uses: the third redone job among the last 20 judged switches the use off, said once, `reset` turns it on.
- First measurement (two small tasks): no saving. The review used 1,613,684 Claude tokens against 479,693 for the direct way.

## Problem

- **Type**: feature (point 5 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- No saving was shown before this task: no change had been done twice (`agent-pairing/codefix-pilot.md`), and only 2 of 21 local jobs were judged (verified when filed).

## Context

- The read-only kinds and the first pass already watch themselves (`switched_off()` in `agent-pairing/scripts/local-job.py`); routing and coding did not.
- The token counts of a Claude job are in its transcript; nothing in the plugin reads them, so the person who measures hands them in.

## Solution

- `WATCHED` in `local-job.py` gains `route` and `code`: one mechanism, not a second one. A `--for` try of the routing gate writes a `route` card.
- The watch counts cards of the local lane only: a Claude job's card has the job class as its kind (`code`, `lookup`).
- `measure` appends one row to `<state>/measured.jsonl`; `measured` sums it per use. `ledger.sh checks score` prints it.
- The review brief of `local-code.py review` keeps to the files the change names (see the measurement).
- **Rejected**: doing a sample of jobs twice by itself (costs the tokens it is meant to save, on every sample); a second, last-10 watch with its own threshold (two rules for one thing). The kept rule switches off on the third redone, so 9 of 10 stays on and 17 of 20 goes off; 8 of 10 with only 2 redone also stays on.

## First measurement (2026-12-26)

Claude tokens are input + output + cache read + cache write of each agent's transcript, all Sonnet 5.6. The failing tests were written first and are common to both ways, so they are not counted. The dispatcher's turn that starts a local run is not counted either.

| Task | Local model | Claude with the lane | Claude direct |
|---|---|---|---|
| gone claim reclaimable in any status (T20261219-379897) | passed, 33 s | shared review | 328,236 |
| `hub-pins.sh --all` (T20261218-198333) | passed, 43 s | shared review | 151,457 |
| `first-pass.py` picks `##[error]` lines | failed, timeout after 644 s | none run: Claude would do it the direct way | 217,754 |

- The shared review of the two passed changes: 1,613,684 tokens (18 calls) against 479,693 direct: 3.4 times more. New tokens only (without cache reads): 104,768 against 95,798.
- Why: the direct agents were told to change one file; the review was not, and it added tests runs, docs and a fix in the takeover gate. That fix is real (the change of `task_claim.sh` alone also widens `claim-takeover.sh --close`) and the direct way missed it.
- The same review run again, kept to the two named files: 370,794 tokens (6 calls), 23% less than direct. One run each: no conclusion on the saving.
- Both changes were judged good. Neither is shipped by this task.

## Test plan

- `tests/local_job.bats`: the routing gate's self-watch keeps it on at 9 of 10 and switches it off at the third redone; `measure` and `measured`.
- `tests/local_code.bats`: redone Claude jobs of kind `code` do not switch local coding off.

## Done criteria

- [x] The verdict that is the third redone switches a use off, 9 of 10 keeps it on: `tests/local_job.bats`, "the routing gate's self-watch".
- [x] A report prints, per use, the Claude tokens with and without the lane: `tests/local_job.bats`, "measured".
- [x] A first real measurement is made and reported: the section above.

## Closed (2026-12-26)

- Shipped in the PR that carries this note: `measure`, `measured`, the `route` and `code` self-watch, the narrower review brief.
- Not proven here: that local coding saves Claude tokens. One like-for-like run says 23% less, the real review said 3.4 times more.
- Quality regression (design_score, shellcheck_info, max_fn_lines, file_loc): the probe compares the files of this task with those of the last one; this task touches the large `local-job.py` and `ledger.sh`, and the shellcheck notes are theirs and bats files'. The design is short, for an approved feature (71, pass mark 70).

## Skills invoked

- TDD (`ccxp-skills:tdd`): tests written with the change
- Verification (`/check done`): `/pr address` gates
- Diagnosing bugs (`/diagnose`): no
- Receiving code review: see the PR comments
