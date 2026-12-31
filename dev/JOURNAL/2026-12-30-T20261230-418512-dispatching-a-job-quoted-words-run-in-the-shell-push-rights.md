---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Dispatching a job: quoted words run in the shell, push rights and the ledger path are lost"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-418512: Dispatching a job: quoted words run in the shell, push rights and the ledger path are lost

## Problem

- dispatch.sh and the dispatcher persona, new since v10.14.0, disagree on options, quoting and isolation.
- `agent-pairing/assets/ccxp-agent.md:26` (medium): The persona says to set L 'as in HUD job ledger' and calls bash "$L" throughout (session-start reconcile, decisions, authorization list, reply tail), but the change removed the only line that defined L. Neither that section nor hud-ledger.md now says where ledger.sh is (consent.md:8 points to hud-ledger.md too), so the dispatcher has to guess or search for it.
  - Proof: Read ccxp-agent.md:26 and 'HUD job ledger' 150-162, hud-ledger.md, consent.md: no L= anywhere; git show of v10.14.0 had the L=... bullet.
- `agent-pairing/assets/ccxp-agent.md:86` (medium): A detached job started as the persona describes cannot push, open or merge a PR even though the owner authorized it: dispatch.sh writes the 'allow:' lines that job-launch.sh reads only when --allow is passed, and neither the persona's option list nor any doc beside it mentions --allow. consent.md and bg-jobs.md still tell the dispatcher to add 'allow:' lines, but the brief is now generated.
  - Proof: dispatch.sh:286 writes allow: lines only from --allow; persona line 86 omits it (only the script header/--help lists it) although lines 187-188 require allow: for detached jobs.
- `agent-pairing/assets/ccxp-agent.md:78` (medium): The persona's dispatch command puts the owner's quoted words into a double-quoted shell argument (--authz "<user's words>"). Words that hold a backtick span or $(...), common when someone quotes a command ('do not `git push` to main'), are run by the dispatcher's shell instead of being quoted, and the brief gets altered authorization text. A double quote in the words breaks the command.
  - Proof: ccxp-agent.md:78 has --authz "<user's words>"; a backtick span inside such a double-quoted argument was executed by bash in my run.
- `agent-pairing/scripts/dispatch.sh:239` (low): A typed '/pr land' (land my uncommitted changes) is dispatched into a fresh worktree, so the changes are not there: the skill sees it is already isolated, skips carrying the changes over and reports nothing to commit. The script recognises the typed slash command but still defaults to worktree isolation, against the agent's own rule that /pr land gets none, and the agent is told to use the printed fields unchanged.
  - Proof: dispatch.sh:239 defaults to worktree even for a typed /pr land; but persona lines 86, 127 and 167 tell the dispatcher to pass --isolation none, so harm needs that rule to be skipped.
- `agent-pairing/assets/ccxp-agent.md:94` (medium): The persona (and job-prompt.md:27) say a fork does not inherit the dispatcher's model and is given one picked by its work. Current Claude Code ignores a model override for a fork and runs it on the parent's model, so every fork job runs on opus, against the stated 'jobs on sonnet or haiku' rule, while the ack names another model.
  - Proof: The running Agent tool definition says a fork ignores a model override and runs on the parent model; ccxp-agent.md:94 and job-prompt.md:27 say the opposite.
- `agent-pairing/assets/ccxp-agent.md:126` (low): For a repo-changing job in another repo, the persona says the job must add a worktree from the shared clone (and job-prompt.md:12 says that worktree stays the default), but dispatch.sh, which now writes every brief, tells the job to make a fresh clone under /tmp. The dispatcher cannot choose the documented default.
- `agent-pairing/scripts/dispatch.sh:239` (low): dispatch.sh recognizes a typed slash command but still gives it worktree isolation in the session repo unless the dispatcher remembers --isolation none, and the persona's command template leaves it out. A '/pr land' job then starts in a fresh worktree that does not hold the user's uncommitted changes and is told never to use the user's checkouts. The script could set this itself for the skills the persona lists as self-isolating.
- `agent-pairing/scripts/dispatch.sh:314` (low): --thread is silently dropped when the gate queues the job: after dispatch.sh pop the job belongs to no thread, so the owner's thread view does not show it.
- `agent-pairing/scripts/job-launch.sh:57` (low): A job dispatched with --no-authz can still be granted push rights: the launcher reads any '## Authorization' section of the prompt file, and dispatch.sh now puts the goal text into that file unchanged. A goal that quotes an earlier brief's section (quoted line plus 'allow: push') lifts the deny.
- `agent-pairing/scripts/dispatch.sh:251` (low): A repo-changing job dispatched with --no-authz in a repo with dev/TODO/ gets a brief that cannot be followed: it orders '/task new' then '/drive' to completion (both push and open PRs) and also says no push or merge is authorized, so the job can only stop and ask.
- `agent-pairing/scripts/dispatch-guard.sh:17` (low): In any session on a profile that has a job ledger, an ordinary Agent call whose description starts with '#<number>' for another reason (an issue or PR number, e.g. '#42 review the PR') is now refused and told to register it as job 42.
- `agent-pairing/assets/ccxp-agent.md:33` (low): The restart instruction for an interrupted autopilot job says to resume it the same way as other jobs (dispatch.sh restart) although it has no saved prompt; the command refuses such a row and suggests finishing it instead.

## Wanted

- The owner's words reach the brief unchanged through stdin or a file; an authorised detached job has its allow lines; the persona defines the ledger path; /pr land keeps the user's changes.

## Test that is red today

- BATS: an --authz text holding a backtick span reaches the brief literally and runs nothing.

## TLDR

- Twelve findings, all reproduced and mended; the ones new since v10.14.0 first.
- `dispatch.sh` takes the owner's words from stdin or a file (`--authz <file|->`), never as an argument.
- A detached job with authorization must say `--allow`; the persona says where `ledger.sh` is again.

## Context

- `dispatch.sh`, the brief template and the Agent guard came with f271f8b6 (T20261230-129241), after v10.14.0.
- The same commit removed the persona's `L=` line; the launcher's authorization parser is older (10.x).

## Root cause

- One command was written for what the dispatcher types, and its parts were not checked against what a shell, the launcher, the queue and the persona do with them.
- The quoting fault is a deliberate shape (`--authz "<user's words>"`) whose danger was overlooked: introduced in f271f8b6.

| Cause | File |
| --- | --- |
| words as a shell argument | `agent-pairing/assets/ccxp-agent.md` (command block), `agent-pairing/scripts/dispatch.sh` |
| rights read from any section | `agent-pairing/scripts/job-launch.sh` (`parse-authorization`) |
| number taken for a job number | `agent-pairing/scripts/dispatch-guard.sh` |

## Solution

- The words: `--authz <file|->`; stdin holds goal, `=== AUTHZ ===`, words, `=== CHECKS ===`, checks, each marker once. Every line of the words is quoted with `>` in the brief.
  - Rejected: keeping the argument with escaping (the shell acts before the script sees it).
  - Ledger `--quote` and `job-resume.sh` answers: the persona reads them from a quoted heredoc into `$W`.
- Rights: `--allow <tokens|none>` is required for a detached job with `--authz`; the launcher grants nothing when a brief has two authorization sections; `dispatch.sh` refuses a goal, limit or check that opens one.
- Guard: a call is a dispatch when it comes from the `ccxp-agent` main session (`agent_type`) or its prompt says it is that job.
  - Rejected: guessing from the number (issue and job numbers overlap).
- Typed commands: `/drive`, `/pr land|address`, `/task stage|claim`, `/ipm`, `/autopilot` get no dispatch worktree; `/pr land` is pointed at the checkout that holds the changes.
- No authorization: a repo-changing job is told to run neither `/task new` nor `/drive`.
- A `fork` runs on the parent's model, and an other-repo job works in a fresh clone: the texts now say so.

## Test plan

- `tests/dispatch.bats`, `tests/dispatch_guard.bats`, `tests/agent_pairing.bats`, `tests/agent_pairing_jobs.bats`, `tests/job_gates.bats`.
- The persona's own command block is run with backticks, `$(..)`, double quotes, line breaks and Chinese as the words.

## Done criteria

- [x] The words reach the brief unchanged and run nothing: `tests/dispatch.bats` "the persona's own command carries the owner's words literally"
- [x] An authorised detached job has its allow lines: `tests/dispatch.bats` "a detached job with authorization says its --allow"
- [x] The persona defines the ledger path: `tests/agent_pairing.bats` "the persona says where ledger.sh is"
- [x] `/pr land` keeps the user's changes: `tests/dispatch.bats` "a typed /pr land keeps the user's changes"
- [x] The guard lets an issue number through: `tests/dispatch_guard.bats` "outside the dispatcher"

## Closed (2026-12-30)

- Shipped in [PR #951](https://github.com/xinzweb/ccxp-skills/pull/951). All twelve findings reproduced and mended; none was left.
- Released behaviour that narrows against v10.14.0: `job-launch.sh` refuses a prompt that has `allow:` lines and more than one `## Authorization` section.
- Additive: `job-gates.sh --authz-file`. `dispatch.sh` and the Agent guard are unreleased.
- Not verified: the `agent_type` of a `--agent` session is taken from the hooks reference; no live session was started to see it.
- Outside this task: `hud/` usage lines still write `--quote "<owner words>"`; the persona passes `"$W"`.
- Quality regression (design_score): a self-check task with many small findings has a short design; it passes the gate (73 of 70).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; red tests written and seen red before the fix
- Verification (`/check done`): by hand, the test files named above
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
