---
status: In Progress
estimation: 1
source: owner, 2026-12-23 ("337 file it")
description: A local-lane job kind where the local model writes a small, already-tested code fix in a throwaway copy and Claude reviews the diff; pilot first
type: feature
related: T20261223-166071
claimed_by: cc1-9f320372:630e6acf94df801c
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261223-185705: Local lane, a code-fix kind where the local model writes the fix and tests check it

## Problem

- **Type**: feature
- A new kind for the local lane, `agent-pairing/scripts/local-job.py`: a small code fix that already has tests, or whose tests Claude writes first.
- Flow, in order:
  - Claude finds the cause and writes a precise description (files to touch, expected behaviour, the test to satisfy).
  - The local model edits a throwaway copy of the repo with tools Read, Grep, Glob, Edit and Write only: no Bash, no network, no push.
  - The launcher runs the tests in a sandbox with no network, outside the model's reach.
  - Result: a diff plus the test result. Claude reviews the diff before anything is committed, as for any change. Nothing merges by itself.
- Why this split:
  - A small trial, 6 past bugs, 2 runs each, hidden tests, one agent wrote and graded it: `qwen4:35b-a3b-nvfp4` passed 11 of 12, in about 17 minutes in all.
  - Finding the cause by itself was clearly weaker, so Claude keeps that step.
  - The one failure: both requested fixes were right, but the model added an unrequested check with a type mistake and broke the self-test.
- Rules the kind must enforce:
  - Touch only the files named in the description. A diff outside them fails the job.
  - An existing test changed by the model fails the job. Test files are read-only for the model.
  - At most one second try, with the failing output as input. After that Claude does the fix directly.
  - Limits during the run on time, tool calls, repeated identical calls and memory. Today only a time limit exists.
  - Never for security code, secrets, releases, migrations, or private data in a public repo.
- Open questions, for the owner:
  - Does it stay outside the usage-mode cap like the two read-only kinds? The owner's 2026-12-23 decision covers read-only jobs only, so this needs a fresh call.
  - Which repos may use it.
  - How often review has to repair the result.

## Done when

- A pilot of 10 real small fixes is measured and written down: pass rate, wall time, review repairs, and Claude tokens spent on the description and the review compared with doing the same fix directly.
- The pilot result decides the kind: on by default only if it saves Claude effort; otherwise the result is written down and the task is closed.
- The kind stays off by default until the pilot is recorded.
