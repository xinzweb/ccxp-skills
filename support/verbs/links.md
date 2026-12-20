> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support links <issue-ref>`: resolve and HTTP-verify partner download links.

Read step 1 of [`../lifecycle.md`](../lifecycle.md) and its section 4 (cross-repo link worker) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh links` is the only writer of labels.
