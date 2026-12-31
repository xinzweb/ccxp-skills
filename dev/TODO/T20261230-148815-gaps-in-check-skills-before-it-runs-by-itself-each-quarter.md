---
status: In Progress
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Gaps in /check skills before it runs by itself each quarter"
claimed_by: cc1-9f320372:ff474736d947c461
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-148815: Gaps in /check skills before it runs by itself each quarter

## Problem

- The new verb and its script were first run today: coverage, proof of low findings, the routine example, cost and failure handling are not as written.
- `agent-pairing/routines.examples.yml:34` (medium): The skills-quarterly example lacks scope: any while its comment offers the machine-local profile file as a home. Copied there, each repo gets its own marker, so the multi-million-token self-check runs once per repo per quarter instead of once.
  - Proof: Copied the entry into a scratch profile routines file: copy of routine-due.sh listed skills-quarterly as due separately in two repos (no scope: any).
- `check/scripts/skills_check.py:34` (medium): The 'full review of the whole plugin' never gives the Go gh shim (_gh/go, about 1370 lines, the code that picks the account a gh call uses), hud/web/index.html or hooks/ask-skills.txt to any reviewer, and nothing in the report says they were left out.
  - Proof: Ran scan on a copy: 18 batches, 503 files, no .go/.html/.txt; _gh/go, hud/web/index.html, hooks/ask-skills.txt exist and the report names no exclusions
- `check/verbs/skills.md:78` (low): A 'lesson came back' finding can never be proven, so it is always dropped. Its file is ccxp-lessons.jsonl with line 0 (not in the clone), its text names only ids, and the checker is told to open the file at the line and never to use a real profile. The step never says to hand the checker the lesson text from lessons.came_back in the scan.
  - Proof: Repeated-lesson fixture gives file ccxp-lessons.jsonl line 0, proof empty, ids only, and skills.md hands the checker no text; 'never' is overstated since <run>/scan.json holds lessons.came_back
- `check/verbs/skills.md:94` (low): Low findings that nobody checked can be filed as tasks without asking, although only proven findings should become tasks. The step says to group all 'kept' findings, the gate keeps low ones unverified, and a group made only of them takes one of the 12 task places.
  - Proof: Ran gate with one unchecked low finding in a group: tasks=1, proven=0, problems=[]; needs the agent to group lows, and they sort after severe/medium
- `check/verbs/skills.md:74` (low): The extra reviewer for a previous report without a record cannot be briefed as written: no output file, no id prefix or finder name (the brief's <batch> has no value for it), no rule for turning a report item into file and line (the gate drops a finding without an existing file), and no place for its 'mended' answers, which the gate does not count. On this repository this case applies now (the last report has no record).
- `check/verbs/skills.md:67` (low): The reviewer is asked for a 'unit' per finding but is given only a file list: nothing says which unit a file belongs to or which files are of a vendored unit (scan batches list unit names and files separately; persona, aliases and vendored are not folder names). A wrong unit is stored in the record and used to filter rechecks of an --only run.
- `check/verbs/skills.md:111` (low): Reviewers' free-text 'what' goes into findings.json, which is copied into a repository that may be public, but the reviewer brief never tells them to leave local paths and personal names out; the lint run before the push cannot catch names without a configured list.
- `check/verbs/skills.md:112` (low): The secret check before the public push can look at the wrong repository: the lint is given <clone>, '/check secrets' is not, it takes no repo argument and runs on the current folder, and the text does not say to run it inside the clone at this point ('in the clone' only introduces the next step). It then reports clean without having read the report or task files.
- `check/verbs/skills.md:94` (low): Step 5 asks to group the 'kept' findings before anything says which are kept: only the gate decides that, and the text shows only the gate call that already needs the groups file (the session learns it from 'not a kept finding' errors). It also gives no rule for a run with no new task, where the stage command with no ids ends in a usage error.
- `check/verbs/skills.md:22` (low): The cost estimate is far off for a first full run: 19 reviewers and 171 severe or medium findings needed 7 checkers, not about 4.
- `check/verbs/skills.md:49` (low): The reviewer rules do not stop a test from running a repository script against the reviewed clone: in this run one test fetched and switched branch in the clone (content unchanged).
- `check/verbs/skills.md:88` (low): No step covers a reviewer or checker that hangs: one checker wrote nothing for 20 minutes and had to be stopped and started again.
- `check/scripts/skills_check.py:755` (low): Within one severity the gate fills the 12 task places by the number of findings in a group, so a small but important group loses to a large minor one.

## Wanted

- All shipped code is in a reviewer batch or listed as left out; the routine example has scope: any; every step of the verb can be followed as written.

## Test that is red today

- BATS: the scan's batches contain _gh/go and hooks/ask-skills.txt, or the report lists them as excluded.
