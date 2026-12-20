> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support autoclose <issue-ref> [--days N]`: per-issue timeout close.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md) and its section 7 (not an acceptance) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh autoclose` is the only writer of labels.
