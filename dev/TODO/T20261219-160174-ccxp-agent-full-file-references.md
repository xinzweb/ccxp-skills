---
status: Open
estimation: 1
source: owner request via the ccxp-agent, 2026-12-19
description: ccxp-agent shows only FULL file references - a GitHub URL if pushed, else an absolute path from /
type: feature
---

# T20261219-160174: ccxp-agent shows full file references (URL if pushed, absolute path if local)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner ask: when the ccxp-agent shows a file reference, it must be a FULL reference.
  - File already pushed to the GitHub remote: show the URL.
  - File still local: show the full path from `/`.
- Today a reply can carry a bare filename, a relative path or a `~` path, which the owner cannot click or paste.
- Done looks like:
  - Persona and job prompts state the rule.
  - A helper resolves pushed-or-local for a path.
  - A bats test covers the resolution and a lint guards the persona text.

## Design (dispatcher's thoughts, to verify at design time)

- **Duplicate check**: no existing task or persona rule on full file references (grep of `dev/TODO`, `dev/PARKING`, `agent-pairing/`).
- **Scope**: the ccxp-agent persona (`agent-pairing/assets/ccxp-agent.md`) and its reply rules.
  - Includes context-file links and job reports.
- **The rule**:
  - Never a bare filename, a relative path or a `~` path.
  - Pushed file: GitHub blob URL, preferably pinned to a commit sha (permalink), else a branch.
  - Local file: absolute path from `/`.
- **Open design points**:
  - How to decide "pushed": the file is tracked and its commit is contained in a remote ref (`git branch -r --contains`, or `git ls-remote`).
  - Files on unpushed branches or in `/tmp` clones count as local.
  - Private-repo URLs are fine.
  - Add a line anchor (`#L12`) when a line is cited.
  - A small helper script plus a bats test for the pushed-or-local resolution.
  - Persona size: `tests/agent_pairing.bats` caps `assets/ccxp-agent.md` at 48500 bytes (now about 38.4 KB); keep the rule to a few lines and put detail in a doc under `agent-pairing/`.
  - Job prompts (`agent-pairing/job-prompt.md`) carry the same rule so job reports comply.
  - A test or lint check on the persona and job-prompt text, if feasible.
- **Interplay with existing rules**:
  - `agent-pairing/line-numbers.md`: prefixes precede the reference; the URL or path must stay clickable after the prefix, as `file://` lines do now.
  - The plain `file://` line that `ledger.sh reply` prints for context files: the persona says never to repeat the path in reply text; decide whether that line stays `file://` (local, already absolute) or becomes a URL once the file is pushed.
