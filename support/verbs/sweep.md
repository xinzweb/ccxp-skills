> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support sweep <repo> [--days 14] [--apply]`: auto-close timed-out deliveries.

Read section 7 of [`../lifecycle.md`](../lifecycle.md) (delivered timeout, dry run unless `--apply`; it takes `<owner>/<repo>`, not an issue) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `sweep.sh` lists, and with `--apply` closes through `transition.sh autoclose`.
