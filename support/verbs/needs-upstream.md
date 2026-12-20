> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support needs-upstream <issue-ref> on|off`: flag or clear needs-upstream.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md) (a GitLab tracking-link comment is required when turning it on) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh needs-upstream` is the only writer of labels.
