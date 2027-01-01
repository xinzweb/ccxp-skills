---
status: Open
estimation: 1
source: small leftover noted by the owner's dispatcher, 2027-01-01
description: Two tasks cut on one day give the IPM stub two identical Re-surfaced headings
---

# T20270101-368949: ipm-cut.sh writes the same heading once per cut task

## Problem

- **Type**: bug
- `ipm/scripts/ipm-cut.sh` writes `### Re-surfaced <today> (cut at IPM)` before every cut task, so two tasks cut on one day give the stub two headings with the same text.
- A markdown lint that forbids duplicate headings fails on such a stub.

## Done criteria

- [ ] One `Re-surfaced` heading per day holds every task cut that day, also across two runs.
- [ ] A test in `tests/ipm.bats` cuts two tasks and counts one heading.
