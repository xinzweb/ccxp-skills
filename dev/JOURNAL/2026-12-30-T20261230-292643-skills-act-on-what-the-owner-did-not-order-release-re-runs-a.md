---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Skills act on what the owner did not order: release re-runs and any channel member's reply"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-292643: Skills act on what the owner did not order: release re-runs and any channel member's reply

## Problem

- /rca re-runs a failed release or publish workflow without asking (also through the read-only /ci verbs), and Slack replies are obeyed without checking who wrote them.
- `rca/SKILL.md:166` (severe): A failed release or publish workflow classified as Infrastructure is re-run without asking, which can publish a release. The skill and its plan script have no exclusion; only the separate CI-failure job prompt forbids it, so a direct /rca or /ci alert is unguarded.
  - Proof: Read rca/SKILL.md:166 and action-plan.sh (infrastructure always adds RETRY); grep found the release/publish re-run ban only in the CI-failure job prompt and ci-failure.md, not in rca, ci alert or a hook.
- `ci/verbs/nightly.md:13` (medium): /ci nightly promises to be read-only (no re-run, no push) and /ci check promises never to re-run a workflow, but both delegate to /rca, which re-runs the failed jobs for an infrastructure failure and files, queues and promotes tasks. A nightly publishing workflow can be re-run without the owner asking.
  - Proof: Read nightly.md:13,29, check.md step 6 and Safety, rca/SKILL.md:164-167: read-only/never re-run promises delegate to a step that runs gh run rerun --failed
- `slack/verbs/replies.md:97` (medium): Replies on escalation and standup threads are acted on as the maintainer's directives, but nothing checks who wrote them. Any member or bot in the channel who replies 'merge it' or 'skip' is obeyed by /drive Phase 0.5 and by /ccxp. On the bot-token path any message containing 'Daily Standup' can also be picked as the standup thread.
  - Proof: Read replies.md:84-98, drive Phase 0.5, ccxp 5b: no author or user-id check anywhere (grep). Channel is described as private and merges still pass /pr address gates.
- `slack/verbs/replies.md:110` (medium): /slack replies never marks a thread resolved and keeps no record of standup replies already handled. Every hourly /ccxp tick reads the same replies again and is told to apply them and to file the new scope they raise as tasks, so tasks can be filed again and again. /ccxp states that /slack replies does the resolving.
  - Proof: replies.md has no resolve step or handled-reply record; ccxp/SKILL.md:95 says /slack replies resolves, step 5b runs it every tick and files new scope; only drive Phase 0.5 resolves.

## Wanted

- A release or publish workflow is never re-run without the owner's word; /ci check and /ci nightly re-run nothing; only the configured maintainer's replies are directives, and each only once.

## Test that is red today

- BATS: action-plan.sh gives no RETRY for a release workflow; a reply from another user id is not returned as a directive.

## Closed (2026-12-30)

All four findings were reproduced and are mended.

- Re-runs: `rca/scripts/rerun-gate.sh` reads the workflow file of the run; `action-plan.sh` gives `RETRY`
  only on its `rerun=ok`, else `ASK_OWNER`. In doubt the answer is the owner: anything releasing,
  publishing, tagging, deploying or promoting, a write token, an environment, a secret, no top-level
  `permissions:` block, a `runs-on` that is not a literal GitHub label (a matrix expression too), or a
  `pull_request_target` run.
- `/ci check`, `/ci nightly` and their `/ci alert` calls pass `--no-rerun`.
- Replies: `slack-check-reply/scripts/replies.sh` makes a reply an order only when `SLACK_OWNER_USER_ID`
  wrote it, never a bot's; handled replies are kept per machine; the token path's standup parent is never
  another person's message. A note a session posts through the MCP carries the owner's ID, so it ends
  with `(session post)` and is never an order.
- The independent review of the PR found forms the first gate accepted (quoted `write`, quoted or flow
  keys, `toJSON(secrets)`, other runner spellings) and the unmarked addendum; each has a test now.

Behaviour changes against 10.14.0:

- Without `SLACK_OWNER_USER_ID`, no Slack reply is obeyed (one line says how to set it).
- A failed run is re-run automatically only when its workflow declares a read-only token and names its
  runners literally; a matrix `runs-on` goes to the owner.

Left as is:

- The read-only `/ci` verbs still file, queue and promote tasks for what they find: local records, which is
  their documented use; the finding's wanted result is that they re-run nothing.
- `agent-pairing/ci-failure.md` forbids re-running a release run, but its `gh workflow run` for
  "nightly-style test workflows" rests on wording, not on the gate. That folder was another session's
  to edit at this time; not touched.
- A reply read through the Slack MCP without an author ID is only shown.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate skill run - `tests/rca_rerun_gate.bats` and `tests/slack_reply_orders.bats` seen failing first
- Verification (`/check done`): no separate skill run - bats, the ratchets and the merge gate
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no - each review finding is checked against the code
