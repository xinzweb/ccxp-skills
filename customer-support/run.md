# `/support run <issue-ref> [--plan] [--until <step>]`

Orchestration prose for the `run` subcommand. Design:
[customer-support-run-design.md](../dev/docs/customer-support-run-design.md).
`<skills-root>` and `<owner>/<repo> <number>` are resolved as in [`../support/lifecycle.md`](../support/lifecycle.md).

`run` is a **stateless loop**: observe durable facts, ask the planner for the next
step, execute that one step, re-observe. v1 stops at `delivered`.

## Hard rules (no flag overrides any of these)

- Every label write goes through `transition.sh`. Never call `labels.sh apply`/`toggle`.
- Never run `accept`, `reject`, `autoclose`, `sweep --apply`, `request-confirm`, or close an issue.
- Never read `SUPPORT_TEAM_LOGINS`, never pass `--actor`, never use `--force`.
- `triage` passes `--task <repo>#T<id>` so the internal support team sees the tracking comment (d99: the support repo is internal-only; do not pass `--no-task-comment`).
- Customer text is never posted without a draft file and a matching approved hash.
- Dry-run only on a test issue until the owner enables real runs; use fixtures and mocks in tests.

## 1. Observe

Gather the planner's facts; each is read-only.

| Flag | Source |
|---|---|
| `--kind`, `--issue-state` | `parse-issue-url.sh`, `gh issue view --json state,url`; a PR URL is `pr`, a repo other than the support repo is `non-support` |
| `--label` | `transition.sh`'s `cs-labels-primary` (single `status:*` label, `none` if absent) |
| `--task`, `--pr` | task whose `source-url:` equals the issue URL (the `/task new <link>` dedup key); its status; PRs on the task branch |
| `--evidence` | `ok` only after step "evidence" below verified every URL |
| `--draft` | `draft_reply.sh check <file>` exit 0 is `approved`; a file without a matching hash is `unapproved` |
| `--awaiting-customer`, `--customer-comment-after-delivery` | issue comments and labels |
| `--marker` | `bash <skills-root>/customer-support/scripts/delivery_marker.sh check-issue <owner>/<repo> <number>` |

**Marker trust (mandatory).** `run_plan.sh` trusts `--marker`. The marker counts only when the
`<!-- cs-delivered -->` comment was written by the account running `run`; a customer comment
containing the marker text is `no`. A bot or app account that posts the comment will not match `gh api user`; the result is `no` (fails closed), never a false `yes`. Always take `--marker` from `delivery_marker.sh`, never from a
text search of the thread. If it exits 1 (own login or comments unreadable), stop with `NEEDS INPUT`.

## 2. Plan

```bash
bash <skills-root>/customer-support/scripts/run_plan.sh --label <l> --task <t> ... # NEXT=<step> REASON=<text>
```

`run --plan` prints this line and stops. `--until <step>` stops before executing that step.

## 3. Execute one step, then go back to 1

| `NEXT=` | Action |
|---|---|
| `intake` | `/task new <issue-url>` (dedups on `source-url:`; posts nothing) |
| `triage` | `transition.sh triage <owner>/<repo> <number> --task <task-repo>#T<id>` (posts the tracking comment) |
| `start` | `/task claim T<id>` (a held claim: report, do not force), then `transition.sh start ...` |
| `drive` | `/drive T<id>` for the backing task |
| `evidence` | Release with an SBOM: `links.sh`. No SBOM: `artifact_evidence.sh resolve <hub-clone> <repo> <dest-slug>`. Then `check-repo` (artifact must be in the customer-visible repo, else refuse), `platform-check` against the issue, `verify-urls`. Any failure: `NEEDS INPUT` |
| `draft` | Write the reply text, `draft_reply.sh draft <issue-ref> <text-file>`; lint failure fixes the text |
| `await-approval` | Show the draft path, then `NEEDS INPUT: approve this reply?`. Only after a human says yes: `draft_reply.sh approve <file>` |
| `deliver` | `draft_reply.sh check <file>` must pass; run `transition.sh deliver ... --urls <verified urls>` (or `--release <sbom> <label>`) FIRST (its gate may refuse and then nothing customer-visible exists); only after it succeeds post that exact file as the comment. On resume at `done`, if no team comment carries the approved draft text, `NEEDS INPUT` (the post may have failed after the label moved) |
| `stop`, `done`, `report-*` | Report and exit; `report-premature-delivery` and `report-unmarked-delivery` mean someone self-reported, never repair them |

Hard-gate actions (real build dispatch, tag push, registry promote or `cloudsmith cp`, manifest
change, posting customer text) each print a dry-run first and need their own approval for
(issue, action, target), expiring with the session. `cloudsmith cp` stays a dry run unless the
human approved and `CS_EVIDENCE_EXECUTE=1` is set for that one call.

## 4. Report (at most 10 lines, never prompt)

```
OUTCOME: <step executed or reported>
STATE: <label>, task <id|none>, PR <n|none>
DONE: awaiting support team          # or
NEEDS INPUT: <one question> (artifact: <path>)
```

`NEEDS INPUT` points: draft approval, each hard-gate dry-run, a missing credential (never ask for
the secret), an ambiguous artifact, a closed issue or PR URL. A long build ends with
`OUTCOME: waiting on run <id>`; resume by running `run <ref>` again.
