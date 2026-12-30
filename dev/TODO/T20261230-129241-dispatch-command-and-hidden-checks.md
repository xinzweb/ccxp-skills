---
status: In Progress
estimation: 1
source: owner, 2026-12-30, on a six-point review of ccxp
type: bug
description: One command starts a job and refuses a missing part; hidden acceptance checks are kept where a job does not see them
claimed_by: cc1-9f320372:a836c1a790160d4f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-129241: One dispatch command, and hidden checks a job does not see

## Problem

- **Type**: bug
- The owner, 2026-12-30, on the review: 「535 做」 (do the first batch, points 1, 2, 4 and 5: it mends faults and does not change how ccxp is used). This task is points 1 and 2.
- Point 1, a job is started in many steps by hand (number, gate, brief, context file, checks, `ledger.sh start`, Agent call)
  - on 2026-12-30 two agents were started before their brief files existed
  - done: one command does the steps in order, refuses a missing part with one line, and the Agent hook refuses a numbered job that has no brief, no checks or no registration
- Point 2, hidden checks can be seen
  - `ledger.sh checks bind <n> --stdin` writes the checks into `<profile>/ccxp-context/`, beside the brief; four jobs opened the file and saw the checks marked hidden
  - done: new checks files are kept elsewhere, job-facing output gives only the number of hidden checks, and a sub-agent's read of a checks file is refused
