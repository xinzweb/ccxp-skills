# Model picking (`scripts/pick-model.sh`)

The dispatcher and autopilot choose the model of a job from its kind instead of one fixed default. This table is the written instruction that permits a model costlier than the dispatcher's own (`opus`) for the kinds below.

## Usage

```bash
bash <plugin-dir>/agent-pairing/scripts/pick-model.sh <kind> [--owner <model>] [--task-file <path>] [--estimation N] [--type T] [--explain]
```

- Prints `haiku`, `sonnet` or `opus` from the table; an owner, decision or config choice may also name `fable` (the Agent tool's model enum); `--explain` prints `<model> <source>[: <detail>]` (source: `owner`, `decision`, `config`, `table`).
- Exit 2 for an unknown kind, an unknown option or a model name that is not `haiku|sonnet|opus|fable` (never a guess).
- Read-only, no network; needs `jq` for the decision and config sources (without it those two are skipped).
- Tests: `bats tests/pick_model.bats`.

## Table (defaults)

| Kind | Model | Examples |
|---|---|---|
| `lookup`, `status-probe` | `haiku` | find a path, read one file, "what is the PR state" |
| `docs`, `record-answers`, `code`, `review` | `sonnet` | doc edits, recording owner answers, normal repo changes, a PR review |
| `research`, `design`, `debug`, `rca` | `opus` | research synthesis, design docs, hard debugging, root-cause analysis |
| `autopilot` | `sonnet` or `opus` | see below; never `haiku` (a cycle runs a full `/drive`) |

- `autopilot` reads the task's `estimation` and `type` frontmatter (`--task-file`, or `--estimation` and `--type`, which win over the file):
  - `opus` when `estimation` is 5 or more, or `type` is `research`, `rca` or `spike`, or `type` is `bug` with `estimation` 3 or more.
  - Otherwise `sonnet`, also for a missing file, an empty id (bare `/drive --auto-selected`) or missing frontmatter.
- Autopilot call: `MODEL=$(bash <skills-root>/agent-pairing/scripts/pick-model.sh autopilot --task-file "$(ls "$CLONE_PATH"/dev/TODO/"$ID"-*.md 2>/dev/null | head -n 1)")`, then `model: $MODEL` on the Agent call and `--agent general-purpose/$MODEL` on the ledger start line.
- `fork` is not picked: it inherits the parent model.

## Choosing the kind

- Pick the kind of the work the job mainly does: a job that only reads or answers is `lookup` or `status-probe`; edits to docs or the ledger are `docs` or `record-answers`; a change to code, scripts or tests is `code`; a PR review is `review`.
- A mixed job (for example "find the bug, fix it and open a PR") takes the heaviest kind involved (`debug` here); when unsure use `code`.
- Fallback: a failing helper (non-zero exit, a missing script in a stale plugin cache) or a job that fits no kind means `sonnet`.
- Explicit `--estimation` and `--type` beat `--task-file`; a non-numeric `estimation` reads as 0.

## Overrides (first hit wins)

1. **Owner choice**: `--owner <model>`, passed when the owner named a model in the request; a full model id is mapped by the dispatcher to its alias and said in the ack. A bad value is exit 2.
2. **Decision**: an active, global decision whose whole text is `model-pick: <kind|all>=<model>` (a tier prefix such as `[T1]` is allowed). Newest first; a kind match beats `all`. Repo-scoped, retired and superseded decisions never apply. Record one only when the owner states a standing rule ("always use sonnet for research"), as the exact line: `ledger.sh decision add "model-pick: research=sonnet" --quote "<owner words>"`. Read through `ledger.sh decision list --json`, so `CCXP_DECISIONS_FILE` and the ledger dir rules of `decisions.md` hold.
3. **Profile config**: `modelPick` in `<profile dir>/ccxp-hud.json`, for example `{"modelPick": {"lookup": "haiku", "autopilot": "sonnet", "all": "sonnet"}}` (a kind key beats `all`). Pinning `autopilot` fixes every cycle model, for example to spare quota. A value that is not a model name is skipped.
4. **Table** above.

## Where it is used

- Autopilot: `autopilot/SKILL.md` Phase 3 and `autopilot/parallel.md` pass the result as the cycle `Agent` call's `model` and record `--agent general-purpose/<model>` in the ledger start line.
- Dispatcher jobs: the persona's "Writing a job prompt" and `job-prompt.md` pick the kind and say the chosen model in the ack (the persona refreshes into a session after a plugin update).

## Usage mode

`scripts/usage-mode.sh` prints the throttling mode (GREEN, AMBER, RED; DOP only); contract in its header; tests: `bats tests/usage_mode.bats`. `scripts/dop-gate.sh check` turns the mode into a limit on running jobs (AMBER 2, RED 1; `hooks/dop-hook.sh` on the Agent tool, `job-launch.sh` for `claude --bg`); tests: `bats tests/dop_gate.bats`.
