---
name: session
description: Use when the user explicitly asks to show or change this session's anchor (its chosen name), e.g. "/session anchor", "/session anchor pointer"
argument-hint: "anchor [<name>]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

A session's anchor is the name it was given at start (`CCXP_ANCHOR=<name> ccx`, else the start folder's repo name). It keys the session folder, ledger and bus address and does not change on `/repo switch`. This skill reads or changes it; the registry logic lives in `<skills-root>/_session/session.sh`.

## Argument

- `anchor` — print this session's anchor.
- `anchor <name>` — rename it to a free anchor; also the way out for a session that started `unanchored` because its anchor was held.

## Workflow

1. `bash <skills-root>/session/scripts/anchor.sh [<name>]` (runs `_session/session.sh anchor`); show its output.
2. Exit `2`: the name is invalid (letters, digits, `.`, `_`, `-`, at most 40, not starting with a dot or dash). Exit `3`: the name is held by a live session (the message lists free anchors) or its folder exists and this session's own folder is not empty. Exit `1`: the session could not be resolved. Say so; never retry with another name unasked.
3. After a rename, a shell that still has the old name in `CCXP_SESSION` keeps resolving (the old name stays in the record's `aliases`).

Design: `dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`.
