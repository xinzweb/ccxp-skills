> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support sweep <repo> [--days 14] [--apply]`: auto-close timed-out deliveries.

Read step 1 of [`../lifecycle.md`](../lifecycle.md) and its section 7 (delivered timeout, dry run unless `--apply`) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh sweep` is the only writer of labels.
