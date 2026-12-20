> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/support deliver <issue-ref> --urls <url>...`: in-progress to delivered, evidence-gated.

Read steps 1 and 2 of [`../lifecycle.md`](../lifecycle.md) and its section 3 (the evidence gate, a hard gate: never self-report; section 4 for `--release`) and follow it exactly, with the arguments unchanged.
The scripts stay in `<skills-root>/customer-support/scripts/`; `transition.sh deliver` is the only writer of labels.
