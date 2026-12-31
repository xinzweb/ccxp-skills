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
- `lint-tasks` action: a shallow checkout has no merge base, and consumers may rely on such a checkout, so it is not refused: the two trees are compared and the changed task files are linted. With no base branch to compare with it warns that no file's schema was checked. A name with a letter outside ASCII is no longer skipped.
- Standup: a list that came back full (100 merged PRs, open PRs or runs) is named in `.partial` and said in the Slack text and the journal; a full run list is never "all green".
- `lint-docs.sh`: a path that does not exist exits 2 and is named.

## Deliberate pass

- The persona (`agent-pairing/assets/ccxp-agent.md`) still names `gh run list --status failure` in its one-line summary: that text is the owner's to approve. `ci-failure.md`, which the persona reads before a dispatch, says its own command governs, and the watcher covers the idle time.

## What a user will notice (for the release notes)

- `/pr address` merges without waiting for any bot review; the gate's line reads "No unresolved review threads".
- A consumer of `lint-tasks` with a shallow checkout may now see a task file fail that passed unread before. `fetch-depth: 0` compares from the merge base.
- The idle watcher also wakes for timed out and never started runs (three run listings per repo per pass instead of one).
- `lint-docs.sh` with a mistyped path or a glob that matches nothing now fails instead of passing.
