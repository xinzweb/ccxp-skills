> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support request-confirm <issue-ref>`: nudge comment on a delivered issue.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md), its "The nudge comment" section and its section 4 (`links`, re-run first for a release issue with a dead link) and follow it exactly, with the arguments unchanged.
The script posts nothing: without the comment step nobody was nudged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh request-confirm` is the only writer of labels.
