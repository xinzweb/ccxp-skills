> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support audit <repo>`: read-only label invariant check.

Read section 6 of [`../lifecycle.md`](../lifecycle.md) (read-only; it takes `<owner>/<repo>`, not an issue) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `audit.sh` is read-only and never writes.
