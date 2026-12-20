---
status: Done
estimation: 1
source: owner request via the ccxp-agent, 2026-12-19
related: agent-pairing/line-numbers.md, tests/agent_pairing.bats
description: ccxp-agent shows only FULL file references - a default-branch GitHub URL if merged, else an absolute path from /
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261219-160174: ccxp-agent shows full file references (default-branch URL if merged, absolute path if not)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: replies carry bare filenames, relative or `~` paths the owner cannot click or paste.
- **Solution**: a helper prints a default-branch URL for a merged, unmodified file, else the absolute path from `/`; persona and job prompts state the rule.
- **Decided (owner, 2026-12-19)**: a modified file shows its absolute path; URLs are never sha-pinned.

## Problem

- Owner ask: when the ccxp-agent shows a file reference, it must be a FULL reference.
  - File merged into the repo's default branch and unmodified locally: the GitHub URL on the default branch.
  - Anything else (local only, modified, on an unmerged PR or feature branch, in a `/tmp` clone): the full path from `/`.
- Owner correction: "pushed" means MERGED into the default branch, not merely pushed.
  - Reason, in the owner's words: "I don't review PR anymore, and I only check the files on the 'default' branch."
- Today a reply can carry a bare filename, a relative path or a `~` path (`agent-pairing/assets/ccxp-agent.md` has no rule against it).

## Context

- **Duplicate check**: no existing task or persona rule on full file references (grep of `dev/TODO`, `dev/PARKING`, `agent-pairing/`).
- **Scope**: the persona (`agent-pairing/assets/ccxp-agent.md`), job prompts (`agent-pairing/job-prompt.md`), context-file links and job reports.
- **Interplay**:
  - `agent-pairing/line-numbers.md`: prefixes precede the reference; the URL or path must stay clickable after the prefix, as `file://` lines do now.
  - The plain `file://` line `ledger.sh reply` prints for context files is already absolute; the persona says never to repeat the path in reply text.

## Plan

- **Rule**:
  - Never a bare filename, a relative path or a `~` path.
  - Merged and unmodified: `https://github.com/<owner>/<repo>/blob/<default>/<path>`, plus `#L<n>` when a line is cited.
  - Everything else: absolute path from `/`.
- **Decisions (owner, 2026-12-19)**:
  - Locally modified file: "locally modified file shows with full path '/'".
    - Modified = differs from `origin/<default>`; a file edited after its merge is local WIP, so it never gets a URL.
  - No commit-sha pinning: "Since we use the 'default' branch, hence no need to pin the commit sha".
    - URLs always use the default branch name, never a permalink.
- **Helper** (a script under `agent-pairing/scripts/`): given a path, print the URL or the absolute path; exit non-zero when the input cannot be resolved (a bare name that matches no file).
  - Merged test: after a fresh `git fetch`, `git cat-file -e origin/<default>:<path>`, not `git branch -r --contains`.
  - Modified test: the working-tree file differs from `origin/<default>:<path>` (`git diff --quiet origin/<default> -- <path>`); an untracked file is local.
  - `<default>` from `git symbolic-ref refs/remotes/origin/HEAD` (strip `refs/remotes/origin/`); if unset, `git remote set-head origin -a`; never a hard-coded `main`.
  - A bare name resolves when exactly one file matches, else non-zero.
- **Edge cases (verified by review, decided here)**:
  - Host: the URL host comes from `origin`; only a `github.com` origin (ssh or https) yields a URL, any other host falls back to the absolute path.
  - Fetch failure: a failed `git fetch` is a warning on stderr; the helper then uses the cached `origin/<default>`, so a stale ref can only demote a URL to an absolute path or show an older merged file, never invent one.
  - A file deleted locally but present on `origin/<default>`: counts as modified, prints the absolute path (it names where the file would be).
  - A path outside any git repo (for example under `~/.claude`): absolute path, no URL.
  - A cited line: `#L<n>` on a URL; on an absolute path the caller appends `:<n>`, after any `line-numbers.md` prefix.
- **Persona and prompts**: a few lines in `ccxp-agent.md` (capped at 48500 bytes in `tests/agent_pairing.bats`, now about 38.4 KB) and in `job-prompt.md`; detail in a doc under `agent-pairing/`.
- **Rejected alternatives**:
  - Commit-sha permalinks: the owner reads only the default branch, and a sha URL points at a fixed commit while the owner reads the moving default branch.
  - A URL for a modified file: it would show the merged content, not the local WIP the owner is asking about.
  - Hard-coded `main`: breaks repos whose default branch differs.

## Root cause

- The persona and job prompts say nothing about reference form, so replies use whatever form the agent had at hand (`agent-pairing/assets/ccxp-agent.md`, `agent-pairing/job-prompt.md`: no matching rule, verified by grep).

## Repo file references

| File | Lines | Purpose |
|------|-------|---------|
| `agent-pairing/assets/ccxp-agent.md` | n/a | persona rule, a few lines |
| `agent-pairing/job-prompt.md` | n/a | same rule for job reports |
| `agent-pairing/scripts/` | new script | the resolver helper |
| `tests/agent_pairing.bats` | size cap | persona size cap and lint of the rule text |

## Test plan

- [ ] bats: path on `origin/<default>`, unmodified: prints `https://github.com/<owner>/<repo>/blob/<default>/<path>` with no sha.
- [ ] bats: locally modified file: prints its absolute path from `/`.
- [ ] bats: untracked file, file only on a feature branch, file in a `/tmp` clone: absolute path.
- [ ] bats: `#L<n>` anchor on a URL; relative and `~` inputs resolve to absolute.
- [ ] bats: bare name resolves when exactly one file matches, else non-zero.
- [ ] bats: non-`main` default branch yields that branch name in the URL.
- [ ] bats: non-GitHub origin, file outside any repo, file deleted locally: absolute path; fetch failure still resolves from the cached ref.
- [ ] lint: persona and `job-prompt.md` carry the rule; persona stays under the size cap.

## Done criteria

- [ ] Modified file shows its absolute path (bats: modified file -> absolute path).
- [ ] Unmodified merged file shows a default-branch URL with no sha (bats: unmodified merged file -> default-branch URL, no sha).
- [ ] Unresolvable bare name exits non-zero (bats: bare name matches no file).
- [ ] Persona and job prompt state the rule (lint in `tests/agent_pairing.bats`).
- [ ] `ccxp-agent.md` stays under the 48500-byte cap (`tests/agent_pairing.bats`).

## Closed (2026-12-20)

- Shipped in the PR of branch `t20261219-160174-full-refs` (design: #746, claim: #752).
- Done criteria met:
  - Helper `agent-pairing/scripts/file-ref.sh`, tests `tests/file_ref.bats` (12 cases, all pass).
  - Rule in `agent-pairing/file-references.md`, persona Style section and `agent-pairing/job-prompt.md`; persona stays under 48500 bytes and its "Writing a job prompt" section under its cap.
- Quality probe: 5 files, shellcheck clean, no regression.
- Note: `tests/gh-go.bats` fails 8 cases when run from a git worktree, with or without this change; it passes in the primary clone.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written first (13 red, then green), code-class
- Verification (`ccxp-skills:verification-before-completion`): yes, targeted bats, shellcheck, doc lint before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, design review findings answered in a PR comment
