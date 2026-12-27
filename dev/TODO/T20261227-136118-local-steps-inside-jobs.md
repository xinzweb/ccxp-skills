---
status: In Progress
estimation: 1
source: owner request in a session, 2026-12-27
description: A Claude job that reads material names its local steps; causes per routing; faster-session measure; extract JSON; memory watch; Buffer read tools
type: feature
scheduled: 2026-12-21
related: T20261226-246737
---

# T20261227-136118: Local steps inside jobs

## Problem

- **Type**: feature
- A job is routed as one piece: a `docs` job's reading, lists and first quote check go to Claude with its writing, so on a day of such jobs nothing goes local
- Why a job went to Claude is not recorded, and a queued job that is dropped and queued again may write several lines
- Smaller faults and gaps in the same lane and dispatcher:
  - an `extract` answer with one sentence before the JSON fails as `check-not-json` although the content is right
  - memory is checked before a picture or batch run only; the model server grows during a long run
  - the dispatcher cannot read Buffer: its `tools:` list names only Slack read tools
- To measure: whether `--bare` and `--exclude-dynamic-system-prompt-sections` make the local session faster with the same fence

## Done

- Tests seen failing first for each change; all required checks green; no new switch, no release
