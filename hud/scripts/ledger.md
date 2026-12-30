# Job ledger (`ledger.sh`)

The HUD `jobs` cell reads `${CCXP_LEDGER_FILE:-${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-ledger.json}`
and shows one word in the band: green `READY` when no job is running, yellow
`WORKING (N)` while N are (`WORKING` alone when the row is narrow). No ledger
hides the cell; the text line prints its own section only when the ledger exists.
`tot` = highest job number ever started. Only the dispatcher knows job numbers, so it must make these calls
(the plugin ships no hook for them; settings are never touched):

```bash
bash <plugin>/hud/scripts/ledger.sh start <n> "<title>" [--context <abs-path>]   # job r<n> dispatched
bash <plugin>/hud/scripts/ledger.sh finish <n>                                   # job r<n> done/failed/killed
bash <plugin>/hud/scripts/ledger.sh reconcile --alive <n,n,...|-> [--alive-from-agents]  # running rows NOT alive, TSV (see Resume)
bash <plugin>/hud/scripts/ledger.sh queue add <n> "<title>" --context <abs-path> --agent <type/model> --class <c> [--flags a,b] --prompt-stdin   # job r<n> the throttle gate refused: held, not running
# a dispatch (queue add, or start with --agent, --class or the prompt) names a job class; where the local lane is set up, exit 4 = refused
# in AMBER/RED until the class's lane is followed (agent-pairing/local-lane.md, "Local first in AMBER and RED"); a reading
# class (docs, research, record-answers, review) needs one local step first, or --no-local "<why>"
bash <plugin>/hud/scripts/ledger.sh queue list [--json]                          # queued rows, oldest first (TSV: job title queued_at agent flags context prompt)
bash <plugin>/hud/scripts/ledger.sh queue pop                                    # oldest queued row becomes a running row; prints it as JSON (exit 3 when empty)
bash <plugin>/hud/scripts/ledger.sh queue drop <n>                               # cancel a queued row and its saved prompt
bash <plugin>/hud/scripts/ledger.sh queue back <n>                               # a running row whose Agent call was refused: back to the queue
bash <plugin>/hud/scripts/ledger.sh set-started <n> HH:MM                         # fix a row's start time (also: start ... --started-at HH:MM)
bash <plugin>/hud/scripts/ledger.sh resumed <n>                                  # count a restart of r<n>; the number is kept
bash <plugin>/hud/scripts/ledger.sh park <k> [--context <abs-path>] [--title "<t>"]   # k<k> parked (k5 or 5); re-park updates
bash <plugin>/hud/scripts/ledger.sh unpark <k>                                   # k<k> resumed/dropped
bash <plugin>/hud/scripts/ledger.sh show [--brief]
bash <plugin>/hud/scripts/ledger.sh render [--no-footer]                         # reply sections + "Ledger: <abs path>" line (--no-footer / CCXP_LEDGER_FOOTER=0 drops it; /hud details shows the path)
bash <plugin>/hud/scripts/ledger.sh reply [--tldr "<t>"] [--no-footer]          # reply tail: Running, Next, Parked, "Ledger: <abs path>"
bash <plugin>/hud/scripts/ledger.sh check <replyfile|->                           # draft reply vs ledger: MISSING / EXTRA / NO-CONTEXT refs, exit 1
bash <plugin>/hud/scripts/ledger.sh set-counter <n|s|k|d> <value>                # initialise a ref counter exactly (d = the decisions counter)
bash <plugin>/hud/scripts/ledger.sh context set <d<n>|n<k>|r<n>|k<n>> <abs path> # repoint a stored context (Done rows, decisions too; see below)
bash <plugin>/hud/scripts/ledger.sh move <n<k>|d<n>|thread> --to-ledger <path>   # copy into another profile's ledger, close the source (see "Move")
bash <plugin>/hud/scripts/ledger.sh scope-migrate [--dry-run|--apply]   # backfill repo on legacy rows; dry run by default (see "Session scoping")
bash <plugin>/hud/scripts/ledger.sh scope <ref> <repo>                 # set one row's repo by hand
bash <plugin>/hud/scripts/ledger.sh lint-profile                       # warn: decisions scoped to a repo of the other profile (see "Lint profile")
bash <plugin>/hud/scripts/ledger.sh ctxname <file name>   # parse a context file name into n= r= t= slug= (see "Context file naming")
```

**Acceptance checks** (T20261223-204860, T20261230-129241): `checks bind <n> (<abs-file>|--stdin)` (`--stdin` seals the file away from the briefs), `checks show <n>` (hidden ones only counted), `checks read <n>` (the dispatcher's), `checks score`; a row's `--no-checks "<why>"` reason is kept as `no_checks`. `agent-pairing/delivery.md`.

**Running means running now** (T20261219-245633): a started job. `job next` only reserves a number, as a `(reserved)` row in `.running` (kept so the number is never reused; `start` fills it, `finish` and `reconcile` still see it). Reserved rows are never counted or listed as running: not in `show` (`running` omits them, `reserved` lists their numbers), `reply`, `render`, `ccxp-ledger.md`, `check`, the HUD `WORKING` count or `running_total`, or `dop-gate.sh`. One definition, `hud/scripts/ledger-running.sh`, sourced by all of them; autopilot rows are the one difference (running now, shown in the HUD band, left out of the gate, the details WORK row and the profile total).

The JSON is the source of truth: the dispatcher composes the Running / Next / Parked sections of each reply from `render` (or `show`) and changes them only through these calls, so reply and file cannot drift.

The reply's single `Next:` section (open questions and user-only actions together) and ref numbers (the dispatcher persists what it prints in its reply, so a restart can rebuild it):

```bash
ledger.sh next add "<text>" [--context <abs-path>] [--ref n<k>]   # prints n<k>; --ref picks one (error if open)
ledger.sh next done <ref>       # closes it; kept in "done" (last 20, with closed_at)
ledger.sh next set <ref> [--text "<t>"] [--context <abs-path>]
ledger.sh ref next <n|s|k>      # allocate and print the next ref
ledger.sh ref bump <ref>        # raise the counter to at least this number (e.g. n22)
```

## Repointing a context path

`next set <ref> --context` only edits open Next items. To repoint the stored context of a Done row, a decision, a running job or a parked item (for example after renaming a context file), use:

```bash
ledger.sh context set <id> <abs path>    # prints "<id>: <path>"
```

- `<id>` is `d<n>` (a decision, live file only; an archived one is refused), `n<k>` (a Next or Done row; every match in `next` and `done` is updated; legacy `i<k>`/`a<k>` work), `r<n>` (a running job) or `k<n>` (a parked item). Case does not matter; a bare number, `s<k>` or anything else is refused.
- The path must be absolute, at most 500 characters, without control characters, `.`, `..` or `//` parts, and not credential-looking. It must be an existing regular file (not a symlink) whose real directory is inside the context dir: `${CCXP_CONTEXT_DIR:-<profile dir>/ccxp-context}`. With neither known (`profile-dir.sh` missing and `CCXP_CONTEXT_DIR` unset) it refuses. A path built from a directory variable that ends in `/` (for example macOS `$TMPDIR`) contains `//` and is refused: strip the trailing slash. The path is stored as given, not canonicalized, so a symlinked sub-directory inside the context dir is accepted.
- Exit `2`: bad id form, bad path or usage. Exit `1`: refused with a message (unknown id, malformed or newer-schema file, lock timeout). Nothing is written in either case.
- Writes are atomic (temp file + `mv`) and re-render the `.md` views. There is no `.bak` copy: the migration backup is the only `.bak-*` kind, and the start log's seed reads the oldest one as the first-job estimate.
- Locking: decisions use their own lock. Ledger rows take `<ledger>.lock`, which only other `context set` calls take; `start`, `finish`, `next *` and `park` stay unlocked (last write wins), so run a batch of repoints while the dispatcher is idle.
- Only the last 20 closed Next items stay in `done`; an older Done row is gone and cannot be repointed.

## Context file naming

- **Form** (decision d142, replacing d106, d120): `n<k>-r<job>-t<taskid>-<slug>.md` under `${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-context/`, always in the order n, r, t, slug (example `n305-r1222-t20261109-338243-release-ccxp-skills.md`). `n<k>` is the Next item ref, `r<job>` the job number as an r-ref (job 1222 = `r1222`), `t<taskid>` the task id lowercased (`T20261109-338243` becomes `t20261109-338243`).
- **Next item content**: the file starts with cmd-clickable `file://` URL lines pointing at the item's source task file (`dev/TODO/T<id>-*.md`).
- **Absent parts** are left out, the order stays: job-only `r<job>-[t<taskid>-]<slug>.md`; Next item without a job `n<k>-[t<taskid>-]<slug>.md`; parked `k<n>-<slug>.md`.
- **Grammar**: read left to right, each token at most once and only in that order: `n<digits>-` (or `k<digits>-`), `r<digits>-`, `t<8 digits>-<6 digits>-`; the first thing that is not a token starts the slug. So the slug must not start with a word that is one of `n r t k j` plus digits only (write `robot-r2-d2`, not `r2-d2`). `ledger.sh ctxname <file>` prints the parse.
- **Legacy** stays accepted silently, existing files are not renamed: `n<k>-j<job>-<slug>[-t<taskid>].md`, `n<k>-<slug>[-T<taskid>].md`, `j<n>-...`, `r<n>-...`, `k<n>-...`. `ctxname` reads `j<job>` as `r` and a trailing `-t|T<taskid>` as `t`.
- **Sequence**: reserve the ref first with `ledger.sh ref next n` (prints `n<k>`), write the file under that name, then `ledger.sh next add "<text>" --ref n<k> --context <that file>`.
- **Soft check**: when the context basename does not start with `<ref>-`, `next add` prints a warning on stderr that names the new pattern; `start` and `park` never warn; the item is still added and the exit status is unchanged. Without `--ref` the ref is assigned by `next add` itself, so the warning compares against the ref it assigned.

## Decisions log

The owner's standing decisions live in `ccxp-decisions.json` (+ rendered `ccxp-decisions.md`) in the ledger's directory, or at `CCXP_DECISIONS_FILE`. File formats, capture rules and examples: `agent-pairing/decisions.md`.

```bash
ledger.sh decision add "<text>" [--quote "<owner words>"] [--scope global|repo:<name>] [--context <abs-path>] [--source <job/ref>]   # prints d<n>
ledger.sh decision supersede <ref> "<new text>" [same options]   # old entry kept, marked superseded-by the new ref
ledger.sh decision retire <ref> ["<reason>"]                     # no longer applies
ledger.sh decision list [--all] [--scope <s>] [--json]           # active only unless --all, newest first
ledger.sh decision show <ref>
ledger.sh decision review [--scope <s>] [--json]            # read-only: overlap groups, stale and contradiction candidates over all active
ledger.sh ref next d | ref bump d<n> | set-counter d <n>         # the d counter (never reused)
ledger.sh reply [--tldr "<t>"] [--no-decisions]                  # adds "Decisions: N active (latest: d<k> ...)" + .md path before "Ledger:"
```

- **Review**: `add` and `supersede` print the new ref alone on stdout, then a "Review existing decisions" block on stderr (nothing when no other decision is active): related active decisions (same scope or global, at least 2 shared meaningful words, top 5), possibly stale ones, and `possible contradiction: review dA vs dB`. It ends with "Review these with the owner: ...". Flags only; nothing is retired or changed. Tunables: `CCXP_DECISIONS_MAX_AGE_DAYS` (90), `CCXP_DECISIONS_DATE_GRACE_DAYS` (7).
- **Rule book re-render trigger (d113)**: `add`, `supersede`, `retire` and `enforce` each call `agent-pairing/scripts/rulebook-pending.sh mark`, which writes one marker file `<decisions log>.rulebook-pending` (a burst of changes shares one marker).
  - Silent and no marker unless a rule book path is configured (`CCXP_RULEBOOK_FILE` or `ccxp-rulebook.json`); `list`, `show` and `review` never write it. stdout, stderr and exit codes of `decision` are unchanged.
  - Session hooks print the dispatch hint once per marker change; the command it names is `bash agent-pairing/scripts/rulebook-pending.sh export`, which renders the rule book and clears the marker on success. It only prints the command: nothing starts a job by itself, the dispatcher decides.
  - Details and tests: `agent-pairing/rulebook.md`, `tests/rulebook_pending.bats`.
- Text is capped at 400 chars, `--quote` at 600; longer or credential-looking values are rejected, not cut.
- `show` adds a `decisions` summary and `show --brief` a `decisions=N` field once a decisions file exists; `check` only reports malformed entries (`MALFORMED ...`).

## Resume after a restart

A restart ends running subagents but leaves their `running` rows. `start` can record what a restart needs: `--prompt-stdin` (saves stdin as `ccxp-prompts/<n>.md` next to the ledger, mode 600; refused when it looks like a credential) or `--prompt-file <abs path>` (stores the path), `--agent <type>/<model>`, `--flags autopilot,needs-confirmation,detached,repo-changing`, `--task T<id>` or `--no-task "<reason>"` (see "Task per job"). A repeated `start` keeps what is stored; `finish` removes the saved prompt copy. Never store secrets in a prompt.

`reconcile --alive 531,533` (or `--alive -` to read the list from stdin; the list is required and may be empty, `""`) prints each running row not in the list as one tab-separated line: `job title context prompt started_at agent flags resumed prompt_check started_on`, with `-` for an empty field (and for a prompt file that is gone). `prompt_check` compares the saved prompt with the hash taken when it was saved: `ok`, `changed`, `unknown` (row without a hash) or `-` (no prompt); `started_on` is the first start's date (`YYYY-MM-DD`, `-` for old rows). ListAgents only sees the dispatcher's own session; with isolation on each slot has its own ledger, so another session's jobs are never in the list to begin with. Only the dispatcher can call ListAgents, so it passes the live job numbers. `--alive-from-agents` (alone or with `--alive`) adds the `j<N>-` jobs (isolation on: the `<slot>.j<N>-` jobs of this session's slot; plain `j<N>-` names only for the slot named by `CCXP_LEGACY_JOB_SLOT`, default `ccxp-skills`; `ledger.sh job-slot` prints the slot) that `claude agents --json --all` reports as `working` or `blocked`; native state only ever adds alive jobs, so rows with no native session (in-session subagent jobs) stay alive only through `--alive`. The CLI is bounded by `CCXP_AGENTS_TIMEOUT` (default 5 s); `CCXP_AGENTS_JSON_FILE` reads the JSON from a file instead (tests). If the read is missing, slow or not a JSON array, `--alive` alone is used with a stderr warning (output unchanged), and without `--alive` the call exits 3 and prints nothing, so an unknown list never marks every row dead. Agent view is a research preview. `resumed <n>` bumps the row's restart count and keeps its job number. Old rows without a prompt show `-` (not resumable). The ccxp-agent persona ("On session start") has the dispatcher's steps and safety rules.

## Task per job

Every job that changes a repo with `dev/TODO/` files a task first (persona rule and exceptions: `agent-pairing/task-per-job.md`, T20261121-412600). The ledger checks it mechanically for rows marked as repo-changing.

```bash
ledger.sh start <n> "<title>" --flags repo-changing [--context ...]   # dispatcher: the job changes a repo
ledger.sh start <n> "<title>" --task T<id>                            # job: once /task new filed (or reused) the task
ledger.sh start <n> "<title>" --flags repo-changing --no-task "<reason>"   # declared exception (read-only, machine state, queue move, typed /drive ...)
```

A job's own start line (`--context` and no dispatch field) prints the standing first-pass part of its brief where the local lane is set up (`agent-pairing/local-lane.md`, "First pass inside a job").

- `--task` takes `T<yyyymmdd>-<6 digits>` (or a legacy `T<n>`; case does not matter, stored upper-case). `--no-task` takes a reason of at most 200 characters (credential-looking text is refused). The two are exclusive on one call; each replaces the other, and a repeated `start` without either keeps what is stored.
- A row is "untasked" when its flags contain `repo-changing` and it has neither `task` nor `no_task`. Rows without the flag, and every older ledger file, are never untasked: existing calls and files behave as before.
- `check` prints `NO-TASK r<n> (...)` for each untasked row and exits 1 (with MISSING / EXTRA / NO-CONTEXT).
- The Running row in `reply`, `render` and `ccxp-ledger.md` ends with `(no task)` for an untasked row and `(no task: <reason>)` for a declared exception; a row with a task shows nothing extra.
- `finish` prints `ledger: warning: r<n> is a repo-changing job that ended without a task id ...` on stderr for an untasked row (the exit status stays 0 and the row is removed as usual). A declared `--no-task` is not a miss, so it does not warn.

## File shape (schema 4)

```json
{"schema":4,"updated_at":"2026-10-30T12:40:47Z","next_job":7,"lifetime_jobs":6,
 "running":[{"job":6,"title":"new job","context":"/tmp/ctx/6.md","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"14:09"}],
 "next":[{"ref":"n1","text":"do it","context":"/tmp/n.md","added_at":"2026-10-30T12:40:47Z"}],
 "done":[],
 "parked":[{"id":"k7","context":"/tmp/c7.md","title":"Park me"}],
 "threads":[{"slug":"kind-arm64","title":"kind arm64 image","state":"waiting-on-you","question":"do it","question_ref":"n1",
             "question_at":"2026-10-30T12:40:47Z","links":{"tasks":[],"prs":[],"jobs":[6],"decisions":[]},"briefing":"/tmp/n.md",
             "created_at":"2026-10-30T12:40:47Z","updated_at":"2026-10-30T12:40:47Z"}],
 "aliases":{"n1":"kind-arm64","r6":"kind-arm64"},
 "ref_counters":{"n":1,"s":0,"k":7}}
```

- `started_at` is HH:MM local time of the first `start` for that job (a re-start keeps it). `done` holds the last 20 closed Next items.
- `render` prints `Next:`, `Running:` and `Parked:` (empty ones omitted; thread blocks instead once threads exist, see "Threads"): `**n3** text`, `r6 [14:09] title`, `**k7** title`, each with its context on the next line as ONE plain `file://<url-encoded abs path>` URL (`reply` shows `context: MISSING` when there is none; `render` shows no line), then `Ledger: <abs path of ccxp-ledger.md>`.
- `running`, `next` and `parked` are each one array; a count is the array length.
- `context` is the absolute path of a context file (`""` when none). `--context` must be absolute; the script only stores the path, it never creates or moves the file. A repeated `start` without `--context` keeps the stored one; a repeated `park` updates only what is passed.
- **Stored form (d82).** A context, prompt, thread briefing or decision-context path under the profile dir (`CCXP_PROFILE_DIR`, which is `$CLAUDE_CONFIG_DIR` when set) is written to the JSON as the literal text `${CLAUDE_CONFIG_DIR}/<rest>`; a path outside it stays absolute. Every read (`show`, `render`, `reply`, `ccxp-ledger.md`, decisions) expands the marker against the profile dir of the running process, so renaming the profile dir keeps the links working. Rows written earlier with absolute paths still read as stored; no migration is needed. Tools that read the JSON directly must expand the marker themselves.
- `ref_counters` (`n`, `s`, `k`): highest number ever used, never lowered. `park <k>` also bumps `k`; `next done` on an unknown ref is a no-op.
- A running, Next or parked row may carry `aliases` (an array of old refs): `session.sh migrate-isolation` writes it when it renumbers a row into a new slot (the old `n12` is kept there); reads and writes keep it.
- Gone since schema 2: the `parked` count and `parked_ids`, `inputs`/`actions` and their `*_open` counts, the `i`/`a` counters, `next_open`. `set-parked` and `input`/`action` still exist as deprecated no-op / aliases of `next`.

## Threads (schema 4)

- A thread is the owner-facing handle: a slug (`kind-arm64`, `rc-4.8.2`) plus the task ids it links. State is `open`, `waiting-on-you`, `parked` or `closed`; it holds at most one open question, links to tasks, PRs, jobs (`r<n>`) and decisions (`d<n>`), and a briefing file.
- Commands (`hud/scripts/ledger-threads.sh`, run as `ledger.sh thread ...`): `add`, `set`, `ask`, `answer`, `state`, `link`, `alias`, `merge`, `resolve`, `default`, `list`, `show`, `migrate`. `thread default` prints the one thread waiting on the owner (the target of an answer with no prefix); exit 3 when none or several wait. Slugs match `[a-z0-9][a-z0-9._-]{0,39}` and never look like an old ref (`n12`) or a task id.
- `<handle>` is a slug, an old ref (`n12`, `r45`, `k3`, any case, leading zeros ok) or a task id linked from exactly one thread (`resolve` exits 3 when several link it).
- Old refs live on in `aliases` and the `n`/`s`/`k` counters keep running, so a ref is never issued twice. Jobs stay `r<n>` internally; `start --thread <handle>` (or `CCXP_THREAD`) stores the thread on the row, links the job and aliases `r<n>`. A repeated `start` keeps the stored thread. `next add --thread <handle>` makes the item the thread's open question (alias `n<k>`); `next done` on it clears the question.
- `thread migrate [--dry-run]` seeds one thread per Next item (`waiting-on-you`) and per parked item (`parked`) from the existing ledger: the slug comes from the context file name (else the first words of the text), a job number or task id in the file name becomes a link, old refs become aliases. It is idempotent and leaves the old rows untouched; `thread merge <from> <into>` then groups related threads (links, aliases and running rows move; `<from>` stays as an alias; when both hold an open question the target's is kept and a warning names the dropped one). A job is linked from one thread at a time (linking it elsewhere moves it). Done items are history and get no thread.
- Replies (phase 2): with at least one thread, `reply` and `render` print thread blocks instead of the flat sections: `Waiting on you: (N)`, `Open: (N)`, `Parked: (N)` with the thread count (closed threads are hidden), each block `thread <slug> [<state>] <title>` with `question:`, `tasks:`, `PRs:`, the briefing `file://` URL (or `briefing: MISSING`) and the thread's running jobs as indented `r<n> [HH:MM] <title>` rows; then `Unthreaded:` for running rows no open thread owns and Next or parked items whose old ref has no alias. A Next item aliased to a thread is that thread's question and is not listed on its own. A running job on a closed thread shows as unthreaded. A ledger with no threads prints the old flat layout. `ccxp-ledger.md` gets a `## Threads` section before Running.
- `check` with threads also prints `MISSING thread <slug>` (an open, waiting or parked thread without a `thread <slug> [<state>]` line), `EXTRA thread <slug>` and `NO-BRIEFING thread <slug>` (exit 1); old refs that resolve (item, job or alias) are never `EXTRA`, and a Next or parked item owned by a thread needs no line of its own.
- HUD (phase 3): the helper adds `ledger.threads` = `{waiting, open, parked}` (closed not counted) and the WORK row shows `threads 🙋2 📂5 🅿️1` (see `hud/README.md`). Persona routing rules (`<handle>: <answer>`, `thread default`) live in `agent-pairing/threads.md`.
- Rollout and rollback: a v3 file loads unchanged and its first write keeps a `ccxp-ledger.json.bak-*`; a schema 3 script refuses to write a v4 file, so after a thread was created a rollback restores that `.bak`. `thread migrate` is never automatic: run `--dry-run` first, then the real one, and only on a scratch copy (`CCXP_LEDGER_FILE=<copy>`) unless the owner asks for the live file.

## Per-session slots (isolation)

- Flag `<profile>/ccxp-sessions/.isolation` on: each session owns `<profile>/ccxp-sessions/<label>/ledger.json` (and `ledger.md`, `prompts/`); the path comes from `_session/session.sh ledger-file`. Flag absent: the single legacy ledger, unchanged.
- `CCXP_LEDGER_FILE` still wins (jobs pass it in their start/finish lines). Decisions (their `d` counter lives in the decisions file header), authz and repos stay in the profile dir, shared by every session.
- Counters (`next_job`, `n`/`s`/`k`) stay in each slot's ledger: a ref is unique within its session only. Across sessions say `<label>:<ref>`.
- `ledger.sh show <label>:<ref>` reads one row of another slot (read-only); `ledger.sh sessions [--rows]` is the explicit peek; `ledger.sh file [--md]` prints this session's own file path.
- A reader whose session cannot be resolved sees an empty ledger, never another session's rows; a writer fails with the live labels.
- Scoping (next section) is not applied once isolation is on: one ledger per session leaves nothing to filter.
  - The 7.7.0 views are gone in this mode: `--all`, `--mine`, `--repo <name>` and `CCXP_LEDGER_ALL` are accepted and do nothing (no filter, no `+N in other sessions` footer), kept as no-ops for one release and then deleted.
  - Rows are not stamped any more: `repo`, `session` and `session_label` are not written (the slot is the identity). Existing `repo` values stay readable.
  - `reconcile --alive` has no ownership logic: it reports every running row of this slot, so a row left running by a dead session shows up for the next session that registers under the same label (the restart case). Other sessions' rows are unreachable.

## Session scoping (schema 5)

Legacy mode only (flag `.isolation` absent). With isolation on none of this applies (see "Per-session slots"); the code stays until the owner has migrated, then goes with the release that retires `scope-migrate` (one release after isolation ships).

- Design: the umbrella task T20261211-307689 (sections 3 and 4); built here by T20261211-186336 on the session registry (`_session/session.sh`, T20261211-599533).
- Written: `start`, `job next`, `resumed` (adopts the row), `next add`, `park` and `thread add` stamp `repo` (every row) plus `session` and `session_label` (running rows) from `session.sh whoami`. Empty values are never written.
- Schema: the file says `"schema":5` only while some row carries `repo` or `session`; a profile without a registry stays schema 4, byte for byte. Decision: additive fields, no forced bump, so nothing changes for a single session.
- Older scripts: they ignore the extra fields on read and refuse to write a schema 5 file ("newer schema", the guard every released version has), so they cannot drop the fields. Rollback: restore the `.bak-*` taken by the first write that turned the file into schema 5 (a schema 4 file is copied once, a schema 5 file never again).
- Applies only when the ledger sits in the profile dir or `CCXP_SESSIONS_DIR` is set; any other ledger path (tests, `move --to-ledger` targets) is unscoped.
- Views: `reply`, `render`, `show` and `check` list this repo's rows plus rows with an empty repo (legacy rows show in every session), but only while two or more sessions are live. `--all` (or `CCXP_LEDGER_ALL=1`) lists everything. `--repo <name>` lists that repo (the stored name or its last path part), `--mine` filters to this repo even with one live session (`--all` excludes both). The same flags work on `thread list` and `thread default`, so two repos with one waiting thread each give each session its own default instead of exit 3; a thread with no repo shows everywhere. A filtered `reply` and `render` end with `+4 in other sessions (shop-api: 3 next, 1 running)` just before the `Ledger:` line (running, Next, parked rows and open threads of other repos); no filter, no footer. The JSON file and the `.md` view keep every row.
- `reconcile --alive`: prints the caller's own rows, rows of a dead session on the same repo (adopted), and legacy rows without a session only while no other session is live. Rows of another live session, and rows of a dead session on another repo, are skipped and counted on stderr. No registry: every row, as before. A registry but an unresolved caller: every row except those whose session is provably live (fail closed). A live list that cannot be read: only the caller's own rows.
- `done` keeps the last 20 per repo (rows with an empty repo count as one group).
- Backfill (T20261211-777743): `ledger.sh scope-migrate [--dry-run|--apply]` sets `repo` on rows that have none (running, Next, done, parked, threads).
  - Default is a dry run: prints what it would set and the rows it cannot attribute; nothing is written. `--apply` writes.
  - Inference per row, first hit wins: the first `file://` line of its context file (briefing for a thread) matched to a repo in the `/repo scan` registry (`ccxp-repos.json`, longest path prefix; the value stored is the owner/name slug, else the name); then the `t<taskid>` in the context file name, looked up in each registered repo's `dev/TODO/` and `dev/JOURNAL/` (a task id found in several repos stays unattributed).
  - `--apply` takes the ledger lock, copies the file to `<ledger>.bak-<UTC>-<pid>` first, then edits the raw file: it adds `repo` (and sets `"schema":5`) and changes nothing else. Rows that already have a `repo` and rows it cannot attribute are left as they are (the latter are listed). A second run changes nothing and writes no backup. Rollback: copy the `.bak-*` file back over the ledger.
  - `ledger.sh scope <ref> <repo>` sets one row by hand (`r<n>` running, `n<k>` Next or done, `k<n>` parked, or a thread slug); it overwrites an existing `repo` and backs up once (a schema 4 file only).
- Not here: HUD cell (T20261211-369114).

## Start log and stats (the log is written, `stats` reads the journal)

- `start` of a NEW job appends `<epoch><TAB><n>` to `ccxp-ledger-starts.log` (same directory and base name as the ledger, `-starts.log`; mode 600; no titles). A one-time `#seed<TAB><first-job estimate><TAB><log began>` line comes first when the ledger already counted jobs.
- `ledger.sh stats [--json] [--repo <dir>]` (read-only) no longer reads the start log (T20261215-384299): it delegates to `journal-stats.sh`, which counts the tasks finished in the last 24 h and the rolling 28-day average per day from the repo's `dev/JOURNAL` on `origin/<default>` (archive included, digests and notes not). The HUD jobs line shows it as `last 24h: 12 tasks finished ▲ / 28d average 9.3/day`. `LEDGER_NOW` overrides the clock in tests.

## Markdown view

Every write also renders `ccxp-ledger.md` next to the JSON (same name, `.md`): running jobs, Next items and parked items. Each row shows its context on its own indented line as a bare `file:///abs/path` (path percent-encoded), with no label glued to it (a `context:` prefix broke cmd-click in a VS Code terminal, T20261110-302973): one plain URL, no markdown link and no repeated path; an empty context shows `(none)`. The header has a plain `Ledger: file://...` line for the file itself. `render` and `reply` print the same plain `file://` URL on the row's second line. The ccxp-agent ends every reply with `Ledger: <absolute path of that file>`.

## Migration

- The first write onto an older file copies it to `<file>.bak-<UTC timestamp>-<pid>` (also for a corrupt one), then writes schema 4 (v3 files load unchanged until then). The backup keeps everything; the new file drops only the old parked count and `i`/`a` counters:
  - `parked_ids` become `parked` items with an empty `context`; the old count is dropped. A count larger than its ids is reported on stderr and no placeholders are invented.
  - `inputs`/`actions` merge into `next` with their legacy refs (`i3`, `a2`) kept; `next done i3` closes one.
  - Running items and `next` items get `context: ""`.
- Schema 4 adds `threads`, `aliases` and the running rows' `thread`; a v3 file gets empty tables, so nothing changes until a thread exists. A script that only knows schema 3 refuses to write a v4 file (it would drop the thread tables), so restore the `.bak` to roll back after a thread was created.
- Reads (`show`, the HUD) understand every older shape without writing. The HUD shows `🅿️ N` (array length) only, no contexts.

## Misc

- Not locked: two writers racing can hand out the same ref (last write wins); the dispatcher is the single writer for refs. Exceptions: decisions have a lock, and `context set` takes a ledger lock that only other `context set` calls respect.
- Text is cut to 300 characters and control characters are stripped. Titles, questions and paths only: never pass secrets, tokens or credentials (the files are mode 600).
- Writes are atomic (temp file + `mv`); a missing or corrupt file starts fresh.

## Authorization list

`ccxp-authz.json` (or `CCXP_AUTHZ_FILE`) in the ledger's directory; mode 600, atomic writes, a corrupt file is never overwritten. Unlisted or unknown keys read as `no` (ask first).

```
ledger.sh authz list [--json]       # TSV: key value note quote date, known keys first
ledger.sh authz show [<key>]        # yes|no for a key (default no), or the whole list as JSON
ledger.sh authz rules               # print-only settings fragment: ask for no/unlisted keys, deny for admin_or_bypass, never allow; owner applies it
ledger.sh authz set <key> yes|no [--quote "<owner words>"] [--note "<text>"]   # owner's typed words only; yes requires --quote
```

- Known keys (all default `no`): `customer_visible_posts`, `tagging`, `pushing_artifacts`, `github_issues_update_close`, `gitlab_issues_update_close`, `delete_data`, `secret_handling`, `spend_money`, `third_party_messages`, `admin_or_bypass`, `install_software_outside_repo`, `owner_accounts_credentials`, `unlisted_other`. Any other `lower_snake_case` key may be added.
- Once the file exists, `reply`/`render` print an `Authorization:` section after Parked and `ccxp-ledger.md` gets an `## Authorization` section (one `key: yes|no` line per key).

## Move

`ledger.sh move <ref> --to-ledger <path>` moves one entry into another profile's ledger (`<path>` is that ledger's JSON file). `<ref>` is:

- `n<k>`, an open Next item: the target gets it under its own next `n<j>` (own counter); here the row moves to Done with the text `moved to <path> as n<j>: <text>`, so the old ref still resolves (`context set n<k>` and `show` find the Done row).
- `d<n>`, an active decision: the target's decisions file (the sibling `ccxp-decisions.json` of `<path>`, never this process's `CCXP_DECISIONS_FILE`) gets it under its own next `d<m>` with text, quote, scope, context, source and enforced-by; here it is retired with the reason `moved to <path> as d<m>`.
- a thread slug (or an alias of one, such as an old `n<k>`/`k<n>`): the target gets a thread with the same slug, title, state, question, briefing and task/PR links (jobs and decision links stay behind); here the thread is closed, its title ends `[moved to <path>]`, and its aliases keep resolving to it. A slug the target already has is refused.

The target is written first (by running this script against it, so its own counters and locks apply); the source is closed second. If the target write fails (unreadable or newer-schema file, existing slug, unwritable directory), the source stays open and unchanged and the exit status is 1. Exit 2: bad usage or `<path>` is this ledger. Context paths are copied as the absolute paths the source reads; a path under the target's profile dir is stored in the target in the `${CLAUDE_CONFIG_DIR}/` form.

Not carried over: a Next item's `--thread` membership, a thread's job and decision links, its open question's `question_ref` (the question text is kept, re-dated to the move) and its aliases. A target that shares this ledger's decisions file (same directory) is refused for `d<n>` (exit 2). If closing the source fails after the target was written, the target copy stays: delete it there before retrying, or a retry duplicates a Next item or decision (and a thread is refused as already there).

## Lint profile

`ledger.sh lint-profile` prints one line per active decision whose `--scope repo:<name>` belongs to a different Claude profile than the running one, naming `ledger.sh move <ref> --to-ledger <that profile>/ccxp-ledger.json` as the repair. It warns only (exit 0). A decision with no repo scope, or whose repo has no resolvable profile, is skipped silently. Running, Next and Parked rows and threads record no repo today, so they are not checked.

The repo-to-profile mapping is the shared resolver `_session/repo-profile.sh <repo name>` (prints the profile dir, exit 1 when unresolvable): first the map file `${CCXP_REPO_PROFILE_MAP:-<profile dir>/ccxp-repo-profiles.tsv}` (`<repo>` TAB `<profile dir>` lines), then the nearest `.envrc` from the repo root (via `_repos/repos.sh resolve`) that sets `CLAUDE_CONFIG_DIR`. It never runs the `.envrc`.
