---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Gaps in /check skills before it runs by itself each quarter"
claimed_by:
claimed_role:
claimed_session:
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

## TLDR

- **Type**: bug
- **Problem**: the quarterly self-check leaves shipped code unread without saying so, and several steps of its verb cannot be followed.
- **Solution**: review every shipped file or name it as left out; move what the session had to guess into the script; say each missing step once in the verb.

## Context

- Design approved in-conversation 2026-12-31 (the owner: "84 go"); no design PR.
- The verb was first run on 2026-12-30; the thirteen bullets above are what that run met.
- Each scan and gate test was red before its mend (`main` at b1ab1b58); the mended verb was then followed by a fresh agent (`--only _files,journal-compact --dry-run`), which reached step 7.

## Root cause

- `dd3dfab4` (T20261230-617903) added the verb and the script together: the extension list at `check/scripts/skills_check.py:34` was written from the common file types, and the verb's text was not followed by anyone who had not written it. Oversight.

## Solution

- Scan: `.go`, `.txt`, `.html` and `.css` are reviewed; `left_out` names every other shipped file; each batch says which unit its files are in.
- Gate: a finding's unit comes from its file; a group with nothing proven in it makes no task; within a severity the order of the groups file stands.
- Verb: one sentence for each missing step (the checker's text for lessons and notes, the extra reviewer's name and files, the public-repo rule, the folder the secret check runs in, the order of gate and grouping, no new task, a hung agent, tests only in a copy), and the trial's findings.
- Routine example: `scope: any`.
- Rejected: a second extension-less crawl of the repository (the scan would read images); letting the gate drop unproven `low` findings (they are still worth a list).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `check/scripts/skills_check.py` | `34`, `755` | what is reviewed; the order of tasks |
| `check/verbs/skills.md` | `22`-`112` | the steps |
| `agent-pairing/routines.examples.yml` | `34` | the quarterly entry |

## Test plan

- [x] `tests/check_skills.bats`: the eight new cases
- [x] `tests/check_router.bats`, `tests/routine_due.bats`, `tests/routine_check.bats`
- [x] a fresh agent follows the verb on two small units, filing nothing

## Done criteria

- [x] `_gh/go`, `hud/web/index.html` and `hooks/ask-skills.txt` are in a batch, or a file is named in `left_out`: `tests/check_skills.bats`
- [x] the routine example has `scope: any`: `tests/check_skills.bats`
- [x] every step the trial met can be followed: `check/verbs/skills.md`

## What a user will notice

- The quarterly self-check reads the Go `gh` shim, the HUD web page and the skill-ask list too, and names any shipped file it did not give to a reviewer.
- It files no task from findings nobody proved, keeps your order of tasks within one severity, and the example routine runs it once per profile, not once per repo.

## Closed (2026-12-31)

- Shipped in the pull request that carries this note: all thirteen bullets, plus what a fresh agent could not follow when it tried the verb and what a review found. No version bump here.
- The trial was `--only _files,journal-compact --dry-run`: it reached step 7 and filed nothing. A full run with the new text has not been made, and the added sentences were not tried again cold.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; each scan and gate fault had a red test before its mend
- Verification (`/check done`): by hand, the affected bats files, the trial run and CI on the pull request
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no as a skill; an independent review, its two findings mended
