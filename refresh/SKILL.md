---
name: refresh
description: Use when the user explicitly asks to refresh a task, PR or issue — what changed in the repo since it was last touched, which citations in it went stale, and which skills now fit it better
argument-hint: "<T<id>|PR#|issue#> [--since <ref|date>]"
---

# Refresh

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Report-only: show what moved since an item was last looked at and what in it now looks stale. Never edit the item.

## Argument

- `T<id>`: a task in `dev/TODO/` or `dev/JOURNAL/`.
- `<number>`: a PR if `gh pr view` finds it, else an issue.
- `--since <ref|date>`: override the baseline with a commit-ish or a date.

## Workflow

### 1. Run the report

```bash
bash <skills-root>/refresh/scripts/refresh.sh <id> [--since <ref|date>]
```

- "Last touched" (the baseline):
  - task: the last commit that touched its task file, so a frontmatter edit counts as a look;
  - PR or issue: the newest commit at or before its `updatedAt`.
- Output sections: `SINCE`, `CHANGES`, `STALE`, `SKILLS`.
- `STALE` classes for every repo path the item cites:
  - `gone`: the path no longer exists (with a rename hint when git saw one);
  - `drifted`: a cited `path:line` whose file changed since the baseline, so the line may have moved;
  - `changed`: a cited path touched since the baseline.

### 2. Judge

- For each `gone`/`drifted`/`changed` row, open the cited spot and decide whether the item's claim still holds.
- Read the item against `SKILLS` and name any skill that fits it better than what it says to use (one may not have existed when the item was written).
- Scan `CHANGES` for commits that touch the item's subject without being cited.

### 3. Report

Print one summary: baseline, what changed, each proposed edit as "where, old, new, why", and suggested skills. Ask before applying anything.

## Important Notes

- Report-only in v1: no auto-fix of line drift, since a mechanical fix can hide a change that needs judgment.
- The `STALE` pass is a text match on the item body (and PR/issue comments), so a path in prose without a `/` or extension is not seen.
- Exit codes: `2` usage, `3` item or repo not found.
