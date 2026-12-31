---
status: In Progress
estimation: 1
source: left over from T20261230-204727
type: bug
description: "Checks that still pass on what they did not read"
related: T20261230-204727
claimed_by: cc1-9f320372:20543a4f5777c19f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261231-425455: Checks that still pass on what they did not read

## Problem

- Found while mending T20261230-204727 and not mended there: each needs a choice, or touches text the owner approves.
- `agent-pairing/scripts/idle-watch.sh:92` asks for `--status failure` only, so a timed out or never started run wakes nobody
  - the same command is in `agent-pairing/ci-failure.md` and `agent-pairing/assets/ccxp-agent.md`; `tests/agent_pairing.bats` expects its wording
- `actions/lint-tasks/action.yml:27`: a `git diff` that fails leaves no changed files, and the schema lint passes over none
  - a consumer with a shallow checkout may depend on this today: check that before refusing
- `address-pr/scripts/pre-merge-check.sh:192`: GitHub gives no `pushedDate`, so the gate says it does not check whether anyone reviewed, and passes
  - owner's choice: key it on another time, require a review of the head, or drop the step
- `ccxp/scripts/standup-data.sh:163`: at most 100 runs and 100 pull requests are listed, and a full page is not said
- `_docs/lint-docs.sh`: a path that does not exist is skipped without a word

## Done

- Each either refuses, says what it did not look at, or is written down as a deliberate pass.

## What was done (2026-12-31)

- Merge gate: the review step is removed, with its text and tests (the owner's choice). It asks for no review and claims none; an unresolved review thread still blocks.
- Watcher and `ci-failure.md`: timed out and never started runs are listed too, one listing per status, as `/ci check` does. One listing that fails is a failed check.
- `lint-tasks` action: a shallow checkout has no merge base, and consumers may rely on such a checkout, so it is not refused. A pull request's own checkout is compared with the first parent of its merge commit, which gives exactly its changes; any other shallow checkout gets the history it lacks (`--unshallow`, which costs time in a large repo) and is compared from the merge base. Nothing the action fetches cuts history. With no base branch to compare with it warns that no file's schema was checked. A name with a letter outside ASCII is no longer skipped.
- Standup: a list that came back full (100 merged PRs, open PRs or runs) is named in `.partial` and said in the Slack text and the journal; a full run list is never "all green".
- `lint-docs.sh`: a path that does not exist exits 2 and is named.

## Deliberate pass

- The persona (`agent-pairing/assets/ccxp-agent.md`, "CI failure response") still says `gh run list --status failure`: that text is the owner's to approve. So the persona's own per-turn and autopilot check does not see a timed out or never started run unless it has `ci-failure.md` open for another failure; the idle watcher sees it, and it does not run under autopilot or when switched off. To close it, that one line names the listings of `ci-failure.md`.

## What a user will notice (for the release notes)

- `/pr address` merges without waiting for any bot review; the gate's line reads "No unresolved review threads".
- A consumer of `lint-tasks` with a shallow checkout may now see a task file fail that passed unread before.
- The idle watcher also wakes for timed out and never started runs (three run listings per repo per pass instead of one).
- `lint-docs.sh` with a mistyped path or a glob that matches nothing now fails instead of passing.
