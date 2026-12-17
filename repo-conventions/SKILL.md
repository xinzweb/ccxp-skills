---
name: repo-conventions
description: "Use when the user types /repo-conventions: deprecated alias for /repo conventions, use /repo conventions instead"
argument-hint: "[check|sync|show|setup {team|solo}]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/repo-conventions` is a deprecated alias for `/repo conventions`. The verb's scripts and templates still live in this directory, so every path to them keeps working: `lint.sh`, `mode.sh`, `lint_deprecations.py` and the other `lint_*.py` checks, `templates/`.

## Argument

Same as `/repo conventions`: `[check|sync|show|setup [team|solo] [--skip-ci-check] [--yes]]`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/repo-conventions/scripts/deprecated.sh` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/repo/verbs/conventions.md` and follow it exactly, with the arguments unchanged.
