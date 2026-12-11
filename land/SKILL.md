---
name: land
description: Use when the user explicitly asks to land, commit and push, or open a PR for the current uncommitted changes — alias for /gcpr
argument-hint: "[commit-message-or-description] [--no-isolate]"
---

`/land` is an alias for [`/gcpr`](../gcpr/SKILL.md) — same workflow (group commits, branch, push, open PR, hand off to `/address-pr`), just a more natural name (`gcpr` is an abbreviation `skill-conventions` §2 would otherwise steer away from).

## Argument

Same as `/gcpr`'s — forward `$ARGUMENTS` unchanged.

## Workflow

**Self-isolation (write path only; always).** Run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire $(date +%Y%m%d%H%M%S) land)` and run everything from `$WORK` (absolute paths, no fallback to this clone on failure); first carry the changes over (`git diff HEAD --binary | git -C "$WORK" apply --index`, plus `git ls-files -o --exclude-standard`) and leave the originals untouched; after the merge `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. `/drive` and `/new-task` pass `--no-isolate`.

Invoke the `gcpr` skill directly and follow it exactly. Do not duplicate its steps here — this file exists only so `/land` resolves to something; `gcpr/SKILL.md` is the single source of truth.
