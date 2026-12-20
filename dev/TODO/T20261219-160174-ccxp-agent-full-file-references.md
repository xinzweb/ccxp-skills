---
status: Design
estimation: 1
source: owner request via the ccxp-agent, 2026-12-19
description: ccxp-agent shows only FULL file references - a GitHub URL if pushed, else an absolute path from /
type: feature
claimed_by: cc1-50ac6891:7575622de9b0a86f
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261219-160174: ccxp-agent shows full file references (URL if pushed, absolute path if local)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner ask: when the ccxp-agent shows a file reference, it must be a FULL reference.
  - File merged into the repo's default branch: show the GitHub URL on the default branch.
  - Anything else (local only, on an unmerged PR or feature branch, in a `/tmp` clone): show the full path from `/`.
- Owner correction (2026-12-19): "pushed" means MERGED into the default branch, not merely pushed.
  - Reason, in the owner's words: "I don't review PR anymore, and I only check the files on the 'default' branch."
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
  - On `origin/<default>` (path exists there and the local content matches): `https://github.com/<owner>/<repo>/blob/<default>/<path>`, plus `#L<n>` when a line is cited.
  - Not on `origin/<default>`: absolute path from `/`.
- **Open design points**:
  - How to decide "merged": the path exists in `origin/<default>` after a fresh `git fetch`; test with `git cat-file -e origin/<default>:<path>` (or `git ls-tree`), not `git branch -r --contains`.
  - Resolve `<default>` from `origin/HEAD` (`git symbolic-ref refs/remotes/origin/HEAD`), never a hard-coded `main` (strip `refs/remotes/origin/`; if `origin/HEAD` is unset, `git remote set-head origin -a`).
  - Compare content too: a file edited locally after the merge is local WIP, so show its absolute path (or mark it modified).
  - Commit-sha pinning (permalink) is optional: the owner reads the default branch, so a branch URL is the baseline; decide at design time whether to pin.
  - Files on unmerged PR or feature branches, and in `/tmp` clones, count as local.
  - Private-repo URLs are fine.
  - Helper script: given a path, print the URL or the absolute path, and exit non-zero when the input cannot be resolved (a bare name that matches no file).
  - Bats test plan: path on `origin/<default>` gives a URL; untracked file, file only on a feature branch and file in a `/tmp` clone give an absolute path; `#L<n>` anchor; relative and `~` inputs resolve to absolute; a bare name resolves when exactly one file matches, else non-zero; non-`main` default branch; locally modified file.
  - Persona size: `tests/agent_pairing.bats` caps `assets/ccxp-agent.md` at 48500 bytes (now about 38.4 KB); keep the rule to a few lines and put detail in a doc under `agent-pairing/`.
  - Job prompts (`agent-pairing/job-prompt.md`) carry the same rule so job reports comply.
  - A test or lint check on the persona and job-prompt text, if feasible.
- **Interplay with existing rules**:
  - `agent-pairing/line-numbers.md`: prefixes precede the reference; the URL or path must stay clickable after the prefix, as `file://` lines do now.
  - The plain `file://` line that `ledger.sh reply` prints for context files: the persona says never to repeat the path in reply text; decide whether that line stays `file://` (local, already absolute) or becomes a URL once the file is pushed.
