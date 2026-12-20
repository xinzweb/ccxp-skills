> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support triage <issue-ref> [--task <repo>#T<id>]`: status:new to triaged.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md), plus its "Tracking comment (`triage --task`)" section, and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh triage` is the only writer of labels.
