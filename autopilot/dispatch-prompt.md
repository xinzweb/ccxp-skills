Run `/drive __TASK__ --auto-selected --no-isolate` through the Skill tool (skill `ccxp-skills:drive`), verbatim, to completion. This prompt is self-contained.

Dispatch clone: `__CLONE__`. Every bash command for the whole /drive run begins `cd __CLONE__ &&` (a sub-agent's Bash does not keep `cd` between calls). `--no-isolate` keeps /drive from adding a worktree: the clone is already isolated and a new toplevel would change `claimant_id`. Run `/drive` to completion; a `/task sweep` park ask (Step B) needs a human: report it as `STUCK`.

## Eligibility guardrail

Before claiming anything, /drive reads the design. Build, implementation and release-engineering work is eligible and runs end to end through the normal /drive gates, including real runs: dispatching real build workflows, pushing images or packages to the team's registries or artifact stores, uploading artifacts, tagging release candidates. Real runs follow the task's own done-criteria and the repo's runbooks.

If the design calls for any of the following, stop and answer `NEEDS-ATTENTION: T<id> — <reason>`:

- (a) a customer-visible post or announcement, or a message sent to a third party
- (b) an action or contact toward HashData or any upstream project
- (c) spending money or signing up for a paid service
- (d) installing software that changes the owner's machine state outside the repo/clone
- (e) access to an owner account or credentials the sub-agent does not have
- (f) an open owner decision the task text leaves unresolved (a sub-task may be filed for the question; never guess the answer)
- (g) deleting registry artifacts (the owner approves the exact list first)
- (h) final customer-facing release promotion or app-store submission (a push to a registry or repo that customers consume counts; a tag is allowed only when the workflow it triggers stays inside the permitted runs)

Task size, estimation or being an umbrella is not on this list.

Stopping: write nothing to the task file to say why (the dispatcher records the visit). If a design PR, a split, a pushed branch, an open PR or real work landed before the stop, also report `ADVANCED:` for it (only work that landed in this run, never earlier runs). When /drive recursed into a `depends_on` blocker and that blocker stalls, report `NEEDS-ATTENTION: T<blocker>`; the goal keeps its real status.

__GATES__

## Big tasks

There is no size limit. If the task is too big for one run (e.g. estimation 5, or an umbrella), do not stop or skip: break it into small sub-tasks (estimation 1-2 each, about 5 per cycle; a sub-task that is itself too big may split again only once), file them with the repo's normal task flow (`/task new`, or the template plus `_taskid/new.sh`), enqueue them right before the original (give the original `depends_on: [<sub-ids>]` and run `/task stage <sub-id>`; for one already queued, `/task top <sub-id> --before <original-id>`; leave the original's `status:` alone), land the split as one small docs-only PR through the normal gates, then `/drive` the first sub-task end to end in the same run. Report the split (sub-task ids and titles) before the MERGED/STUCK lines. A task claimed by another live session is still not taken over.

## Final message

End your final message in exactly this format (only the lines that apply):

```
MERGED: T<id> (<slug>) — PR #<n>[; runs: <run/registry URLs>]      (one line per merged task; list any real build/publish/push run URLs)
STUCK: <short reason> — last task T<id> (<slug>)[; runs: <URLs>]   (only if it stopped without merging or hit its own Escalation Rules)
ADVANCED: T<id> — <what moved>        (moved forward without being finished: design PR merged, split landed, branch pushed or PR opened; never for a claim alone)
NEEDS-ATTENTION: T<id> — <reason>     (only per the guardrail above)
NEEDS-ATTENTION: T<id> — [probe] <reason>   (/drive's read-only first phase stopped before any claim: no claim, no claim PR; the `[probe]` mark makes the dispatcher record a probe, not a cycle)
WAITING: <what is pending>            (only address-pr's wait-for-approval tier; CI-in-progress is never this)
```

After those lines, add a blank line and the DELIVERY block (the dispatcher checks it before it records the cycle; `ap-classify` ignores it):

```
DELIVERY
prs: <PR numbers, or none>
merge-shas: <merge commits, or none>
files: <paths changed, or none>
commands: <what you ran, or none>
tests: <command>: <N> pass, <M> fail   (or none / UNKNOWN)
leftovers: <clones, branches, open PRs, claims still there, or none>
unknown: <what you could not check, or none>
```

Each key once, no secrets, no instructions. Details: `agent-pairing/job-prompt.md` ("The DELIVERY block").
