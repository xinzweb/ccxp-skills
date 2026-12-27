---
status: Open
scheduled: 2026-12-21
estimation: 1
source: review of PR #903, 2026-12-27
related: T20261227-384897
description: corner cases of the terminal bell's question rule, to fix when daily use shows which matter
type: chore
---

# T20261227-239504: Corner cases of the terminal bell's question rule

## Problem

The rule in `hooks/bell.jq` is a heuristic over free text. The last review of PR #903 found these, each
missing toward one bell or rare:

- a bare `Recommendation:` line does not widen the window over options;
- a question over a table rings once;
- "Should I merge it?" followed by a paragraph starting "No ..." reads as already answered;
- a plain (not bold) "What changed?" over a list rings twice;
- an already answered question on the last line can ring twice;
- the answered check reads a very long line whole;
- an idle watcher started a second time exits silently, and its completion rings once.

Done when the cases the owner actually meets have a test in `tests/bell_hook.bats` and ring as expected.
