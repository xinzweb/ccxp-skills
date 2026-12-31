---
status: Done
estimation: 1
source: trials of the merge gate, 2026-12-31
type: bug
description: "The hold gate lets common hold wording through"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261231-322624: The hold gate lets common hold wording through

## Problem

- `address-pr/scripts/hold-gate.sh` reads a statement only at the start of a line, so a PR that plainly says it must wait is merged:
  - "Please do not merge until the vendor answers." and "WIP: do not merge".
  - A title ending in "(do not merge)" or "[DO NOT MERGE]".
  - A second sentence on a line, "Adds x. Do not merge until Friday.", and a table cell "| Do not merge |".
- Done when those are held (exit 31), prose that only mentions the words stays free, and the texts of the last 100 merged PRs are not held.

## Closed (2026-12-31)

- Held now: statements behind a please, WIP, Draft, Note, Important, Status or warning sign; at a table cell, a later sentence or after a [tag]; in the title after a bracket, or ending it after a colon, comma or dash. awk runs in the C locale (gawk 5.4 with no locale matched no word).
- Trial: none of the last 100 merged PR texts is held.
- Still passes (known limits): "This is WIP, do not merge.", "DNM", a table cell holding only "Hold", a title with "- hold" or "- do not merge until <when>", emoji other than the listed warning signs.
- Quality regression (max_fn_lines,file_loc): the added wording rules; the gate stays one script.

## Skills invoked

- drive, pr (by their scripts)
