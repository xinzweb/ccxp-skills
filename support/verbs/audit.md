> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support audit <repo>`: read-only label invariant check.

Read step 1 of [`../lifecycle.md`](../lifecycle.md) and its section 6 (read-only) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh audit` is the only writer of labels.
