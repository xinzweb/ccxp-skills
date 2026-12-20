> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support reject <issue-ref> --reason wontfix|duplicate`: close as wontfix or duplicate.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md) (`--reason wontfix|duplicate` only) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh reject` is the only writer of labels.
