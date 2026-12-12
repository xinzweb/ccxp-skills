---
status: Done
estimation: 1
source: owner request 2026-11-09 (decision d12)
description: Next-item context files are named n<k>-<slug>-T<taskid>.md; ledger.sh warns softly, persona states the rule
---

# T20261109-107704: Ledger context file naming for Next items

## Problem

- Owner (2026-11-09): "the context file name should be n###-slug-T########-######.md ... the n### in the context file name will help us reference to the next item easily."
- Rule: a Next item's context file is `n<k>-<slug>-T<taskid>.md` (T part omitted without a task); reserve the ref with `ledger.sh ref next n`, write the file, then `next add --ref n<k> --context <file>`.
- Done when: `ledger.sh next add` warns (stderr, exit unchanged) on a non-matching name with BATS coverage, `hud/scripts/ledger.md` and `hud/README.md` document it, and the ccxp-agent persona states it (second PR, under ~600 bytes).
- Out of scope: renaming existing context files (owner's local state), a version bump or release.

> Superseded by [T20261121-359191](2026-12-11-T20261121-359191-context-file-naming-n-r-t-slug.md): the name is now `n<k>-r<job>-t<taskid>-<slug>.md` (d142). This history is unchanged.

## Closed (2026-12-11)

- Superseded and already shipped, no code change in this close: the rule moved on to d142 (`n<k>-r<job>-t<taskid>-<slug>.md`, never the older `-T<taskid>` suffix), done by [T20261121-359191](2026-12-11-T20261121-359191-context-file-naming-n-r-t-slug.md) in b0840fa (ledger.sh header, `next add` warning, `ctxname`, `hud/scripts/ledger.md`, `hud/README.md`, `tests/ledger.bats`), cc2cef2 (persona) and 4dee229 (persona size trim), all on `main`.
- Verified 2026-12-11 on main: `ledger.sh` warns on a name lacking `n<k>-` (exit unchanged); `agent-pairing/hud-ledger.md` "Naming (d142)" states the rule, which the persona points to.
- Out of scope held: no renames, no version bump, no release.
- Follow-ups filed: none.
