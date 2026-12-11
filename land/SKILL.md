---
name: land
description: Use when the user explicitly asks to land, commit and push, or open a PR for the current uncommitted changes — alias for /gcpr
argument-hint: "[commit-message-or-description] [--no-isolate]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/land` is an alias for [`/gcpr`](../gcpr/SKILL.md) — same workflow (group commits, branch, push, open PR, hand off to `/address-pr`), just a more natural name (`gcpr` is an abbreviation `skill-conventions` §2 would otherwise steer away from).

## Argument

Same as `/gcpr`'s — forward `$ARGUMENTS` unchanged.

## Workflow

**Self-isolation (always).** Run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire $(date +%Y%m%d%H%M%S) land)` and run everything from `$WORK` (absolute paths; never fall back to this clone); first carry the changes over (`git diff origin/main --binary | git -C "$WORK" apply --index` covers committed and uncommitted work, plus `git ls-files -o --exclude-standard`; `gcpr` step 3 then renames the worktree branch), and tell the user the originals stay in the primary clone to discard; strip `--no-isolate` from the arguments first; after the merge `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. `/drive` and `/new-task` pass `--no-isolate`.

Invoke the `gcpr` skill directly and follow it exactly. Do not duplicate its steps here — this file exists only so `/land` resolves to something; `gcpr/SKILL.md` is the single source of truth.
