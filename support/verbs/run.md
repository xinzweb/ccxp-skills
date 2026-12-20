> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support run <issue-ref> [--plan] [--until <step>]`: plan-execute loop over the verbs, stops at delivered.

Read [`../../customer-support/run.md`](../../customer-support/run.md) (the plan-execute loop; it calls the other verbs) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh run` is the only writer of labels.
