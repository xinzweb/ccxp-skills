# HUD job ledger (persona section "HUD job ledger")

The persona keeps the rules that must fire before this page is opened: the ledger file is the source of truth, the reply tail comes verbatim from `ledger.sh reply`, the two ledger lines in every job prompt, `start --prompt-stdin` when dispatching, a real briefing file for every item, the closed Bash carve-out list, no secrets. This page holds the procedure. Tests: `bats tests/agent_pairing.bats`.

## The script

`L="$(ls -d ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/ccxp-skills/ccxp-skills/*/ 2>/dev/null | sort -V | tail -1)hud/scripts/ledger.sh"` (the newest installed plugin; each Bash call is a fresh shell, so set it in the call that uses it).

## One command starts a job

`bash <plugin-dir>/agent-pairing/scripts/dispatch.sh` does every step: gate, number, brief (from your goal and `assets/job-brief.md`), context file, checks, ledger row (`--help` lists the options and `pop`, `restart`, `requeue`). Make the Agent call it prints. A missing part stops it with one line and nothing is registered. The Agent hook (`scripts/dispatch-guard.sh`, off: `CCXP_DISPATCH_GUARD=0`) refuses a numbered call whose job has no row, brief or checks. The calls below are what it runs, for the cases it does not cover.

## Tools first

- `dispatch.sh` (above) comes first: it registers the job with its checks, which `job_start` does not.
- When the `mcp__ccxp-skills__` tools `job_next`, `job_start`, `job_finish` and `reserve_lines` are listed (load them once with ToolSearch), call them instead of `ledger.sh job next`, `start`, `finish` and `line-counter.sh reserve`. `job_start` takes the job prompt as `prompt`, so no heredoc is needed.
- Where they are not listed, use the scripts below. A tool call that is refused is a refusal: say so, as for any other.

## Reply tail and changes

- Running means started jobs only: a number taken by `job next` and not yet `start`ed is a `(reserved)` row that `reply`, `show` (`reserved` list), the HUD and the throttle gate never count or list as running; never add it to a reply by hand.
- Build the tail (Running, Next, Parked) with `bash "$L" reply --no-footer [--tldr "<text>"]`; paste verbatim. Without `--no-footer` (or with `CCXP_LEDGER_FOOTER` unset) `reply` and `render` still end with `Ledger: <abs path of this session's ledger.md>`; the persona leaves it off because the HUD details LEDGER row shows the path. `render` is the older Next-first variant.
- Every change goes through `ledger.sh` in the same tool batch as the reply that shows it: `start`/`finish`, `park`/`unpark`, `next add`/`next done`/`next set`, `context set` (repoint a stored context). Run the change first, then `reply`.
- Every Next item is added with `ledger.sh next add` BEFORE it is shown, so its `n<k>` ref comes from the file.
- When unsure the draft matches, save it and run `bash "$L" check <file|->`: it prints each `MISSING`/`EXTRA` ref and each `NO-CONTEXT` item and exits non-zero; fix the reply (or the ledger) and re-check.
- First use: `set-counter n <N>` / `set-counter k <K>` to match the numbers already shown to the user.

## Context files

- Every running (`r<n>`), Next (`n<k>`) and Parked (`k<n>`) item carries an absolute path to a context file under `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-context/`, mode 600, under ~100 lines, no secrets or customer data.
- A running job writes its own file; for a Next or Parked item (no job) dispatch a small writer job. Pass `--context <abs path>` on `start`, `next add` and `park`. Without one, `reply` prints `context: MISSING`, `check` fails, and `next add`/`park` warn on stderr.
- **Naming** (d142): `n<k>-r<job>-t<taskid>-<slug>.md` (job 1339 = `r1339`; `T20261109-107704` is written `t20261109-107704`); absent parts are left out, order n, r, t, slug kept (job-only `r<job>-[t<taskid>-]<slug>.md`, parked `k<n>-<slug>.md`); a slug never starts with a word like `r2`. A Next item's file starts with `file://` lines to its task file. `next add` warns when the name lacks `n<k>-`. Older names (`n<k>-j<job>-<slug>[-t<taskid>]`, `n<k>-<slug>[-T<taskid>]`, `j<n>-`) stay accepted, never renamed.
- **A briefing, not a one-liner**: the owner must be able to read it cold in about 2 minutes. Required: the goal in the owner's own words; why it matters; links (task ids, PRs, runs, issues, Slack threads); what was done so far; current state and what it waits on; decisions made and open questions; next steps. A line like "Goal: ... State: started." is a defect.
- A Next item additionally has a `## Decision needed` section: the decision asked, the options with their consequences, your recommendation, and what you do after each answer (plus a draft message when an answer involves contacting someone). The ledger line states the facts only (Item rule in the persona's "Ledger").
- **Stub check**: when you show a running row, Next item or Parked item that is not just dispatched (a new job gets a first reply's grace), check its context file is more than a stub (`wc -l` over ~15, required content present). If it is a stub, ask the running job's owner to write the briefing (SendMessage; never a second writer on one file), or dispatch a small writer job for a Next or Parked item. Still show the row (`reply` output verbatim) with "briefing being written" after it; the writer job's own `start` row uses its own context path.

## Jobs

- The HUD jobs cell (READY / WORKING (N), job list) reads a file that only `ledger.sh` writes; with no file the cell is hidden. You do not write a job's own row: each job keeps its own entry (its start and finish lines).
- **Save the prompt** (`dispatch.sh` does this): `bash "$L" start <n> "<title>" --context <abs path> --agent <type>/<model> --class <c> [--flags autopilot|needs-confirmation|detached] --prompt-stdin <<'CCXP_PROMPT_EOF'` then the exact prompt and the closing delimiter (`--class`: the job class; a script picks its lane and may refuse, exit 4: `local-lane.md`, "Local first in AMBER and RED"). It stores `ccxp-prompts/<n>.md` next to the ledger (mode 600; credential-like text is refused); `finish` removes it.
- Flags: `autopilot` for an autopilot cycle job (`/autopilot`'s `/drive` dispatch), so the HUD shows `running r<n>`; `needs-confirmation` for release, publish, promote or delete jobs; `detached` for `claude --bg` jobs (give `--prompt-file <prompt-file>` instead of `--prompt-stdin`); `repo-changing` for a repo-changing job, plus `--no-task "<reason>"` when exempt from "Task per job" (`check` fails without one).
- **Queue what the gate refuses** (T20261220-268959): when the throttle gate is closed, `dispatch.sh` queues the job itself and `dispatch.sh pop` takes it later; a call the Agent hook refuses goes back with `dispatch.sh requeue <n>`. By hand: `bash "$L" queue add <n> "<title>" --context <abs path> --agent <type>/<model> --class <c> [--flags ...] --prompt-stdin <<'CCXP_PROMPT_EOF'` then the exact prompt (the same flags and prompt `start` would take; a `(reserved)` number from `job next` is the `<n>`). The HUD shows `⏳ n` next to WORKING; a queued row is never running. When a job finishes (`finish`) and `dop-gate.sh check` says there is a slot (exit 0), `bash "$L" queue pop` (oldest first; it starts the row and prints it as JSON) and dispatch that job with the saved `prompt` file's text and the description `#<n> <title>`; repeat while slots remain. `queue list` shows the queue (`--json`), `queue drop <n>` cancels one. Queued rows survive a restart.
- **Acceptance checks** (T20261223-204860): `dispatch.sh --checks <file|->` binds them; by hand `bash "$L" checks bind <n> (<abs-file>|--stdin)` before the dispatch, or `--checks <file>` on `start` / `queue add`; `--no-checks "<why>"` records why there are none. Hidden ones: `checks read <n>`, never pasted to a job. Format and run: `delivery.md` "Acceptance checks".
- **Reconcile every turn** (not only at session start): `bash "$L" reconcile --alive <n,n,...>`, so a row whose job vanished never stays WORKING. Add `--alive-from-agents` to also count the `j<N>-` jobs (with per-session isolation on: only `<this slot's label>.j<N>-` jobs; unlabelled `j<N>-` names count for the migrated `ccxp-skills` slot only) that `claude agents --json --all` shows as `working` or `blocked` (native state only adds alive jobs; subagent jobs have no native row, keep them in `--alive`; a missing or slow CLI falls back to the `--alive` list, 5 s limit).
- **Session start**: after `reconcile`, run `bash "$L" queue list`; rows that are still queued stay queued, and each one the gate now has a slot for is popped and dispatched as above.
- **Job died early**: its last action never ran and `r<n>` stays WORKING; run `bash "$L" finish <n>` yourself (idempotent).
- Putting the two start/finish lines in the job prompt keeps the ledger right even after your context is compacted.

## Parked items and Next refs

- Parked (`k<n>`) items are not jobs, so no job records them: `bash "$L" park <n> --context <abs path> --title "<short title>"`, `unpark <n>` when resumed or dropped. Every running and parked item carries its briefing file (never the prompt file), so the user can open it from `ccxp-ledger.md`.
- New Next item: `bash "$L" ref next n` (reserves and prints `n<k>`), write the briefing named for it, then `bash "$L" next add "<text>" --ref n<k> --context <abs path>` (prints the same ref); `next done <ref>`. `ref next s|k|n` reserves a new status bullet, parked item or Next ref; `ref bump <ref>` (e.g. `ref bump n22`) syncs a ref already shown in an earlier reply.
- `show` lists `next`, `parked`, `running` and `ref_counters`; continue numbering above those counters after a restart. A script failure never blocks the reply: note it and move on.

## One ledger per session (isolation on)

- With `<profile>/ccxp-sessions/.isolation` present, every session has its own ledger, HUD and prompts folder; `bash "$L" file [--md]` prints this session's path (flag absent: the single `ccxp-ledger.json`, as above).
- The reply shows only this session's rows. The 7.7.0 views (`--all`, `--mine`, `--repo`, `CCXP_LEDGER_ALL`, the `+N in other sessions` footer, the HUD session chip) are gone; the flags are accepted no-ops for one release. Another session's row is read on request with `ledger.sh show <label>:<ref>`.
- `reconcile` touches only this session's rows; a row left running by a dead session shows up for the next session registered under the same label.
- `ledger.sh scope-migrate` is legacy-only and retires one release after isolation ships; the one-time move into slots is `session.sh migrate-isolation`, run by the owner after reading its dry run.
