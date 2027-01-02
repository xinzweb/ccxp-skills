#!/usr/bin/env bash
# Job ledger writer for the HUD "jobs" section (schema v4, or v5 once a row carries a repo or session; v3 and v4 files load unchanged and are migrated, with a .bak copy, on the first write).
#
#   ledger.sh start <n> <title> [--context <abs-path>]   job r<n> started (lifetime_jobs = highest n ever)
#       a dispatch (--agent, --class or the prompt; also queue add) takes --class <c> [--no-local "<why>"]: job-route.py picks the lane
#       and refuses (exit 4) in AMBER and RED where the local lane is set up (agent-pairing/local-lane.md)
#       start also takes [--started-at HH:MM] [--prompt-file <abs-path> | --prompt-stdin] [--agent <type[/model]>] [--flags a,b]
#       (flags: autopilot, needs-confirmation, detached, repo-changing); --prompt-stdin saves stdin as <ledger dir>/ccxp-prompts/<n>.md (mode 600)
#       start also takes [--task T<id> | --no-task "<reason>"]: a repo-changing row needs one of them (check fails with NO-TASK, reply shows
#       "(no task)", finish warns on stderr); a repeated start keeps what is stored
#   ledger.sh job next            reserve the next job number under the lock; prints it. A "(reserved)" running row holds the number
#                                 until `start <n> <title>` fills it in (use this, never next_job from `show`, so two sessions never share a number)
#   ledger.sh finish <n>                                 job r<n> no longer running (drops its saved prompt copy)
#   ledger.sh stats [--json] [--repo <dir>]   tasks finished in the last 24 h and the rolling 28-day average per day, from dev/JOURNAL (read-only; see journal-stats.sh)
#   ledger.sh reconcile --alive <n,n,...|->              print running rows NOT in the alive list, one TSV line each:
#                                 job title context prompt started_at agent flags resumed prompt_check started_on   ("-" = empty / no prompt file)
#       With a session registry (_session/session.sh) and a resolved caller, only the caller's own rows, rows of a dead session on the
#       same repo (adopted) and legacy rows without a session (only while no other session is live) are printed; rows of another live
#       session are skipped and counted on stderr. No registry: every row, as before. A registry but no resolved caller: every row except
#       those whose session is provably live. A registry whose live list cannot be read: only the caller's own rows.
#       reconcile also takes --alive-from-agents (alone or with --alive): adds the job numbers of `claude agents --json --all` rows named
#       j<N>- (isolation on: <slot>.j<N>-, this session's label only) whose state is working or blocked to the alive list (native state only ever ADDS alive jobs; rows with no native session
#       stay alive only through --alive). CCXP_AGENTS_JSON_FILE reads that JSON from a file instead; CCXP_AGENTS_TIMEOUT (default 5 s)
#       bounds the CLI. When the read is missing, slow, fails or is not a JSON array it behaves as if the flag were absent: with --alive
#       a warning goes to stderr and the output is today's; alone, exit 3 and nothing is printed (an unknown list never marks all rows dead)
#   ledger.sh queue add <n> <title> --context <abs-path> --agent <type[/model]> [--flags a,b] [--task T<id> | --no-task <why>] (--prompt-stdin | --prompt-file <abs-path>)
#                                 hold job r<n> that the throttle gate refused (T20261220-268959): a row of the separate `queued` array (never `running`, so never
#                                 counted as running by the HUD, the gate or reconcile), with its prompt saved like `start --prompt-stdin` (<ledger dir>/ccxp-prompts/<n>.md,
#                                 mode 600). A "(reserved)" row of the same number (from `job next`) is replaced by it; a running number is refused (exit 1);
#                                 adding a queued number again replaces the row and keeps its place. Prints q<n>. The rows survive a restart.
#   ledger.sh queue list [--json]   the queued rows, oldest first; TSV: job title queued_at agent flags context prompt ("-" = empty)
#   ledger.sh queue pop           take the OLDEST queued row and start it (a started `running` row, so a dispatcher dying before the Agent call leaves a row reconcile
#                                 finds); prints it as one JSON line (job title context prompt agent flags task no_task); exit 3 and no output when the queue is empty,
#                                 exit 4 (nothing changed) when the oldest row's saved prompt file is gone: re-add or drop it.
#                                 Dispatch it with its saved prompt and the description `#<job> <title>`
#   ledger.sh queue drop <n>      remove a queued row and the prompt copy `queue add --prompt-stdin` saved; exit 1 when it is not queued
#   ledger.sh queue back <n>      a running row whose Agent call was refused goes back to the queue, saved prompt kept (dispatch.sh requeue)
#   ledger.sh set-started <n> HH:MM   set a running row's start time (24h, validated)
#   ledger.sh resumed <n>         count a restart of running row r<n> (keeps its number)
#   ledger.sh park <k> [--context <abs-path>] [--title <t>]   park id k<k> (k5, K5 or 5 all mean k5); re-park updates
#   ledger.sh unpark <k>
#   ledger.sh set-parked <n>      DEPRECATED no-op (the parked count is the array length)
#   ledger.sh next add "<text>" [--context <abs-path>] [--ref n<k>]   open a "Next:" item; prints its ref
#                                 (auto-increments the n counter; --ref picks one, error if taken)
#                                 warns on stderr (exit status unchanged) when the context file name does not start with "<ref>-";
#                                 convention n<k>-r<job>-t<taskid>-<slug>.md (parts n, r, t in that order, each left out when absent; legacy
#                                 n<k>-j<job>-<slug>[-t<taskid>].md, n<k>-<slug>[-T<taskid>].md, j/r/k<n>- names stay accepted):
#                                 reserve with "ref next n", write the file, then add --ref n<k>
#   ledger.sh ctxname <file>      parse a context file name into "n= r= t= slug=" (legacy j<job> prints as r, trailing -t<taskid> as t)
#   ledger.sh next done <ref>     close it (n3, N3 or 3; legacy i3/a2 refs work too); kept in "done" (last 20)
#   ledger.sh next set <ref> [--text <t>] [--context <abs-path>]   edit an open item
#   ledger.sh set-counter <n|s|k> <value>   set a ref counter exactly (to initialise it)
#   ledger.sh scope-migrate       backfill repo on rows without one; dry run by default, --apply writes (backup first); unattributed rows are listed
#                                 (legacy ledger only; retires one release after isolation ships, T20261212-144625 section 5)
#   ledger.sh scope <ref> <repo>  set one row's repo by hand
#   ledger.sh lint-profile        warn (exit 0) about active decisions whose --scope repo:<name> belongs to the other Claude profile; names `move` as the repair
#   ledger.sh move <n<k>|d<n>|thread> --to-ledger <path>   copy a Next item, decision or thread into another profile's ledger (new ref
#                                 there, own counters), then close the source with a pointer; target first, a failure leaves the source open
#   ledger.sh context set <d<n>|n<k>|i<k>|a<k>|r<n>|k<n>> <abs path>   repoint the stored context of a decision (live file only),
#                                 a Next or Done row (every match), a running job or a parked item; prints "<id>: <path>".
#                                 The path must exist (regular file, no symlink, no . .. // parts, at most 500 chars) inside the context dir
#                                 (${CCXP_CONTEXT_DIR:-<profile dir>/ccxp-context}). Exit 2 bad id or path, 1 refused (unknown id, bad file).
#                                 Locking: decisions use their lock; every ledger write takes <ledger>.lock (see "Locking" below).
#                                 No .bak copy (the atomic temp file + mv is the safety net).
#   ledger.sh render [--no-footer]   print Next / Running / Parked as the reply sections + a "Ledger:" line (--no-footer, or CCXP_LEDGER_FOOTER=0, leaves
#                                 the line out: the HUD details show the path; --footer forces it back on; default stays on)
#   ledger.sh reply [--tldr "<text>"] [--no-footer]   the reply tail, plain text, to paste verbatim: Running (r<n> [HH:MM] title, context file:// url),
#                                 Next: (n<k>, context file:// url), Parked: (k<n>, context file:// url), then "Ledger: <abs path of this session's ledger.md (ledger.sh file --md)>"
#                                 With threads (ledger.sh thread ...) reply/render group by thread instead: "Waiting on you:", "Open:", "Parked:" thread
#                                 blocks (question, tasks, PRs, briefing, the thread's running r<n> rows), then "Unthreaded:"; see agent-pairing/threads.md
#   ledger.sh check <replyfile|->   compare the r<n>/n<k>/k<n> refs that open a line of a draft reply with the ledger;
#                                 prints each MISSING (in ledger, not in reply) / EXTRA (in reply, not in ledger) ref, and each
#                                 NO-CONTEXT ref (a running, next or parked item with an empty context); with threads also MISSING/EXTRA
#                                 "thread <slug>" lines and NO-BRIEFING thread <slug>; exit 1 on any
#   context is required for every running, next and parked item: reply shows "context: MISSING", next add / park warn on stderr
#   ledger.sh input|action add|done   DEPRECATED aliases of next add|done
#   ledger.sh ref next <n|s|k>    allocate and print the next ref (for s and k)
#   ledger.sh ref bump <ref>      raise that prefix's counter to at least this number (n22)
#   ledger.sh thread add|set|ask|answer|state|link|alias|merge|resolve|default|list|show|migrate   thread handles (slug + task); see ledger-threads.sh
#       start and next add also take [--thread <slug|n<k>|r<n>|k<n>>]; CCXP_THREAD in the environment is the default for start
#   ledger.sh show [--brief] [--all]   print the ledger JSON, or one summary line (never fails)
#   ledger.sh show <label>:<ref>      one row of ANOTHER session's slot ledger as JSON (r<job>, n<k>, k<n>, s<n>/thread slug); read-only.
#                                 Refs are per session: anything crossing sessions says <label>:<ref> (reachy-mini:r12). Decisions are profile-wide (decision show).
#   ledger.sh file [--md]         absolute path of THIS session's ledger.json (ledger.md with --md); the persona's "Ledger:" footer line
#   ledger.sh job-slot            this session's slot name when isolation is on (prints nothing otherwise); detached jobs are named <slot>.j<job>-<slug>
#   ledger.sh sessions [--rows]   the explicit peek (the HUD never shows other sessions): TSV label, live|idle, running=N, next=N per slot;
#                                 --rows lists every slot's running and Next rows as <label>:<ref> kind text
# Per-session isolation (flag <sessions>/.isolation, see _session/session.sh): the ledger is <sessions>/<label>/ledger.json, resolved by
# `session.sh ledger-file` (CCXP_LEDGER_FILE still wins); job/ref counters stay inside it; job prompts live in <slot>/prompts/. Decisions
# (with their d counter, in the decisions file header), authz and repos stay in the profile dir. Readers of an unresolvable session see an
# empty ledger; writers fail. Flag absent: unchanged legacy behavior.
#   ledger.sh authz list [--json]            one TSV line per key: key value note quote date (unlisted keys read as no)
#   ledger.sh authz show [<key>]             <key>: yes|no (default no); no key: the effective list as JSON
#   ledger.sh authz rules                    print-only: native permission-rules fragment (ask / deny, never allow) from the effective list; applying it is an owner action
#   ledger.sh authz set <key> yes|no [--quote "<owner words>"] [--note "<text>"]   owner's typed words only; yes requires --quote
#     (ccxp-authz.json next to the ledger, mode 600, atomic; once it exists reply/render add an "Authorization:" section)
#
# Scoping (schema 5): with a session registry (see _session/session.sh whoami), start, job next, next add, park and thread add stamp
#   "repo" (all rows), "session" and "session_label" (running rows). The fields are written only when non-empty; the file says
#   "schema":5 only while some row carries one, so a profile without a registry keeps writing schema 4, byte for byte as before.
#   Older scripts ignore the extra fields on read and refuse to write a schema 5 file (their "newer schema" guard), so they cannot drop them.
#   The first write that makes a schema 4 file schema 5 copies it to <file>.bak-<UTC>-<pid>.
#   Legacy only (flag <profile>/ccxp-sessions/.isolation absent): with isolation on there is one ledger per session, so none of this
#   scoping applies, nothing is stamped (no repo, session or session_label), and --all/--mine/--repo/CCXP_LEDGER_ALL are accepted no-ops (removed after one release).
#   reply, render, show and check list only this repo's rows plus rows with an empty repo, but only while two or more sessions are live
#   (--all or CCXP_LEDGER_ALL=1 shows everything; --repo <name> shows that repo, --mine this repo even with one live session; all three
#   work on reply, render, show, check, thread list and thread default). A filtered reply and render end with a footer line before the
#   "Ledger:" line: "+4 in other sessions (shop-api: 3 next, 1 running)". The registry applies only when the ledger sits in the profile dir or CCXP_SESSIONS_DIR is set.
#   "done" keeps the last 20 per repo.
#
# File: ${CCXP_LEDGER_FILE:-<profile>/ccxp-ledger.json}
# {"schema":4|5,"updated_at","next_job","lifetime_jobs",
#  "running":[{"job","title","context","prompt","agent","flags","task","no_task","thread","resumed","started_at","repo"?,"session"?,"session_label"?}],  (started_at = HH:MM local;
#                prompt = abs path of the saved job prompt, "" = not resumable; resumed = restart count)
#  "queued":[{"job","title","context","prompt","agent","flags","task","no_task","queued_at","queued_on","repo"?,"session"?,"session_label"?}],  (refused by the gate, held with their prompt; oldest first)
#  "next":[{"ref","text","context","added_at"}],
#  "done":[{"ref","text","context","closed_at"}],           (closed Next items, newest last, max 20 per repo; next, done, parked and threads may carry "repo")
#  "parked":[{"id","context","title"?}],
#  "threads":[{"slug","title","state":open|waiting-on-you|parked|closed,"question","question_ref","question_at",
#              "links":{"tasks","prs","jobs","decisions"},"briefing","created_at","updated_at"}],
#  "aliases":{"n12":"slug","r45":"slug","k3":"slug"},   (old refs resolve here, counters keep running so a ref is never issued twice)
#  "ref_counters":{"n","s","k"}}
# The JSON is the source of truth: compose replies from `render`/`show`, change it only via this script.
# context = absolute path of a context file ("" when none); this script only stores it.
# After every write, ccxp-ledger.md (same dir, same base name) is re-rendered: running, Next and
# parked items, each with ONE plain file:// URL (url-encoded absolute context path; cmd-clickable in vscode/terminal).
# Migration (first write onto an older file): the old file is copied to
# <file>.bak-<UTC timestamp>-<pid>, parked_ids become parked items with empty context, inputs/actions
# merge into next (legacy refs kept), the parked count and i/a counters are dropped. A legacy
# parked count larger than the ids it came with is reported on stderr (no placeholders invented).
# Text is cut to 300 chars, control chars stripped.
# Writes are atomic (temp file + mv); a missing or corrupt file starts fresh.
# Start log: `start` of a NEW job also appends "<epoch>\t<n>" to <ledger dir>/ccxp-ledger-starts.log (same base
# name, `-starts.log`; mode 600, append-only, no titles). The first time the log is created while the ledger
# already counts jobs, a one-time seed line `#seed\t<first-job estimate epoch>\t<log began epoch>` goes first, so the
# estimate of the first job (the oldest `<ledger>.bak-<UTC stamp>` migration backup, else the moment the log began)
# is kept. `stats` no longer reads the log (T20261215-384299: it counts finished tasks from the journal); nothing else writes it.
# Locking: every write (start, finish, next, park, ref next, job next, thread, context set, ...) is a read-modify-write under
# <ledger>.lock (waits up to ~10s, then fails with "could not lock"; a lock older than 60s is stale and broken), so concurrent
# sessions lose no rows and never share a number. Reads (show, reply, render) take no lock; the .md render is best-effort.
# Titles and paths only, NEVER secrets.


# Active profile dir (CCXP_PROFILE_DIR), see _session/profile-dir.sh.
# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../_session/lock.sh"
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/ledger-running.sh"   # LEDGER_JQ_RUNNING: the one definition of "running now"
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/ledger-threads.sh"
# Per-session isolation (T20261212-150481; design T20261212-144625 sections 2 and 4). The flag file <sessions>/.isolation turns it on;
# flag absent = the legacy single ledger, byte-identical. Flag on: _session/session.sh ledger-file resolves this caller's slot ledger
# (<sessions>/<label>/ledger.json); CCXP_LEDGER_FILE still wins. Decisions, authz and repos stay pinned to the profile dir.
ledger-sessions-dir() { printf '%s' "${CCXP_SESSIONS_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/ccxp-sessions}}"; }

ledger-isolated() { local d; d=$(ledger-sessions-dir); [[ -n "$d" && -f "$d/.isolation" ]]; }

LEDGER_RESOLVED=""   # the slot ledger path, set once per call by ledger-resolve (subshells inherit it)

# $1 failopen (1: an unresolvable caller reads as an empty ledger, never an error). Sets LEDGER_RESOLVED; returns session.sh's code.
ledger-resolve() {
  local script out rc=0
  LEDGER_RESOLVED=""
  [[ -z "${CCXP_LEDGER_FILE:-}" ]] && ledger-isolated || return 0
  script="$(dirname "${BASH_SOURCE[0]}")/../../_session/session.sh"
  [[ -r "$script" ]] || { [[ "${1:-0}" == 1 ]] || echo "ledger: cannot resolve this session's slot (session.sh missing)" >&2; return 3; }
  if [[ "${1:-0}" == 1 ]]; then out=$(bash "$script" ledger-file --fail-open) || rc=$?
  else out=$(bash "$script" ledger-file) || rc=$?; fi
  [[ $rc -eq 0 && -n "$out" ]] || { [[ $rc -ne 0 ]] || rc=3; return $rc; }
  LEDGER_RESOLVED="$out"
}

ledger-file() {
  if [[ -n "${CCXP_LEDGER_FILE:-}" ]]; then printf '%s' "$CCXP_LEDGER_FILE"; return 0; fi
  if ledger-isolated; then
    [[ -n "$LEDGER_RESOLVED" ]] || ledger-resolve 1 || true
    [[ -n "$LEDGER_RESOLVED" ]] && { printf '%s' "$LEDGER_RESOLVED"; return 0; }
    # isolation on and nothing resolved: a path nobody creates, which reads as an empty ledger (never the legacy file)
    printf '%s/.none/ledger.json' "$(ledger-sessions-dir)"; return 0
  fi
  printf '%s' "${CCXP_PROFILE_DIR:-}/ccxp-ledger.json"
}

# The directory profile-wide siblings (decisions, authz) live in: the profile dir once isolation is on (a slot ledger must not
# split them per session), else next to the ledger exactly as before.
ledger-shared-dir() {
  if ledger-isolated && [[ -n "${CCXP_PROFILE_DIR:-}" ]]; then printf '%s' "${CCXP_PROFILE_DIR%/}"; else dirname "$(ledger-file)"; fi
}

ledger-md-file() {
  local f; f=$(ledger-file)
  printf '%s.md' "${f%.json}"
}

ledger-starts-file() {
  local f; f=$(ledger-file)
  printf '%s-starts.log' "${f%.json}"
}

# $1 fallback epoch -> best estimate of when the first job started: the oldest `<ledger>.bak-<UTC stamp>-<pid>`
# migration backup next to the ledger, else the fallback.
ledger-first-estimate() {
  local f b st first=""
  f=$(ledger-file)
  while IFS= read -r b; do
    st="${b##*.bak-}"; st="${st%%-*}"
    [[ "$st" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || continue
    st=$(printf '%s' "$st" | jq -R 'try (strptime("%Y%m%dT%H%M%SZ") | mktime) catch empty' 2>/dev/null) || continue
    [[ "$st" =~ ^[0-9]+$ ]] || continue
    [[ -z "$first" || "$st" -lt "$first" ]] && first="$st"
  done < <(compgen -G "$f.bak-*" 2>/dev/null)
  printf '%s' "${first:-$1}"
}

# $1 job number -> append its start to the start log unless the job is already running or already logged.
# Best-effort: a failure here never fails `start`.
ledger-log-start() {
  local n="$1" lf cur now first
  lf=$(ledger-starts-file); now="${LEDGER_NOW:-$(date +%s)}"
  cur=$(ledger-read)
  printf '%s' "$cur" | jq -e --argjson n "$n" '[.running[] | select(.job == $n and .title != "(reserved)")] | length == 0' >/dev/null 2>&1 || return 0
  [[ -f "$lf" ]] && grep -q -E "^[0-9]+"$'\t'"$n\$" "$lf" 2>/dev/null && return 0
  mkdir -p "$(dirname "$lf")" 2>/dev/null || return 0
  if [[ ! -f "$lf" ]]; then
    : > "$lf" 2>/dev/null && chmod 600 "$lf" 2>/dev/null || return 0
    if printf '%s' "$cur" | jq -e '.lifetime_jobs > 0' >/dev/null 2>&1; then
      first=$(ledger-first-estimate "$now")
      printf '#seed\t%s\t%s\n' "$first" "$now" >> "$lf" 2>/dev/null || true
    fi
  fi
  printf '%s\t%s\n' "$now" "$n" >> "$lf" 2>/dev/null || true
  return 0
}

# stats [--json] [--repo <dir>]: the tasks FINISHED in the last 24 h and the rolling 28-day average per day, counted from
# the repo's dev/JOURNAL by journal-stats.sh (T20261215-384299); the start log and the job counters are not read.
ledger-stats() {
  local script; script="$(dirname "${BASH_SOURCE[0]}")/journal-stats.sh"
  [[ -r "$script" ]] || return 0
  bash "$script" "$@"
}

LEDGER_EMPTY='{"schema":4,"lifetime_jobs":0,"running":[],"next":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":0,"s":0,"k":0}}'

# jq defs for the task-per-job rule: a repo-changing row (flag) with neither a task id nor a declared --no-task reason is "untasked";
# tasknote is the text shown after its title in Running rows (empty for other rows).
LEDGER_JQ_TASK='def rc: ((.flags | split(",") | index("repo-changing")) != null);
  def untasked: rc and .task == "" and .no_task == "";
  def tasknote: if rc and .task == "" then (if .no_task != "" then " (no task: " + .no_task + ")" else " (no task)" end) else "" end;
'

# Scoping helpers (schema 5). sc(keys) keeps only the non-empty string fields among keys (so an unscoped row has no repo/session
# field at all); scoped = some row carries one, which is what makes the file schema 5.
LEDGER_JQ_SCOPE='def al: (if (.aliases | type) == "array" then {aliases: [.aliases[] | strings]} else {} end);
  def sc($ks): . as $o | reduce $ks[] as $k ({}; ($o[$k] | strings // "") as $v | if $v != "" then .[$k] = $v else . end);
  def scoped: [(.running // [])[], (.queued // [])[], (.next // [])[], (.done // [])[], (.parked // [])[], (.threads // [])[]] | any(has("repo") or has("session"));
'

# Stored form of a path under the profile dir: "${CLAUDE_CONFIG_DIR}/<rest>" (literal text, d82), so a renamed profile dir
# keeps working; paths outside it stay absolute. Reads expand it against the current profile dir (CCXP_PROFILE_DIR),
# writes collapse it. Old absolute rows read unchanged. Pass --arg P "${CCXP_PROFILE_DIR:-}".
LEDGER_JQ_PATHS='def pb: ($P | rtrimstr("/"));
  def xp: if pb != "" and type == "string" and startswith("${CLAUDE_CONFIG_DIR}/") then pb + "/" + ltrimstr("${CLAUDE_CONFIG_DIR}/") else . end;
  def cp: if pb != "" and type == "string" and startswith(pb + "/") then "${CLAUDE_CONFIG_DIR}/" + ltrimstr(pb + "/") else . end;
  def mp(f): (if has("running") then .running |= map(.context |= f | .prompt |= f) else . end)
    | (if has("queued") then .queued |= map(.context |= f | .prompt |= f) else . end)
    | (if has("next") then .next |= map(.context |= f) else . end)
    | (if has("done") then .done |= map(.context |= f) else . end)
    | (if has("parked") then .parked |= map(.context |= f) else . end)
    | (if has("threads") then .threads |= map(.briefing |= f) else . end)
    | (if has("decisions") then .decisions |= map(.context |= f) else . end);
'

# The one normalizer (jq `norm`): the ledger normalized to v3, old shapes included. A value of the wrong type reads as
# missing and costs only itself: lists and fields are tried one by one, so one bad value never empties the ledger. A row
# with no usable key (job, ref, id, slug) is not read; a write keeps it under "unread" (LEDGER_JQ_KEEP).
LEDGER_JQ_NORM='def arr: if type == "array" then .[] else empty end;
  def jobno: (numbers), (strings | tonumber?);
  def counter($c; $p; rows): ($c[$p] | jobno) // (if $c[$p] == null then 0 else ([rows | strings | ltrimstr($p) | tonumber?] | max // 0) end);
  def norm:
    if type == "object" then . else error("not a ledger") end
    | {schema: 4,
       updated_at: (.updated_at | strings // ""),
       lifetime_jobs: ((.lifetime_jobs | jobno) // (if .lifetime_jobs == null then 0 else ([((.running | arr), (.queued | arr)) | objects | .job | jobno] | max // 0) end)),
       running: [(.running | arr) | select(type == "object") | (.job | jobno) as $j
                 | {job: $j, title: (.title | strings // ""), context: (.context | strings // ""),
                  prompt: (.prompt | strings // ""), sha: (.sha | strings // ""), started_on: (.started_on | strings // ""), agent: (.agent | strings // ""), flags: (.flags | strings // ""),
                  task: (.task | strings // ""), no_task: (.no_task | strings // ""), thread: (.thread | strings // ""),
                  resumed: (.resumed | numbers // 0), started_at: (.started_at | strings // "")} + sc(["repo", "session", "session_label"]) + al
                 + (if (.no_checks | strings // "") != "" then {no_checks} else {} end)],
       queued: [(.queued | arr) | select(type == "object") | (.job | jobno) as $j
                | {job: $j, title: (.title | strings // ""), context: (.context | strings // ""), prompt: (.prompt | strings // ""), agent: (.agent | strings // ""),
                   flags: (.flags | strings // ""), task: (.task | strings // ""), no_task: (.no_task | strings // ""),
                   queued_at: (.queued_at | strings // ""), queued_on: (.queued_on | strings // "")} + sc(["repo", "session", "session_label"])
                   + (if (.resumed | numbers // 0) > 0 then {resumed} else {} end)
                   + (if (.no_checks | strings // "") != "" then {no_checks} else {} end)],
       next: [((.next | arr), (.inputs | arr), (.actions | arr))
              | select(type == "object" and (.ref | type) == "string")
              | {ref, text: (.text | strings // ""), context: (.context | strings // ""), added_at: (.added_at | strings // "")} + sc(["repo"]) + al],
       done: [(.done | arr) | select(type == "object" and (.ref | type) == "string")
              | {ref, text: (.text | strings // ""), context: (.context | strings // ""), closed_at: (.closed_at | strings // "")} + sc(["repo"])],
       parked: [(if (.parked | type) == "array" then .parked else .parked_ids end | arr)
                | (if type == "string" then {id: .} elif type == "object" then . else {} end)
                | select(.id | type == "string")
                | {id, context: (.context | strings // "")} + (if (.title | strings // "") != "" then {title} else {} end) + sc(["repo"]) + al],
       threads: [(.threads | arr) | select(type == "object" and (.slug | type) == "string")
                 | (.links | if type == "object" then . else {} end) as $l
                 | {slug, title: (.title | strings // ""),
                    state: (if (.state | strings // "open") | IN("open", "waiting-on-you", "parked", "closed") then (.state | strings // "open") else "open" end),
                    question: (.question | strings // ""), question_ref: (.question_ref | strings // ""), question_at: (.question_at | strings // ""),
                    links: {tasks: [($l.tasks | arr) | strings], prs: [($l.prs | arr) | strings],
                            jobs: [($l.jobs | arr) | numbers], decisions: [($l.decisions | arr) | strings]},
                    briefing: (.briefing | strings // ""), created_at: (.created_at | strings // ""), updated_at: (.updated_at | strings // "")} + sc(["repo"])],
       aliases: (.aliases | if type == "object" then with_entries(select(.value | type == "string")) else {} end),
       ref_counters: ((.ref_counters | if type == "object" then . elif . == null then {} else {n: "?", s: "?", k: "?"} end) as $c
                      | {n: counter($c; "n"; ((.next | arr), (.done | arr)) | objects | .ref),
                         s: counter($c; "s"; .aliases | objects | keys_unsorted[]),
                         k: counter($c; "k"; (.parked | arr) | if type == "object" then .id else . end)})}
    | (if (.queued | length) == 0 then del(.queued) else . end)
    | .schema = (if scoped then 5 else 4 end)
    | mp(xp);
'

# What a write keeps of the file it replaces: fields this script does not know, values it could not read and the change
# did not touch, and (under "unread") rows with no usable key and lists of the wrong type. `keep($file; $read; $changed)`,
# the last two in stored form, gives {out, setaside}.
LEDGER_JQ_KEEP='def rowkey($l):
    if $l == "parked" and type == "string" then .
    elif type != "object" then empty
    elif $l == "running" or $l == "queued" then (.job | jobno)
    elif $l == "parked" then (.id | strings)
    elif $l == "threads" then (.slug | strings)
    else (.ref | strings) end;
  def keepv($r; $n; $m):
    if ($r | type) == "object" and ($n | type) == "object" and ($m | type) == "object" then
      if $r == $n then $m else
        reduce ($r | keys_unsorted[]) as $k ($m;
          if ($n | has($k)) then
            if $n[$k] != $r[$k] and ($m | has($k)) then .[$k] = keepv($r[$k]; $n[$k]; $m[$k]) else . end
          elif ($m | has($k)) then .
          else .[$k] = $r[$k] end) end
    elif $m == $n then ($r | cp)
    else $m end;
  def splitrows($R; $l):
    (if $l == "next" then [$R.next, $R.inputs, $R.actions]
     elif $l == "parked" then
       (if ($R.parked | type) == "array" then [$R.parked]
        else [$R.parked_ids, ($R.parked | if type == "number" then null else . end)] end)
     else [$R[$l]] end) as $lists
    | reduce $lists[] as $v ({rows: [], unread: []};
        if ($v | type) == "array" then
          reduce $v[] as $x (.; if any($x | rowkey($l); true) then .rows += [$x] else .unread += [$x] end)
        elif $v == null then .
        else .unread += [$v] end);
  def mergerows($l; $raw; $n; $m):
    (reduce range(0; $n | length) as $i ({}; .[$n[$i] | rowkey($l) | tostring] += [$i])) as $at
    | reduce $m[] as $row ({taken: {}, out: []};
        .taken as $taken
        | [($at[($row | rowkey($l) // "") | tostring] // [])[] | select($taken[tostring] | not)] as $free
        | (first($free[] | select($n[.] == $row)) // $free[0]) as $i
        | (if $i == null then . else .taken[$i | tostring] = true end)
        | .out += [if $i == null or ($raw[$i] | type) != "object" or $raw[$i] == $n[$i] then $row else keepv($raw[$i]; $n[$i]; $row) end])
    | .out;
  def keep($R; $n; $m):
    reduce ("running", "queued", "next", "done", "parked", "threads") as $l ({out: $m, unread: {}};
      if $R[$l] == $n[$l] and ($l != "next" or ($R.inputs == null and $R.actions == null)) then .
      else splitrows($R; $l) as $s
        | (if ($m | has($l)) then .out[$l] = mergerows($l; $s.rows; ($n[$l] // []); $m[$l]) else . end)
        | (if $s.unread == [] then . else .unread[$l] = $s.unread end) end)
    | reduce ("aliases", "ref_counters") as $k (.;
        if $R[$k] == null or $R[$k] == $n[$k] then .
        elif ($R[$k] | type) == "object" then .out[$k] = keepv($R[$k] | del(.i, .a); $n[$k]; $m[$k])   # i, a: old counters, dropped
        else .unread[$k] = [$R[$k]] end)
    | .unread as $new
    | ($R.unread | if type == "object" then . elif . == null then {} else {other: [.]} end) as $old
    | (reduce ($new | keys_unsorted[]) as $k ($old; .[$k] = ([.[$k] | arrays[]] + $new[$k]))) as $all
    | {out: (.out
             + ($R | del(.schema, .updated_at, .lifetime_jobs, .next_job, .running, .queued, .next, .inputs, .actions, .done, .parked, .parked_ids,
                         .threads, .aliases, .ref_counters, .unread))
             + (if $all == {} then {} else {unread: $all} end)),
       setaside: ([$new[] | length] | add // 0)};
'

ledger-warn-unreadable() {
  [[ ! -s "$1" ]] || echo "ledger: warning: $1 cannot be read as a ledger; showing an empty one (the next write sets the file aside)" >&2
}

# Current ledger, normalized; defaults when missing. A file that cannot be read at all reads as empty, with a warning; the
# next write sets it aside (ledger-update-locked).
ledger-read() {
  local f out; f=$(ledger-file)
  if ! out=$(jq -c --arg P "${CCXP_PROFILE_DIR:-}" "$LEDGER_JQ_PATHS$LEDGER_JQ_SCOPE$LEDGER_JQ_NORM norm" "$f" 2>/dev/null); then
    out=""
    ledger-warn-unreadable "$f"
  fi
  printf '%s' "${out:-$LEDGER_EMPTY}"
}

# Render the markdown view of a normalized ledger ($1 = JSON) into ccxp-ledger.md. Best-effort.
ledger-render() {
  local md tmp; md=$(ledger-md-file)
  tmp=$(mktemp "$md.XXXXXX") || return 0
  if printf '%s' "$1" | jq -r --arg md "$md" --argjson az "$(authz-effective-if-file)" "$LEDGER_JQ_RUNNING$LEDGER_JQ_TASK"'
      def enc: split("/") | map(@uri) | join("/");
      def item($head): "- " + $head + "\n  "
        + (if .context != "" then "file://" + (.context | enc) else "(none)" end);
      def sect($name; $items): "## " + $name + " (" + ($items | length | tostring) + ")\n"
        + (if ($items | length) == 0 then "- none" else ($items | join("\n")) end) + "\n";
      "# CCXP ledger\n\nUpdated: " + (.updated_at // "") + "\n\nLedger: file://" + ($md | enc) + "\n\n"
      + (if (.threads | length) == 0 then "" else sect("Threads"; [.threads[] | select(.state != "closed")
          | "- \(.slug) [\(.state)] \(.title)" + (if .question != "" then " | " + .question else "" end) + "\n  "
            + (if .briefing != "" then "file://" + (.briefing | enc) else "(none)" end)]) + "\n" end)
      + sect("Running"; [.running[] | select(started) | item("r\(.job) [\(if .started_at != "" then .started_at else "--:--" end)] \(.title)\(tasknote)")]) + "\n"
      + (if ((.queued // []) | length) == 0 then "" else sect("Queued"; [.queued[] | item("q\(.job) \(.title)\(tasknote)")]) + "\n" end)
      + sect("Next"; [.next[] | item("\(.ref) \(.text)")]) + "\n"
      + sect("Parked"; [.parked[] | item(.id + (if .title then " " + .title else "" end))])
      + (if ($az | length) == 0 then "" else "\n" + sect("Authorization"; [$az[] | "- " + .key + ": " + .value]) end)' > "$tmp" 2>/dev/null; then
    chmod 600 "$tmp" 2>/dev/null
    mv "$tmp" "$md" 2>/dev/null || unlink "$tmp" 2>/dev/null
  else
    unlink "$tmp" 2>/dev/null
  fi
  return 0
}

# Copy an existing pre-v3 (or unreadable) file aside before its first v3 write; report a legacy
# parked count that exceeds its ids.
# $1 file, $2 schema about to be written: a schema 4 file is copied aside only when the write turns it into schema 5; a schema 5 file never is.
ledger-migrate-backup() {
  local f="$1" new="${2:-4}"
  [[ -s "$f" ]] || return 0
  jq -e '.schema == 5' "$f" >/dev/null 2>&1 && return 0
  jq -e '.schema == 4' "$f" >/dev/null 2>&1 && [[ "$new" != 5 ]] && return 0
  cp -p "$f" "$f.bak-$(date -u +%Y%m%dT%H%M%SZ)-$$" 2>/dev/null \
    || { echo "ledger: cannot back up $f; not migrating" >&2; return 1; }
  jq -r 'select(type == "object" and (.parked | type) == "number")
    | select(.parked > ((.parked_ids // []) | length))
    | "ledger: migrated old file: legacy parked count \(.parked) > \((.parked_ids // []) | length) ids; kept the ids only"' \
    "$f" >&2 2>/dev/null || true
}

# $1 jq filter over the normalized ledger; remaining args are jq args. Every ledger write runs under <ledger>.lock
# (bounded wait, stale lock broken, see ledger-with-lock), so two sessions cannot lose each other's rows.
# Callers must NOT already hold that lock (it is not re-entrant): call ledger-update directly, never inside ledger-with-lock.
ledger-update() { ledger-with-lock "$(ledger-file).lock" ledger-update-locked "$@"; }

# One jq run reads the file, applies the filter and puts back what the script could not read (LEDGER_JQ_KEEP). It prints
# three lines: the new ledger (normalized, for the caller and the view), the text to store, the count of values set aside.
# $1 file to read (/dev/null: none), $2 output file, $3 filter; the rest are jq args.
ledger-update-run() {
  local src="$1" out="$2" filter="$3"; shift 3
  jq -rn "$@" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg P "${CCXP_PROFILE_DIR:-}" \
    "$LEDGER_JQ_PATHS$LEDGER_JQ_SCOPE$LEDGER_JQ_NORM$LEDGER_JQ_KEEP"'[inputs] as $docs
      | (if ($docs | length) > 1 then error("unreadable") elif $docs == [] then {} else $docs[0] end) as $R
      | if ($R | type) == "object" and ($R.schema | numbers // 0) > 5 then error("newer") else . end
      | ($R | norm) as $N
      | ($N | ('"$filter"') | .schema = (if scoped then 5 else 4 end) | .updated_at = $now | .next_job = (.lifetime_jobs + 1)) as $M
      | keep($R; ($N | mp(cp)); ($M | mp(cp))) as $k
      | ($M | tojson), ($k.out | tojson), $k.setaside' "$src" > "$out" 2>/dev/null && [[ -s "$out" ]]
}

# The highest job number that still has a file of its own beside the ledger (saved prompt, checks, tries); 0 when none.
ledger-job-floor() {
  local p n top=0
  for p in "$(ledger-prompt-dir)"/*.md "$(ledger-file)".checks/*.json "$(ledger-file)".tries/*.json; do
    n="${p##*/}"; n="${n%.*}"
    [[ "$n" =~ ^[0-9]{1,9}$ ]] && ((10#$n > top)) && top=$((10#$n))
  done
  printf '%s' "$top"
}

ledger-update-locked() {
  local filter="$1"; shift
  local f tmp src verdict rc aside setaside
  f=$(ledger-file)
  mkdir -p "$(dirname "$f")" 2>/dev/null || return 1
  tmp=$(mktemp "$f.XXXXXX") || return 1
  src="$f"; [[ -e "$f" ]] || src=/dev/null
  if ! ledger-update-run "$src" "$tmp" "$filter" "$@"; then
    # why it failed: the filter said no, or the file is newer than this script, or it cannot be read at all
    verdict=ok
    if [[ -s "$f" ]]; then
      verdict=$(jq -rn '[inputs] | if length != 1 or (.[0] | type) != "object" then "bad" elif (.[0].schema | numbers // 0) > 5 then "newer" else "ok" end' "$f" 2>/dev/null); rc=$?
      [[ $rc -eq 0 ]] || { verdict=bad; [[ $rc -lt 126 && -r "$f" ]] || verdict=unchecked; }
    fi
    case "$verdict" in
      newer) unlink "$tmp" 2>/dev/null; echo "ledger: $f has a newer schema than this script (5); not writing" >&2; return 1 ;;
      unchecked) unlink "$tmp" 2>/dev/null; echo "ledger: cannot read $f; not writing" >&2; return 1 ;;
      bad)
        aside="$f.unreadable-$(date -u +%Y%m%dT%H%M%SZ)-$$"
        mv "$f" "$aside" 2>/dev/null || { unlink "$tmp" 2>/dev/null; echo "ledger: $f cannot be read and cannot be moved; not writing" >&2; return 1; }
        echo "ledger: $f cannot be read as a ledger; set aside as $aside, starting a new one" >&2
        ledger-update-run /dev/null "$tmp" ".lifetime_jobs = $(ledger-job-floor) | ($filter)" "$@" || { unlink "$tmp" 2>/dev/null; return 1; } ;;
      *) unlink "$tmp" 2>/dev/null; return 1 ;;
    esac
  fi
  chmod 600 "$tmp" 2>/dev/null
  LEDGER_LAST=$(head -n 1 "$tmp")
  setaside=$(tail -n 1 "$tmp")
  ( umask 077; sed -n 2p "$tmp" > "$tmp.new" ) && mv "$tmp.new" "$tmp" || { unlink "$tmp" 2>/dev/null; unlink "$tmp.new" 2>/dev/null; return 1; }
  chmod 600 "$tmp" 2>/dev/null
  ledger-migrate-backup "$f" "$(jq -r '.schema' <<<"$LEDGER_LAST" 2>/dev/null)" || { unlink "$tmp" 2>/dev/null; return 1; }
  mv "$tmp" "$f"
  [[ "$setaside" == 0 ]] || echo "ledger: warning: $setaside row(s) or value(s) in $f could not be read; kept under \"unread\" in it" >&2
  ledger-render "$LEDGER_LAST"
}

# --- Session scoping (schema 5) ---------------------------------------------------------------------------------------
# Who is calling: `_session/session.sh whoami --json` plus the live sessions (`list --json`), read once per process into
# LEDGER_SCOPE (a JSON object {repo, session, label, ids, live} or "" when unscoped). The registry belongs to the profile dir, so it is
# consulted only when CCXP_SESSIONS_DIR is set or this ledger file sits directly in the profile dir; a ledger at any other path
# (tests, `move --to-ledger` targets) is unscoped and behaves exactly as before. Every failure means unscoped.
LEDGER_SCOPE_LOADED=false
LEDGER_SCOPE=""
LEDGER_LIVE=""      # JSON array of the live sessions [{session,label,repo,ids}], "" when the registry is absent or unreadable
LEDGER_ALL="${CCXP_LEDGER_ALL:-}"

ledger-scope-load() {
  [[ "$LEDGER_SCOPE_LOADED" == true ]] && return 0
  LEDGER_SCOPE_LOADED=true; LEDGER_SCOPE=""; LEDGER_LIVE=""
  local script me live
  ledger-isolated && return 0   # one ledger per session: nothing to filter or stamp (a bug here must never widen what is seen)
  script="$(dirname "${BASH_SOURCE[0]}")/../../_session/session.sh"
  [[ -r "$script" ]] || return 0
  if [[ -z "${CCXP_SESSIONS_DIR:-}" ]]; then
    [[ -n "${CCXP_PROFILE_DIR:-}" && "$(dirname "$(ledger-file)")" == "${CCXP_PROFILE_DIR%/}" ]] || return 0
  fi
  # live sessions first: reconcile needs them even when the caller cannot be resolved (their rows are provably owned)
  live=$(bash "$script" list --json 2>/dev/null) || live=""
  LEDGER_LIVE=$(jq -c 'if type == "array" then [.[] | select(type == "object") | {session: (.session | strings // ""), label: (.label | strings // ""), repo: (.repo | strings // ""),
      ids: ([(.session | strings // "")] + [(.aliases // [])[] | strings] | map(select(. != "")))}] else error("not an array") end' <<<"${live:-}" 2>/dev/null) || LEDGER_LIVE=""
  me=$(bash "$script" whoami --json 2>/dev/null) || return 0
  LEDGER_SCOPE=$(jq -c --argjson live "${LEDGER_LIVE:-[]}" --argjson ok "$([[ -n "$LEDGER_LIVE" ]] && echo true || echo false)" \
    'select(type == "object" and (.session | strings // "") != "")
     | {repo: (.repo | strings // ""), session, label: (.label | strings // ""),
        ids: ([.session] + [(.aliases // [])[] | strings] | map(select(. != ""))), live: $live, live_ok: $ok}' <<<"$me" 2>/dev/null) || LEDGER_SCOPE=""
  return 0
}

# Stamp for rows this call creates: {} when unscoped, else {repo, session, session_label} (empty values left out).
ledger-scope-stamp() {
  ledger-scope-load
  [[ -n "$LEDGER_SCOPE" ]] || { printf '{}'; return 0; }
  jq -c '{repo, session, session_label: .label} | with_entries(select(.value != ""))' <<<"$LEDGER_SCOPE"
}

# Which repo the views filter on. Prints the repo name and returns 0 when a filter applies, returns 1 for the whole ledger.
#   --repo <name> (LEDGER_REPO): that repo, wherever the caller sits; the name matches the stored repo or its last path part.
#   --all (LEDGER_ALL, or CCXP_LEDGER_ALL in the environment): no filter; --repo and --mine given on the command line win over the environment.
#   --mine (LEDGER_MINE): the caller's own repo even with one live session; ignored when the caller cannot be resolved.
#   default: the caller's own repo, but only while two or more sessions are live.
LEDGER_MINE=""
LEDGER_REPO=""
LEDGER_ALLF=""      # --all was given on the command line (the environment alone does not conflict with --repo or --mine)
ledger-scope-repo() {
  # Isolation on (design T20261212-144625 section 5): the one ledger is this session's own, so --all, --mine, --repo and
  # CCXP_LEDGER_ALL are accepted but do nothing (no filter, no footer). Deleted after one release.
  ledger-isolated && return 1
  if [[ -n "$LEDGER_REPO" ]]; then printf '%s' "$LEDGER_REPO"; return 0; fi
  ledger-scope-load
  [[ -n "$LEDGER_SCOPE" ]] || return 1
  if [[ -n "$LEDGER_MINE" ]]; then jq -r '.repo' <<<"$LEDGER_SCOPE"; return 0; fi
  [[ -z "$LEDGER_ALL" ]] || return 1
  jq -e '(.live | length) >= 2' <<<"$LEDGER_SCOPE" >/dev/null 2>&1 || return 1
  jq -r '.repo' <<<"$LEDGER_SCOPE"
}

# One scope flag at the front of "$@": sets the variables above and SCOPE_N (words used, 0 when $1 is not a scope flag). Returns 2 on a bad value.
ledger-scope-opt() {
  SCOPE_N=0
  case "${1:-}" in
    --all) LEDGER_ALL=1; LEDGER_ALLF=1; SCOPE_N=1 ;;
    --mine) LEDGER_MINE=1; SCOPE_N=1 ;;
    --repo) [[ $# -ge 2 && "$2" =~ ^[A-Za-z0-9._/-]{1,80}$ ]] || { echo "ledger: --repo needs a repo name (letters, digits, . _ - /): ${2:-}" >&2; return 2; }
      LEDGER_REPO="$2"; SCOPE_N=2 ;;
  esac
  return 0
}

# Split "$@" into scope flags (consumed) and the rest (SCOPE_REST). --all excludes --repo and --mine.
ledger-scope-strip() {
  SCOPE_REST=()
  while [[ $# -gt 0 ]]; do
    ledger-scope-opt "$@" || return 2
    if [[ $SCOPE_N -gt 0 ]]; then shift "$SCOPE_N"; else SCOPE_REST+=("$1"); shift; fi
  done
  ledger-scope-conflict
}

ledger-scope-conflict() {
  [[ -z "$LEDGER_ALLF" || ( -z "$LEDGER_REPO" && -z "$LEDGER_MINE" ) ]] || { echo "ledger: --all cannot be combined with --repo or --mine" >&2; return 2; }
  [[ -z "$LEDGER_REPO" || -z "$LEDGER_MINE" ]] || { echo "ledger: --repo cannot be combined with --mine" >&2; return 2; }
  return 0
}

# jq predicate over a row: belongs to the filtered repo, or has no repo. $r is the repo, $loose true for --repo (also matches the last path part).
LEDGER_JQ_MINE='def mine: (.repo // "") == "" or .repo == $r or ($loose and ((.repo | split("/") | last) == $r));'

# The ledger as this session should see it (filter: see ledger-scope-repo). No filter: the full ledger, byte for byte as ledger-read.
ledger-view() {
  local cur repo; cur=$(ledger-read)
  # What is running NOW: started rows only. A "(reserved)" row only holds its number; it is listed as `reserved` (job numbers), never as running.
  cur=$(jq -c "$LEDGER_JQ_RUNNING"'([.running[] | select(reserved) | .job]) as $rv | (if ($rv | length) > 0 then . + {reserved: $rv} else . end) | .running |= map(select(started))' <<<"$cur" 2>/dev/null) || cur=$(ledger-read)
  repo=$(ledger-scope-repo) || { printf '%s' "$cur"; return 0; }
  jq -c --arg r "$repo" --argjson loose "$([[ -n "$LEDGER_REPO" ]] && echo true || echo false)" "$LEDGER_JQ_MINE"'
    .running |= map(select(mine)) | (if has("queued") then .queued |= map(select(mine)) else . end) | .next |= map(select(mine)) | .done |= map(select(mine))
    | .parked |= map(select(mine)) | .threads |= map(select(mine))' <<<"$cur" 2>/dev/null || printf '%s' "$cur"
}

# Footer for a filtered view: the rows hidden because they belong to another repo, e.g.
#   +4 in other sessions (shop-api: 3 next, 1 running)
# Counts running, Next and parked rows and open threads. Empty (prints nothing) when no filter applies or nothing is hidden.
ledger-footer() {
  local repo; repo=$(ledger-scope-repo) || return 0
  ledger-read | jq -r --arg r "$repo" --argjson loose "$([[ -n "$LEDGER_REPO" ]] && echo true || echo false)" "$LEDGER_JQ_RUNNING$LEDGER_JQ_MINE"'
    [(.running[] | select(started) | {repo, k: "running"}), (.next[] | {repo, k: "next"}), (.parked[] | {repo, k: "parked"}),
     (.threads[] | select(.state != "closed") | {repo, k: "thread"})]
    | map(select(mine | not)) as $h
    | if ($h | length) == 0 then empty else
        "+\($h | length) in other sessions (" + ($h | group_by(.repo) | map(. as $g | $g[0].repo + ": "
          + (["next", "running", "parked", "thread"] | map(. as $k | ([$g[] | select(.k == $k)] | length) as $n
              | if $n > 0 then "\($n) \($k)" + (if $k == "thread" and $n > 1 then "s" else "" end) else empty end) | join(", "))) | join("; ")) + ")"
      end' 2>/dev/null || true
}

ledger-int() {
  [[ "$1" =~ ^[0-9]{1,9}$ ]] || { echo "ledger: not a number (1-9 digits): $1" >&2; return 2; }
}

ledger-kid() { local k; k=$(ledger-refnum "${1:-}") || return 2; printf 'k%s' "$k"; }

# $1 text, $2 max chars
ledger-clip() { printf '%s' "${1:-}" | tr -d '\000-\037\177' | jq -Rrs --argjson n "${2:-300}" '.[0:$n]'; }

ledger-text() { ledger-clip "${1:-}" 300; }

# --context value: empty or an absolute path
ledger-ctx() {
  local c; c=$(ledger-clip "${1:-}" 500)
  [[ -z "$c" || "$c" == /* ]] || { echo "ledger: --context must be an absolute path: $c" >&2; return 2; }
  printf '%s' "$c"
}

# Split args into POS (positional), CTX/HAVE_CTX (--context) and TTL/HAVE_TTL (--title).
ledger-args() {
  POS=(); CTX=""; TTL=""; TXT=""; REF=""; HAVE_CTX=false; HAVE_TTL=false; HAVE_TXT=false
  THR=""; HAVE_THR=false; QUOTE=""; NOTE=""; SCOPE=""; SRC=""; ENF=""; HAVE_SCOPE=false; ALL=false; JSON=false
  PF=""; AGT=""; FLG=""; TASK=""; NOTASK=""; HAVE_TASK=false; HAVE_NOTASK=false; HAVE_PF=false; HAVE_AGT=false; HAVE_FLG=false; PSTDIN=false; SAT=""; HAVE_SAT=false
  CHECKS=""; NOCHECKS=""; NOLOCAL=""; CLASS=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --context) [[ $# -ge 2 ]] || { echo "ledger: --context needs a path" >&2; return 2; }
        CTX=$(ledger-ctx "$2") || return 2; HAVE_CTX=true; shift 2 ;;
      --text) [[ $# -ge 2 ]] || { echo "ledger: --text needs a value" >&2; return 2; }
        TXT=$(ledger-clip "$2" 300); HAVE_TXT=true; shift 2 ;;
      --ref) [[ $# -ge 2 ]] || { echo "ledger: --ref needs a value" >&2; return 2; }
        [[ "$2" =~ ^[nN][0-9]{1,9}$ ]] || { echo "ledger: --ref must look like n12: $2" >&2; return 2; }
        REF="n$((10#${2:1}))"; shift 2 ;;
      --prompt-file) [[ $# -ge 2 ]] || { echo "ledger: --prompt-file needs a path" >&2; return 2; }
        PF=$(ledger-ctx "$2") || return 2; HAVE_PF=true; shift 2 ;;
      --prompt-stdin) PSTDIN=true; shift ;;
      --checks) [[ $# -ge 2 ]] || { echo "ledger: --checks needs a path" >&2; return 2; }
        CHECKS=$(ledger-ctx "$2") || return 2; shift 2 ;;
      --no-checks) [[ $# -ge 2 && -n "$2" ]] || { echo "ledger: --no-checks needs a reason" >&2; return 2; }
        NOCHECKS=$(ledger-clip "$2" 200); shift 2 ;;
      --no-local) [[ $# -ge 2 && -n "$2" ]] || { echo "ledger: --no-local needs a reason" >&2; return 2; }
        NOLOCAL="$2"; shift 2 ;;
      --class) [[ $# -ge 2 && "$2" =~ ^[a-z][a-z-]{0,30}$ ]] || { echo "ledger: --class needs a job class (job-route.py classes)" >&2; return 2; }
        CLASS="$2"; shift 2 ;;
      --started-at) [[ $# -ge 2 ]] || { echo "ledger: --started-at needs HH:MM" >&2; return 2; }
        ledger-hm "$2" || return 2; SAT="$2"; HAVE_SAT=true; shift 2 ;;
      --agent) [[ $# -ge 2 ]] || { echo "ledger: --agent needs a value" >&2; return 2; }
        AGT=$(ledger-clip "$2" 80); HAVE_AGT=true; shift 2 ;;
      --flags) [[ $# -ge 2 ]] || { echo "ledger: --flags needs a value" >&2; return 2; }
        [[ -z "$2" || "$2" =~ ^(autopilot|needs-confirmation|detached|repo-changing)(,(autopilot|needs-confirmation|detached|repo-changing))*$ ]] \
          || { echo "ledger: --flags takes autopilot, needs-confirmation, detached, repo-changing (comma list): $2" >&2; return 2; }
        FLG="$2"; HAVE_FLG=true; shift 2 ;;
      --task) [[ $# -ge 2 ]] || { echo "ledger: --task needs a task id" >&2; return 2; }
        [[ "$2" =~ ^[Tt]([0-9]{8}-[0-9]{6}|[0-9]{1,6})$ ]] || { echo "ledger: --task must look like T20261121-412600: $2" >&2; return 2; }
        TASK="T${2:1}"; HAVE_TASK=true; shift 2 ;;
      --no-task) [[ $# -ge 2 && -n "$2" ]] || { echo "ledger: --no-task needs a reason" >&2; return 2; }
        NOTASK=$(ledger-bounded "$2" 200 --no-task) || return 2; HAVE_NOTASK=true; shift 2 ;;
      --thread) [[ $# -ge 2 ]] || { echo "ledger: --thread needs a slug or old ref" >&2; return 2; }
        THR="$2"; HAVE_THR=true; shift 2 ;;
      --quote) [[ $# -ge 2 ]] || { echo "ledger: --quote needs a value" >&2; return 2; }
        QUOTE=$(ledger-bounded "$2" 600 --quote) || return 2; shift 2 ;;
      --note) [[ $# -ge 2 ]] || { echo "ledger: --note needs a value" >&2; return 2; }
        NOTE=$(ledger-bounded "$2" 200 --note) || return 2; shift 2 ;;
      --scope) [[ $# -ge 2 ]] || { echo "ledger: --scope needs a value" >&2; return 2; }
        [[ "$2" =~ ^(global|repo:[A-Za-z0-9._-]{1,80})$ ]] || { echo "ledger: --scope must be global or repo:<name>: $2" >&2; return 2; }
        SCOPE="$2"; HAVE_SCOPE=true; shift 2 ;;
      --source) [[ $# -ge 2 ]] || { echo "ledger: --source needs a value" >&2; return 2; }
        SRC=$(ledger-bounded "$2" 120 --source) || return 2; shift 2 ;;
      --enforced-by) [[ $# -ge 2 ]] || { echo "ledger: --enforced-by needs a path or task id" >&2; return 2; }
        ENF=$(ledger-bounded "$2" 200 --enforced-by) || return 2; shift 2 ;;
      --all) ALL=true; shift ;;
      --json) JSON=true; shift ;;
      --title) [[ $# -ge 2 ]] || { echo "ledger: --title needs a value" >&2; return 2; }
        TTL=$(ledger-clip "$2" 120); HAVE_TTL=true; shift 2 ;;
      *) POS+=("$1"); shift ;;
    esac
  done
}

ledger-prefix() { [[ "${1:-}" =~ ^[nsk]$ ]] || { echo "ledger: prefix must be n, s or k: ${1:-}" >&2; return 2; }; }

# n3 / N3 / 3 -> 3 (legacy i3 / a3 also accepted)
ledger-refnum() {
  local n="${1:-}"; n="${n#[naskiNASKI]}"
  ledger-int "$n" || return 2
  [[ ${#n} -le 9 ]] || { echo "ledger: number too large: $n" >&2; return 2; }
  printf '%s' "$((10#$n))"
}

# $1 text, $2 context, $3 explicit ref (optional); prints the new n<k> ref
ledger-add() {
  local text; text=$(ledger-text "${1:-}")
  [[ -n "$text" ]] || { echo "ledger: empty text" >&2; return 2; }
  ledger-update '(if $r == "" then .ref_counters.n += 1
                  elif (.next | map(.ref) | index($r)) then error("ref taken")
                  else .ref_counters.n = ([.ref_counters.n, ($r[1:] | tonumber)] | max) end)
    | .next += [{ref: (if $r == "" then "n" + (.ref_counters.n | tostring) else $r end),
                 text: $t, context: $c, added_at: $now} + ($sc | del(.session, .session_label))]' \
    --arg t "$text" --arg c "${2:-}" --arg r "${3:-}" --argjson sc "$(ledger-scope-stamp)" || { echo "ledger: could not add (ref already open?)" >&2; return 1; }
  jq -r '.next[-1].ref' <<<"$LEDGER_LAST"
}

# $1 ref: n3, N3, 3 (bare = n3), or a legacy i3 / a3
ledger-done() {
  local r="${1:-}" p="n" n
  [[ "$r" =~ ^[sSkK] ]] && { echo "ledger: next refs are n<k> (or legacy i/a): $r" >&2; return 2; }
  n=$(ledger-refnum "$r") || return 2
  [[ "$r" =~ ^[iaIA] ]] && p=$(printf '%s' "${r:0:1}" | tr 'IA' 'ia')
  ledger-update '(.next | map(select(.ref == $r))) as $hit
    | .next |= map(select(.ref != $r))
    | .done = ((.done + ($hit | map({ref, text, context, closed_at: $now} + sc(["repo"])))) as $d
        | [range(0; $d | length) as $i | $d[$i] | select(. as $x | ([$d[$i + 1:][] | select((.repo // "") == ($x.repo // ""))] | length) < 20)])
    | .threads |= map(if .question_ref == $r then .question = "" | .question_ref = "" | .question_at = ""
                        | .state = (if .state == "waiting-on-you" then "open" else .state end) else . end)' --arg r "$p$n"
}

# $1 ref; uses TXT/CTX/HAVE_* from ledger-args
ledger-set() {
  local n x; n=$(ledger-refnum "${1:-}") || return 2
  [[ "$HAVE_TXT" == false || -n "$TXT" ]] || { echo "ledger: empty --text" >&2; return 2; }
  x=$(jq -nc --arg c "$CTX" --arg t "$TXT" --argjson hc "$HAVE_CTX" --argjson ht "$HAVE_TXT" \
    '(if $hc then {context: $c} else {} end) + (if $ht then {text: $t} else {} end)')
  ledger-update 'if (.next | map(.ref) | index($r)) then .next |= map(if .ref == $r then . + $x else . end)
                 else error("unknown ref") end' --arg r "n$n" --argjson x "$x" \
    || { echo "ledger: no open item n$n" >&2; return 1; }
}

# "1" when the trailing "Ledger: <path>" line is left out: --no-footer sets LEDGER_NO_FOOTER=1 (--footer sets 0), else the
# CCXP_LEDGER_FOOTER env (0|off|no|false leaves it out). Default: the line is printed (backward compatible); the HUD details show the path.
ledger-no-footer() {
  case "${LEDGER_NO_FOOTER:-}" in 1) echo 1; return ;; 0) echo 0; return ;; esac
  case "${CCXP_LEDGER_FOOTER:-1}" in 0 | off | no | false) echo 1 ;; *) echo 0 ;; esac
}

# Reads --no-footer / --footer out of the arguments into LEDGER_NO_FOOTER and leaves the rest in FOOTER_REST.
ledger-footer-strip() {
  LEDGER_NO_FOOTER=""; FOOTER_REST=()
  local a
  for a in "$@"; do
    case "$a" in --no-footer) LEDGER_NO_FOOTER=1 ;; --footer) LEDGER_NO_FOOTER=0 ;; *) FOOTER_REST+=("$a") ;; esac
  done
}

# Reply sections as plain text, ready to paste: Next, Running, Parked (empty ones omitted), then the Ledger line.
ledger-render-text() {
  ledger-scope-load   # once here, so the $(...) subshells below reuse it
  local md dec; md=$(ledger-md-file)
  [[ "$md" == /* ]] || md="$(pwd)/$md"
  dec=$(decisions-summary)
  decisions-render-file
  local view; view=$(ledger-view)
  if [[ $(jq '.threads | length' <<<"$view") -gt 0 ]]; then ledger-reply "" yes; return; fi
  jq -r --arg md "$md" --arg dec "$dec" --arg nf "$(ledger-no-footer)" --arg foot "$(ledger-footer)" --argjson az "$(authz-effective-if-file)" "$LEDGER_JQ_TASK"'
    def enc: split("/") | map(@uri) | join("/");
    def ctx: if .context != "" then "\n  file://" + (.context | enc) else "" end;
    def sect($name; $rows): if ($rows | length) == 0 then empty else $name + "\n" + ($rows | join("\n")) + "\n" end;
    sect("Next:"; [.next[] | "**\(.ref)** \(.text)" + ctx]),
    sect("Running:"; [.running[] | "r\(.job) [\(if .started_at != "" then .started_at else "--:--" end)] \(.title)\(tasknote)" + ctx]),
    sect("Queued:"; [(.queued // [])[] | "q\(.job) \(.title)\(tasknote) (waiting for a slot)" + ctx]),
    sect("Parked:"; [.parked[] | "**\(.id)**" + (if .title then " " + .title else "" end) + ctx]),
    (if ($az | length) == 0 then empty else sect("Authorization:"; [$az[] | "  " + .key + ": " + .value]) end),
    (if $dec != "" then $dec + "\n" else empty end),
    (if $foot != "" then $foot + "\n" else empty end),
    (if $nf == "1" then empty else "Ledger: " + $md end)' <<<"$view"
}

# Parse a context file name: tokens n|k<digits>-, then r|j<digits>- (j is legacy, printed as r), then t<8 digits>-<6 digits>-, each once
# and in that order; the first non-token starts the slug. A legacy trailing -t|T<taskid> is read as t. Prints "n= r= t= slug=".
ledger-ctxname() {
  local b="${1##*/}" n="" r="" t="" re_t='^[tT]([0-9]{8}-[0-9]{6})-(.*)$' re_tail='^(.*)-[tT]([0-9]{8}-[0-9]{6})$'
  b="${b%.md}"
  [[ "$b" =~ ^([nk][0-9]+)-(.*)$ ]] && { n="${BASH_REMATCH[1]}"; b="${BASH_REMATCH[2]}"; }
  [[ "$b" =~ ^[rj]([0-9]+)-(.*)$ ]] && { r="r${BASH_REMATCH[1]}"; b="${BASH_REMATCH[2]}"; }
  [[ "$b" =~ $re_t ]] && { t="t${BASH_REMATCH[1]}"; b="${BASH_REMATCH[2]}"; }
  [[ -z "$t" && "$b" =~ $re_tail ]] && { t="t${BASH_REMATCH[2]}"; b="${BASH_REMATCH[1]}"; }
  printf 'n=%s r=%s t=%s slug=%s\n' "$n" "$r" "$t" "$b"
}

# Reply tail in the user-mandated order (Running, Next, Parked, Ledger line), plain text, no markdown.
# $1 optional TL;DR text (printed first), $2 "no" to leave out the Decisions lines.
ledger-reply() {
  ledger-scope-load   # once here, so the $(...) subshells below reuse it
  local md dec=""; md=$(ledger-md-file)
  [[ "$md" == /* ]] || md="$(pwd)/$md"
  [[ "${2:-}" == "no" ]] || dec=$(decisions-summary)
  ledger-view | jq -r --arg md "$md" --arg tldr "${1:-}" --arg dec "$dec" --arg nf "$(ledger-no-footer)" --arg foot "$(ledger-footer)" --argjson az "$(authz-effective-if-file)" "$LEDGER_JQ_TASK$LEDGER_JQ_THREADS"'
    def ctx: if .context != "" then "\n  file://" + (.context | enc) else "\n  context: MISSING" end;
    def sect($name; $rows): if ($rows | length) == 0 then empty else $name + "\n" + ($rows | join("\n")) + "\n" end;
    . as $L |
    (if $tldr != "" then "TL;DR: " + $tldr + "\n" else empty end),
    (if (.threads | length) > 0 then
      tgroup($L; "Waiting on you:"; "waiting-on-you"), tgroup($L; "Open:"; "open"), tgroup($L; "Parked:"; "parked"), unthreaded($L)
    else
    sect("Running:"; [.running[] | "r\(.job) [\(if .started_at != "" then .started_at else "--:--" end)] \(.title)\(tasknote)" + ctx]),
    sect("Next:"; [.next[] | "\(.ref) \(.text)" + ctx]),
    sect("Parked:"; [.parked[] | .id + (if .title then " " + .title else "" end) + ctx])
    end),
    sect("Queued:"; [(.queued // [])[] | "q\(.job) \(.title)\(tasknote) (waiting for a slot)" + ctx]),
    (if ($az | length) == 0 then empty else sect("Authorization:"; [$az[] | "  " + .key + ": " + .value]) end),
    (if $dec != "" then $dec + "\n" else empty end),
    (if $foot != "" then $foot + "\n" else empty end),
    (if $nf == "1" then empty else "Ledger: " + $md end)'
}

# $1 file or "-" (stdin). Refs count only when they open a line (after list/bold markers), so prose is ignored.
ledger-check() {
  local src="${1:-}" draft want got missing extra rc=0 led
  [[ -n "$src" ]] || { echo "usage: ledger.sh check <replyfile|-> [--all]" >&2; return 2; }
  led=$(ledger-view)
  if [[ "$src" == "-" ]]; then draft=$(cat); else [[ -r "$src" ]] || { echo "ledger: cannot read $src" >&2; return 2; }; draft=$(<"$src"); fi
  # Threaded ledger: every running job stays listed (under its thread), a Next or parked item owned by a thread (old ref aliased) is
  # covered by the thread's block, and each open/waiting/parked thread must appear as a "thread <slug>" line. Old refs that resolve
  # (an item, a job, or an alias) are never EXTRA.
  want=$(jq -r '. as $L | [(.running[] | "r\(.job)"), (.next[] | select(.ref as $r | $L.aliases[$r] == null) | .ref),
    (.parked[] | select(.id as $r | $L.aliases[$r] == null) | .id)] | .[]' <<<"$led" | sort -u)
  local known; known=$(jq -r '[(.running[] | "r\(.job)"), (.next[] | .ref), (.parked[] | .id), (.aliases | keys[])] | .[]' <<<"$led" | sort -u)
  local twant tgot; twant=$(jq -r '.threads[] | select(.state != "closed") | .slug' <<<"$led" | sort -u)
  tgot=$(printf '%s\n' "$draft" | sed -nE 's/^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*[*_]*thread[[:space:]]+([a-z0-9][a-z0-9._-]*)[[:space:]]+\[(open|waiting-on-you|parked|closed)\].*$/\2/p' | sort -u)
  got=$(printf '%s\n' "$draft" | sed -nE 's/^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*[*_]*([rnk][0-9]{1,9})([^0-9A-Za-z].*)?$/\2/p' \
    | sed -E 's/^([rnk])0+([0-9])/\1\2/' | sort -u)
  missing=$(comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed '/^$/d')
  extra=$(comm -13 <(printf '%s\n' "$known") <(printf '%s\n' "$got") | sed '/^$/d')
  local tmiss textra
  tmiss=$(comm -23 <(printf '%s\n' "$twant") <(printf '%s\n' "$tgot") | sed '/^$/d')
  textra=$(comm -13 <(printf '%s\n' "$twant") <(printf '%s\n' "$tgot") | sed '/^$/d')
  [[ -z "$tmiss" ]] || { while read -r r; do echo "MISSING thread $r (in ledger, not in reply)"; done <<<"$tmiss"; rc=1; }
  [[ -z "$textra" ]] || { while read -r r; do echo "EXTRA thread $r (in reply, not an open thread in the ledger)"; done <<<"$textra"; rc=1; }
  local nobrief; nobrief=$(jq -r '.threads[] | select(.state != "closed" and .briefing == "") | .slug' <<<"$led")
  [[ -z "$nobrief" ]] || { while read -r r; do echo "NO-BRIEFING thread $r (briefing file is required: thread set $r --context <abs path>)"; done <<<"$nobrief"; rc=1; }
  [[ -z "$missing" ]] || { while read -r r; do echo "MISSING $r (in ledger, not in reply)"; done <<<"$missing"; rc=1; }
  local nocx; nocx=$(jq -r '[(.running[] | select(.context == "") | "r\(.job)"), (.next[] | select(.context == "") | .ref),
    (.parked[] | select(.context == "") | .id)] | .[]' <<<"$led")
  [[ -z "$nocx" ]] || { while read -r r; do echo "NO-CONTEXT $r (context file is required)"; done <<<"$nocx"; rc=1; }
  local notask; notask=$(jq -r "$LEDGER_JQ_TASK"'.running[] | select(untasked) | "r\(.job)"' <<<"$led")
  [[ -z "$notask" ]] || { while read -r r; do echo "NO-TASK $r (repo-changing job needs --task T<id> or --no-task \"<reason>\" on ledger.sh start)"; done <<<"$notask"; rc=1; }
  [[ -z "$extra" ]] || { while read -r r; do echo "EXTRA $r (in reply, not in ledger)"; done <<<"$extra"; rc=1; }
  local bad; bad=$(decisions-malformed)
  [[ -z "$bad" ]] || { printf '%s\n' "$bad"; rc=1; }
  return $rc
}

ledger-hm() { [[ "${1:-}" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { echo "ledger: time must be HH:MM (24h): ${1:-}" >&2; return 2; }; }

ledger-sha() { { shasum -a 256 "$1" 2>/dev/null || sha256sum "$1" 2>/dev/null; } | cut -d' ' -f1; }

ledger-prompt-dir() {
  if ledger-isolated; then printf '%s/prompts' "$(dirname "$(ledger-file)")"; else printf '%s/ccxp-prompts' "$(dirname "$(ledger-file)")"; fi
}

# True when $1 looks like it holds a credential (prompt saving and the decisions log share this check).
ledger-secret-like() {
  printf '%s' "${1:-}" | grep -Eq 'gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abpr]-[A-Za-z0-9-]{10,}|BEGIN [A-Z ]*PRIVATE KEY'
}

# Save stdin as the job prompt for job $1; prints the path. Refuses text that looks like a credential.
ledger-save-prompt() {
  local d f text; d=$(ledger-prompt-dir); f="$d/$1.md"
  text=$(head -c 200000)
  [[ -n "$text" ]] || { echo "ledger: empty prompt on stdin" >&2; return 2; }
  if ledger-secret-like "$text"; then
    echo "ledger: prompt looks like it holds a credential; not saved" >&2; return 2
  fi
  mkdir -p "$d" && chmod 700 "$d" 2>/dev/null
  local led; led=$(ledger-file)
  if [[ -e "$f" && -s "$led" ]] && ! jq -e 'type == "object"' "$led" >/dev/null 2>&1; then
    mv "$f" "$f.kept-$(date -u +%Y%m%dT%H%M%SZ)-$$" || return 1
  fi
  ( umask 077; printf '%s\n' "$text" > "$f" ) || return 1
  chmod 600 "$f" 2>/dev/null
  printf '%s' "$f"
}

# ---- Decisions log: ccxp-decisions.json (+ rendered .md, + archive) next to the ledger ----

decisions-file() {
  printf '%s' "${CCXP_DECISIONS_FILE:-$(ledger-shared-dir)/ccxp-decisions.json}"
}

decisions-md-file() { local f; f=$(decisions-file); printf '%s.md' "${f%.json}"; }

decisions-archive-file() { local f; f=$(decisions-file); printf '%s-archive.json' "${f%.json}"; }

DECISIONS_EMPTY='{"schema":1,"counter":0,"decisions":[]}'

# $1 text, $2 max chars, $3 label: strip control chars; reject (not cut) over-long or credential-like text.
ledger-bounded() {
  local t n; t=$(printf '%s' "${1:-}" | tr -d '\000-\037\177')
  n=$(printf '%s' "$t" | jq -Rrs 'length')
  [[ "$n" -le "$2" ]] || { echo "ledger: $3 is $n chars, max $2" >&2; return 2; }
  ledger-secret-like "$t" && { echo "ledger: $3 looks like it holds a credential; not saved" >&2; return 2; }
  printf '%s' "$t"
}

# Current decisions, normalized; defaults when missing. Entries without a d<n> ref and text are dropped
# (`check` reports them); the counter is never below the highest ref present.
decisions-read() {
  local f out; f=$(decisions-file)
  out=$(jq -c --arg P "${CCXP_PROFILE_DIR:-}" "$LEDGER_JQ_PATHS"'if type == "object" then . else {} end
    | [(.decisions | if type == "array" then .[] else empty end) | select(type == "object" and (.ref | strings | test("^d[0-9]{1,9}$")) and (.text | strings | length > 0))
       | {ref, text, quote: (.quote | strings // ""), scope: (.scope | strings // "global"), context: (.context | strings // ""),
          source: (.source | strings // ""), added_at: (.added_at | strings // ""),
          status: (if (.status | strings // "active") | IN("active", "superseded", "retired") then .status // "active" else "active" end),
          enforced_by: (.enforced_by | strings // ""), superseded_by: (.superseded_by | strings // ""), reason: (.reason | strings // ""), closed_at: (.closed_at | strings // "")}] as $d
    | {schema: 1, updated_at: (.updated_at | strings // ""),
       counter: ([(.counter | numbers // 0)] + [$d[].ref[1:] | tonumber] | max), decisions: $d}
    | mp(xp)' "$f" 2>/dev/null) || out=""
  printf '%s' "${out:-$DECISIONS_EMPTY}"
}

# Write $1 (JSON) to file $2 atomically, mode 600.
decisions-write() {
  local tmp; tmp=$(mktemp "$2.XXXXXX") || return 1
  printf '%s\n' "$1" > "$tmp" && chmod 600 "$tmp" 2>/dev/null && mv "$tmp" "$2" && return 0
  unlink "$tmp" 2>/dev/null; return 1
}

# Past 200 entries, retired/superseded ones closed over 90 days ago move to the archive file. $1 JSON; prints JSON.
decisions-archive() {
  local cur="$1" cutoff moved af arch
  [[ "$(jq '.decisions | length' <<<"$cur")" -gt 200 ]] || { printf '%s' "$cur"; return 0; }
  cutoff=$(date -u -d '90 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-90d +%Y-%m-%dT%H:%M:%SZ)
  moved=$(jq -c --arg c "$cutoff" '[.decisions[] | select(.status != "active" and .closed_at != "" and .closed_at < $c)]' <<<"$cur")
  [[ "$moved" != "[]" ]] || { printf '%s' "$cur"; return 0; }
  # the archive file holds the stored (collapsed) form, like the main file
  local movedstore
  movedstore=$(jq -c --arg P "${CCXP_PROFILE_DIR:-}" "${LEDGER_JQ_PATHS}{decisions: .} | mp(cp) | .decisions" <<<"$moved") || movedstore="$moved"
  af=$(decisions-archive-file)
  if [[ -e "$af" ]] && ! jq -e 'type == "object" and ((.schema | numbers // 1) <= 1) and ((.decisions // []) | type) == "array" and all((.decisions // [])[]; type == "object")' "$af" >/dev/null 2>&1; then
    echo "ledger: $af is not a valid archive; skipping archiving (fix or move it aside)" >&2
    printf '%s' "$cur"; return 0
  fi
  arch=$(jq -c --argjson m "$movedstore" 'if type == "object" then . else {} end | {schema: 1, decisions: ((.decisions // []) + $m)}' "$af" 2>/dev/null) \
    || arch=$(jq -nc --argjson m "$movedstore" '{schema: 1, decisions: $m}')
  decisions-write "$arch" "$af" || { printf '%s' "$cur"; return 0; }
  jq -c --argjson m "$moved" '.decisions |= map(select(.ref as $r | ($m | map(.ref) | index($r)) == null))' <<<"$cur"
}

# $1 jq filter over the normalized decisions; remaining args are jq args. Sets DECISIONS_LAST.
# The read-modify-write runs under a lock file (<file>.lock; waits up to ~10s, a lock older than 60s is stale).
decisions-update() { ledger-with-lock "$(decisions-file).lock" decisions-update-locked "$@"; }

# $1 lock file, then a command: run it under an exclusive lock (waits up to ~10s, a lock older than 60s is stale).
# Lock mechanics live in _session/lock.sh (an atomic noclobber lock file; never mkdir, see there).
ledger-with-lock() {
  local lock="$1" rc; shift
  lock_acquire "$lock" 60 100 0.1 || { echo "ledger: could not lock $lock" >&2; return 1; }
  "$@"; rc=$?
  lock_release "$lock"
  return $rc
}

decisions-update-locked() {
  local filter="$1"; shift
  local f cur new
  f=$(decisions-file)
  mkdir -p "$(dirname "$f")" 2>/dev/null || return 1
  if [[ -s "$f" ]]; then
    jq -e 'type == "object"' "$f" >/dev/null 2>&1 \
      || { echo "ledger: $f is not valid JSON; not overwriting it (fix or move it aside)" >&2; return 1; }
    jq -e '(.schema | numbers // 1) > 1' "$f" >/dev/null 2>&1 \
      && { echo "ledger: $f has a newer schema than this script (1); not writing" >&2; return 1; }
  fi
  local bad; bad=$(decisions-malformed)
  [[ -z "$bad" ]] || { printf '%s\n' "$bad" >&2; echo "ledger: $f has malformed entries; not writing (fix the file, then retry)" >&2; return 1; }
  cur=$(decisions-read)
  new=$(printf '%s' "$cur" | jq -c "$@" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$filter | .schema = 1 | .updated_at = \$now" 2>/dev/null) || return 1
  new=$(decisions-archive "$new")
  # fields this script does not know, and values it could not read and did not change, stay as the file had them
  local src="$f" stored; [[ -s "$f" ]] || src=/dev/null
  stored=$(printf '%s\n%s\n' "$cur" "$new" | jq -nc --slurpfile R "$src" --arg P "${CCXP_PROFILE_DIR:-}" "$LEDGER_JQ_PATHS$LEDGER_JQ_SCOPE$LEDGER_JQ_NORM$LEDGER_JQ_KEEP"'
    [inputs] as [$n, $m] | ($n | mp(cp)) as $n | ($m | mp(cp)) as $m | ($R[0] // {}) as $R
    | keepv($R; ($n | del(.decisions)); ($m | del(.decisions))) + {decisions: mergerows("done"; ($R.decisions // []); $n.decisions; $m.decisions)}') || return 1
  decisions-write "$stored" "$f" || return 1
  DECISIONS_LAST="$new"
  decisions-render-file
}

# Mark the customer rule book export pending (no-op without a configured rule book; best-effort, never fails the write).
decisions-rulebook-mark() {
  bash "$(dirname "${BASH_SOURCE[0]}")/../../agent-pairing/scripts/rulebook-pending.sh" mark --decisions "$(decisions-file)" >/dev/null 2>&1 || true
}

# Rewrite ccxp-decisions.md from the current file (no file, nothing to render). Best-effort.
decisions-render-file() {
  local f md tmp; f=$(decisions-file); [[ -f "$f" ]] || return 0
  md=$(decisions-md-file)
  tmp=$(mktemp "$md.XXXXXX") || return 0
  if decisions-read | jq -r --arg md "$md" '
      def enc: split("/") | map(@uri) | join("/");
      def day: .added_at[0:10];
      def item: "- " + .ref + " [" + day + "] " + .text
        + (if .quote != "" then "\n  quote: \"" + .quote + "\"" else "" end)
        + (if .context != "" then "\n  file://" + (.context | enc) else "" end)
        + (if .enforced_by != "" then "\n  enforced-by: " + .enforced_by else "" end);
      def num: .ref[1:] | tonumber;
      [.decisions[] | select(.status == "active")] as $act
      | [.decisions[] | select(.status != "active")] as $old
      | "# CCXP decisions\n\nUpdated: " + .updated_at + "\n\nDecisions: file://" + ($md | enc) + "\n\n"
        + "## Active (" + ($act | length | tostring) + ")\n"
        + (if ($act | length) == 0 then "- none\n" else
            ([$act[].scope] | unique | map(
              . as $s | "\n### " + $s + "\n" + ([$act[] | select(.scope == $s)] | sort_by(-num) | map(item) | join("\n")) + "\n") | join(""))
          end)
        + "\n## Superseded / retired (" + ($old | length | tostring) + ")\n"
        + (if ($old | length) == 0 then "- none\n" else
            ([$old | sort_by(-num)[] | "- " + .ref + " [" + day + "] " + .text + " - "
              + (if .status == "superseded" then "superseded by " + .superseded_by else "retired" + (if .reason != "" then ": " + .reason else "" end) end)
              + " (" + .closed_at[0:10] + ")"] | join("\n")) + "\n" end)' > "$tmp" 2>/dev/null; then
    chmod 600 "$tmp" 2>/dev/null
    mv "$tmp" "$md" 2>/dev/null || unlink "$tmp" 2>/dev/null
  else
    unlink "$tmp" 2>/dev/null
  fi
  return 0
}

# "Decisions: N active (latest: d4 text)" + the .md path; empty when there is no active decision.
decisions-summary() {
  local f md; f=$(decisions-file); [[ -f "$f" ]] || return 0
  md=$(decisions-md-file); [[ "$md" == /* ]] || md="$(pwd)/$md"
  decisions-read | jq -r --arg md "$md" '
    [.decisions[] | select(.status == "active")] as $a
    | if ($a | length) == 0 then empty else
        "Decisions: \($a | length) active (latest: \($a | max_by(.ref[1:] | tonumber) | .ref + " " + (.text | if length > 100 then .[0:100] + "..." else . end)))\n  " + $md
      end'
}

# d3 / D3 / 3 -> d3
decisions-id() {
  local n="${1:-}"; n="${n#[dD]}"
  ledger-int "$n" || return 2
  printf 'd%s' "$((10#$n))"
}

# Lines that make `check` fail: entries the reader would drop, duplicate refs, bad status.
decisions-malformed() {
  local f; f=$(decisions-file); [[ -s "$f" ]] || return 0
  jq -r 'if type != "object" then "MALFORMED decisions file (not a JSON object)"
    elif ((.decisions // []) | type) != "array" then "MALFORMED decisions is not an array" else
      ((.decisions // []) | to_entries[]
        | select((.value | type != "object") or ((.value.ref | strings | test("^d[0-9]{1,9}$")) | not)
                 or ((.value.text | strings | length) == 0)
                 or ((.value.status // "active") | IN("active", "superseded", "retired") | not))
        | "MALFORMED decision entry #\(.key) (needs a d<n> ref, text and a valid status)"),
      ([(.decisions // [])[] | select(type == "object") | .ref] | group_by(.) | map(select(length > 1) | "MALFORMED duplicate decision ref \(.[0])")[])
    end' "$f" 2>/dev/null || echo "MALFORMED decisions file (not valid JSON)"
}

# Plain-text view of one entry (JSON on stdin).
decisions-entry-text() {
  jq -r '"\(.ref) [\(.added_at[0:10])] \(.scope): \(.text)"
    + (if .status != "active" then "\n  status: \(.status)" + (if .superseded_by != "" then " by \(.superseded_by)" else "" end)
        + (if .reason != "" then " (\(.reason))" else "" end) + (if .closed_at != "" then " on \(.closed_at[0:10])" else "" end) else "" end)
    + (if .quote != "" then "\n  quote: \"\(.quote)\"" else "" end)
    + (if .context != "" then "\n  context: \(.context)" else "" end)
    + (if .source != "" then "\n  source: \(.source)" else "" end)
    + (if .enforced_by != "" then "\n  enforced-by: \(.enforced_by)" else "" end)'
}

# $1 ref; prints status ("" when unknown)
decisions-status() { decisions-read | jq -r --arg r "$1" '[.decisions[] | select(.ref == $r) | .status][0] // ""'; }

# The --context path (CTX) must not look like a credential.
decisions-ctx-ok() {
  ledger-secret-like "$CTX" && { echo "ledger: --context looks like it holds a credential; not saved" >&2; return 1; }
  return 0
}

# Error for a ref that is not in the live file: archived entries are read-only history.
decisions-missing() {
  if jq -e --arg r "$1" '.decisions[]? | select(.ref == $r)' "$(decisions-archive-file)" >/dev/null 2>&1; then
    echo "ledger: $1 is archived (closed history); nothing to change" >&2
  else
    echo "ledger: no decision $1" >&2
  fi
}

# ---- Decision review: deterministic, token-free checks over the active decisions ----
# Overlap = shared meaningful words (stopword-filtered); stale = gone context file, a past date next to a
# "retire this decision/once/after/until" phrase, or old with no source; contradiction = opposite polarity or a
# different number for the same unit word between two overlapping decisions. Flags only; never decides.
DECISIONS_REVIEW_JQ=$(cat <<'JQ'
def stopwords: ["the","and","for","are","but","not","with","this","that","from","have","has","had","was","were","will","would","should","shall","can","could","may","its","our","you","your","all","any","use","used","using","when","then","than","into","onto","out","off","per","via","also","just","only","each","every","before","after","once","until","unless","never","always","must","dont","does","doing","done","being","been","they","them","their","there","here","what","which","who","how","why","where","about","over","under","too","very","more","most","some","such","own","same","other","new","one","two","get","got","let","make","made","need","needs","want","wants","like","allowed","forbidden","permitted","required","yes","repo","decision","decisions","owner","rule","rules","retire"];
(stopwords | map({(.): true}) | add) as $S
| def words: ascii_downcase | [match("[a-z0-9]+"; "g").string] | map(select(length >= 3 and ($S[.] | not))) | unique;
def inter($a; $b): $a | map(select(. as $x | any($b[]; . == $x)));
def compat($a; $b): $a == $b or $a == "global" or $b == "global";
def norm: ascii_downcase | gsub("must not"; "never") | gsub("(not|never|n.t) +(be +)?(allowed|permitted|ok|okay)"; "forbidden")
  | gsub("off[- ]limits"; "forbidden") | gsub("do not|don.t|dont"; "never");
def pol: norm as $n
  | ($n | test("\\b(never|not|no|forbidden|ban|banned|avoid|disallow|disallowed|prohibited|without)\\b")) as $neg
  | ($n | test("\\b(always|must|yes|allowed|permitted|required|require|requires|mandatory)\\b")) as $pos
  | if $neg and ($pos | not) then -1 elif $pos and ($neg | not) then 1 else 0 end;
def nums: [match("([0-9]+(?:\\.[0-9]+)?) *([a-z]{3,})"; "g").captures | {n: .[0].string, u: .[1].string}] | map(select(.u as $u | $S[$u] | not));
def clash($a; $b):
  if ($a.pol * $b.pol) == -1 then "opposite wording: never/not/forbidden vs always/must/allowed"
  else ([($a.nums[] as $x | $b.nums[] as $y | select($x.u == $y.u and ($x.n | tonumber) != ($y.n | tonumber)) | "different number for \"\($x.u)\": \($x.n) vs \($y.n)")] | .[0]) end;
(now - ($grace * 86400) | strftime("%Y-%m-%d")) as $cut
| def stale($e): ($e.text + " " + $e.quote) as $t | [
    (if any($missing[]; . == $e.ref) then "context file is gone: \($e.context)" else empty end),
    (if ($t | test("retire this decision|\\bonce\\b|\\bafter\\b|\\buntil\\b"; "i")) and ([$t | match("[0-9]{4}-[0-9]{2}-[0-9]{2}"; "g").string] | any(. < $cut))
       then "its retire/once/after condition names a date that has passed" else empty end),
    (if $e.source == "" and (try (((now - ($e.added_at | fromdateiso8601)) / 86400) > $maxage) catch false)
       then "older than \($maxage) days with no source" else empty end)];
[.decisions[] | select(.status == "active")] as $act0
| ($act0 | map(select($scope == "" or .scope == $scope))
    | map(. + {w: (.text + " " + .quote | words), pol: (.text | pol), nums: (.text | ascii_downcase | nums)})) as $E
| def pair($a; $b): inter($a.w; $b.w) as $sh | select(compat($a.scope; $b.scope) and ($sh | length) >= 2)
    | {a: $a.ref, b: $b.ref, score: ($sh | length), shared: $sh, clash: clash($a; $b)};
if $mode == "add" then
  ($E | map(select(.ref == $newref)) | .[0]) as $n
  | ($E | map(select(.ref != $newref))) as $o
  | ([$o[] | . as $x | pair($n; $x) | {ref: $x.ref, scope: $x.scope, text: $x.text, score, shared, clash}] | sort_by(-.score)) as $rel
  | {others: ($o | length),
     related: ($rel | map(del(.clash)) | .[0:5]),
     stale: [$o[] | . as $x | stale($x) as $r | select($r | length > 0) | {ref, text, reasons: $r}],
     contradictions: [$rel[] | select(.clash != null) | {a: $newref, b: .ref, reason: .clash}]}
else
  ([range(0; $E | length) as $i | range($i + 1; $E | length) as $j | pair($E[$i]; $E[$j])]) as $pairs
  | {others: ($E | length),
     overlaps: ($pairs | map(del(.clash))),
     groups: ((reduce $pairs[] as $p ([]; . as $g
        | ([$g[] | select(any(.[]; . == $p.a or . == $p.b))]) as $hit
        | ([$g[] | select(any(.[]; . == $p.a or . == $p.b) | not)]) + [([$hit[][]] + [$p.a, $p.b] | unique)]))
       | map(. as $refs | {refs: $refs, shared: ([$pairs[] | . as $p | select(any($refs[]; . == $p.a)) | .shared[]] | unique)})),
     stale: [$E[] | . as $x | stale($x) as $r | select($r | length > 0) | {ref, text, reasons: $r}],
     contradictions: [$pairs[] | select(.clash != null) | {a, b, reason: .clash}]}
end
JQ
)

# Refs of active decisions whose --context file no longer exists, as a JSON array.
decisions-missing-ctx() {
  local r c out=""
  while IFS=$'\t' read -r r c; do [[ -e "$c" ]] || out+="$r"$'\n'; done \
    < <(decisions-read | jq -r '.decisions[] | select(.status == "active" and .context != "") | [.ref, .context] | @tsv')
  printf '%s' "$out" | jq -Rsc 'split("\n") | map(select(. != ""))'
}

# $1 mode (add|all), $2 new ref (add), $3 scope filter ("" = none); prints the review JSON.
decisions-review-json() {
  local age="${CCXP_DECISIONS_MAX_AGE_DAYS:-90}" grace="${CCXP_DECISIONS_DATE_GRACE_DAYS:-7}"
  [[ "$age" =~ ^[0-9]{1,5}$ ]] || age=90; [[ "$grace" =~ ^[0-9]{1,5}$ ]] || grace=7
  decisions-read | jq -c --arg mode "$1" --arg newref "${2:-}" --arg scope "${3:-}" --argjson maxage "$age" --argjson grace "$grace" \
    --argjson missing "$(decisions-missing-ctx)" "$DECISIONS_REVIEW_JQ"
}

DECISIONS_REVIEW_LINE='Review these with the owner: retire stale ones, consolidate overlaps via `decision supersede`, and raise any contradiction before acting.'

# $1 review JSON (add mode), $2 new ref: the block printed after `decision add|supersede` (stderr). Nothing when no other decision is active.
decisions-review-block() {
  local j="$1" n
  n=$(jq -r '.others' <<<"$j") || return 0
  [[ "$n" =~ ^[0-9]+$ && "$n" -gt 0 ]] || return 0
  jq -r --arg new "$2" '
    "Review existing decisions (new \($new); \(.others) other active):",
    (if (.related | length) > 0 then "  related active decisions:" else empty end),
    (.related[] | "    \(.ref) [\(.scope)] shares \(.score) words (\(.shared | join(", "))): \(.text[0:100])"),
    (if (.stale | length) > 0 then "  possibly stale:" else empty end),
    (.stale[] | "    \(.ref): \(.reasons | join("; ")) -- \(.text[0:100])"),
    (.contradictions[] | "  possible contradiction: review \(.a) vs \(.b) (\(.reason))"),
    (if (.related | length) + (.stale | length) + (.contradictions | length) == 0 then "  nothing flagged" else empty end)' <<<"$j" >&2
  printf '%s\n' "$DECISIONS_REVIEW_LINE" >&2
}

# $1 review JSON (all mode): the text view of `decision review`.
decisions-review-text() {
  jq -r --arg line "$DECISIONS_REVIEW_LINE" '
    "Decision review (\(.others) active):",
    (if (.groups | length) > 0 then "  overlap groups:" else empty end),
    (.groups[] | "    \(.refs | join(", ")) (shared: \(.shared | join(", ")))"),
    (if (.stale | length) > 0 then "  possibly stale:" else empty end),
    (.stale[] | "    \(.ref): \(.reasons | join("; ")) -- \(.text[0:100])"),
    (.contradictions[] | "  possible contradiction: review \(.a) vs \(.b) (\(.reason))"),
    (if (.groups | length) + (.stale | length) + (.contradictions | length) == 0 then "  nothing flagged" else $line end)' <<<"$1"
}

# After add/supersede: the review block for the new entry (DECISIONS_LAST), on stderr; never fails the caller.
decisions-review-after() {
  local ref rj; ref=$(jq -r '.decisions[-1].ref' <<<"$DECISIONS_LAST")
  rj=$(decisions-review-json add "$ref" "") || return 0
  decisions-review-block "$rj" "$ref" || true
  return 0
}

# decision add|supersede|retire|list|show ...
# d85: a decision that names one task belongs in that task file's design section; warn (never refuse).
decisions-task-warn() {
  local t; t=$(printf '%s' "$1" | grep -oE 'T[0-9]{8}-[0-9]{6}' | head -1 || true)
  [[ -z "$t" ]] || echo "ledger: note: this text names $t; a decision that belongs to one task goes in that task file's design section (dev/TODO/$t-*.md), the log holds only cross-task standing rules (d85). Recorded anyway." >&2
  return 0
}

ledger-decision() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    add)
      ledger-args "$@" || return 2
      local text; text=$(ledger-bounded "${POS[0]:-}" 400 "decision text") || return 2
      [[ -n "$text" ]] || { echo "ledger: empty decision text" >&2; return 2; }
      decisions-ctx-ok || return 2
      decisions-task-warn "$text"
      decisions-update '.counter += 1 | .decisions += [{ref: ("d" + (.counter | tostring)), text: $t, quote: $q, scope: $s,
          context: $c, source: $src, enforced_by: $enf, added_at: $now, status: "active", superseded_by: "", reason: "", closed_at: ""}]' \
        --arg t "$text" --arg q "$QUOTE" --arg s "${SCOPE:-global}" --arg c "$CTX" --arg src "$SRC" --arg enf "$ENF" || return 1
      decisions-rulebook-mark
      jq -r '.decisions[-1].ref' <<<"$DECISIONS_LAST"
      decisions-review-after ;;
    supersede)
      ledger-args "$@" || return 2
      local r st text; r=$(decisions-id "${POS[0]:-}") || return 2
      text=$(ledger-bounded "${POS[1]:-}" 400 "decision text") || return 2
      [[ -n "$text" ]] || { echo "ledger: empty decision text" >&2; return 2; }
      decisions-ctx-ok || return 2
      decisions-task-warn "$text"
      st=$(decisions-status "$r")
      [[ -n "$st" ]] || { decisions-missing "$r"; return 1; }
      [[ "$st" == active ]] || { echo "ledger: $r is already $st" >&2; return 1; }
      decisions-update '(.decisions | map(select(.ref == $r)) | .[0]) as $old | (.counter += 1) | ("d" + (.counter | tostring)) as $new
        | .decisions |= map(if .ref == $r then .status = "superseded" | .superseded_by = $new | .closed_at = $now else . end)
        | .decisions += [{ref: $new, text: $t, quote: $q, scope: (if $hs then $s else $old.scope end),
            context: $c, source: $src, enforced_by: $enf, added_at: $now, status: "active", superseded_by: "", reason: "", closed_at: ""}]' \
        --arg r "$r" --arg t "$text" --arg q "$QUOTE" --arg s "$SCOPE" --argjson hs "$HAVE_SCOPE" --arg c "$CTX" --arg src "$SRC" --arg enf "$ENF" || return 1
      decisions-rulebook-mark
      jq -r '.decisions[-1].ref' <<<"$DECISIONS_LAST"
      decisions-review-after ;;
    enforce) # enforce <ref> [<path or task id>]: record (or, with no target, clear) what enforces the decision
      ledger-args "$@" || return 2
      local r st tgt; r=$(decisions-id "${POS[0]:-}") || return 2
      tgt=$(ledger-bounded "${POS[1]:-${ENF}}" 200 "enforced-by") || return 2
      st=$(decisions-status "$r")
      [[ -n "$st" ]] || { decisions-missing "$r"; return 1; }
      [[ "$st" == active ]] || { echo "ledger: $r is already $st" >&2; return 1; }
      decisions-update '.decisions |= map(if .ref == $r then .enforced_by = $e else . end)' --arg r "$r" --arg e "$tgt" || return 1
      decisions-rulebook-mark
      printf '%s\n' "$r" ;;
    review)
      ledger-args "$@" || return 2
      local rj; rj=$(decisions-review-json all "" "$SCOPE") || { echo "ledger: decision review failed" >&2; return 1; }
      if [[ "$JSON" == true ]]; then jq -c 'del(.others)' <<<"$rj"; else decisions-review-text "$rj"; fi ;;
    retire)
      ledger-args "$@" || return 2
      local r st reason; r=$(decisions-id "${POS[0]:-}") || return 2
      reason=$(ledger-bounded "${POS[1]:-}" 200 "reason") || return 2
      st=$(decisions-status "$r")
      [[ -n "$st" ]] || { decisions-missing "$r"; return 1; }
      [[ "$st" == active ]] || { echo "ledger: $r is already $st" >&2; return 1; }
      decisions-update '.decisions |= map(if .ref == $r then .status = "retired" | .reason = $why | .closed_at = $now else . end)' \
        --arg r "$r" --arg why "$reason" || return 1
      decisions-rulebook-mark
      printf '%s\n' "$r" ;;
    list)
      ledger-args "$@" || return 2
      local rows
      rows=$(decisions-read | jq -c --argjson all "$ALL" --arg s "$SCOPE" --argjson hs "$HAVE_SCOPE" \
        '[.decisions[] | select($all or .status == "active") | select(($hs | not) or .scope == $s)] | sort_by(-(.ref[1:] | tonumber))')
      if [[ "$JSON" == true ]]; then printf '%s\n' "$rows"; return 0; fi
      [[ "$rows" != "[]" ]] || { echo "no decisions"; return 0; }
      jq -c '.[]' <<<"$rows" | while IFS= read -r row; do decisions-entry-text <<<"$row"; done ;;
    show)
      local r st f; r=$(decisions-id "${1:-}") || return 2
      st=$(decisions-status "$r")
      if [[ -n "$st" ]]; then
        decisions-read | jq -c --arg r "$r" '.decisions[] | select(.ref == $r)' | decisions-entry-text
      elif f=$(decisions-archive-file) && jq -e --arg r "$r" '.decisions[]? | select(.ref == $r)' "$f" >/dev/null 2>&1; then
        echo "(archived)"
        jq -c --arg r "$r" --arg P "${CCXP_PROFILE_DIR:-}" "${LEDGER_JQ_PATHS}"'.decisions[] | select(.ref == $r) | .context |= xp' "$f" | decisions-entry-text
      else
        echo "ledger: no decision $r" >&2; return 1
      fi ;;
    *) echo "usage: ledger.sh decision add <text> [--quote q] [--scope global|repo:<name>] [--context <abs path>] [--source s] [--enforced-by <path|T id>] | supersede <ref> <text> [same options] | enforce <ref> [<path or task id>] | retire <ref> [reason] | list [--all] [--scope s] [--json] | show <ref> | review [--scope s] [--json]" >&2; return 2 ;;
  esac
}

# ---- Authorization list: ccxp-authz.json next to the ledger. Unknown or unlisted keys are NO (ask). ----

authz-file() {
  printf '%s' "${CCXP_AUTHZ_FILE:-$(ledger-shared-dir)/ccxp-authz.json}"
}

# Known capability keys, in display order: key<TAB>note. Everything ships as no.
AUTHZ_KNOWN="customer_visible_posts	posts customers can see (issue/PR comments, announcements, release notes)
tagging	git tags and releases
pushing_artifacts	registries, promote and publish
github_issues_update_close	update or close GitHub issues
gitlab_issues_update_close	update or close GitLab issues
delete_data	delete data with no recoverable copy
secret_handling	create, rotate, read or move secrets
spend_money	anything that costs money
third_party_messages	email or DM to a third party
admin_or_bypass	admin actions, branch-protection bypass
install_software_outside_repo	install software outside the repo
owner_accounts_credentials	use the owner's accounts or credentials
unlisted_other	anything not listed above"

authz-entries() {
  local f; f=$(authz-file)
  jq -c 'if type == "object" and (.entries | type) == "object" then .entries else {} end
    | with_entries(select(.value | type == "object") | .value |= {value: (if .value == "yes" then "yes" else "no" end),
        note: (.note | strings // ""), quote: (.quote | strings // ""), date: (.date | strings // "")})' "$f" 2>/dev/null || printf '{}'
}

# Effective list as a JSON array [{key,value,note,quote,date}]: known keys first (default no), then extras.
authz-effective() {
  local known e; known=$(printf '%s\n' "$AUTHZ_KNOWN" | jq -Rn '[inputs | split("\t") | {key: .[0], note: .[1]}]')
  e=$(authz-entries); [[ -n "$e" ]] || e='{}'
  jq -nc --argjson k "$known" --argjson e "$e" '
    ([$k[] | .key]) as $names
    | [$k[] | . as $d | ($e[$d.key] // {}) | {key: $d.key, value: (.value // "no"), note: (if (.note // "") != "" then .note else $d.note end),
        quote: (.quote // ""), date: (.date // "")}]
      + [$e | to_entries[] | select(.key as $n | $names | index($n) | not) | {key, value: .value.value, note: .value.note, quote: .value.quote, date: .value.date}]'
}

# Same, but [] when no authz file exists yet (keeps replies unchanged for users who never set one).
authz-effective-if-file() {
  [[ -f "$(authz-file)" ]] && authz-effective || printf '[]'
}

authz-update() {
  local f tmp src; f=$(authz-file); src=/dev/null
  if [[ -s "$f" ]]; then
    src="$f"
    jq -e 'type == "object" and (.entries == null or (.entries | type) == "object")' "$f" >/dev/null 2>&1 \
      || { echo "ledger: $f is not valid JSON or its entries are not an object; not overwriting it (fix or move it aside)" >&2; return 1; }
    jq -e '(.schema | numbers // 1) > 1' "$f" >/dev/null 2>&1 \
      && { echo "ledger: $f has a newer schema than this script (1); not writing" >&2; return 1; }
  fi
  # only the entry being set changes: every other entry and key stays as it is, read or not
  tmp=$(jq -nc --arg k "$1" --arg v "$2" --arg q "$3" --arg n "$4" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '(input? // {}) as $o
     | {schema: 1, updated_at: $now,
        entries: (($o.entries // {}) | .[$k] = ((.[$k] | if type == "object" then . else {} end) + {value: $v, note: $n, quote: $q, date: $now}))}
       + ($o | del(.schema, .updated_at, .entries))' "$src") || return 1
  decisions-write "$tmp" "$f"
}

ledger-authz() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    list)
      authz-effective | jq -r --argjson j "$([[ "${1:-}" == --json ]] && echo true || echo false)" \
        'if $j then tostring else .[] | [.key, .value, .note, .quote, .date[0:10]] | join("\t") end' ;;
    show)
      if [[ -z "${1:-}" ]]; then authz-effective; return; fi
      authz-effective | jq -r --arg k "$1" '([.[] | select(.key == $k) | .value][0]) // "no"' ;;
    set)
      ledger-args "$@" || return 2
      local k="${POS[0]:-}" v="${POS[1]:-}"
      [[ "$k" =~ ^[a-z][a-z0-9_]{1,63}$ ]] || { echo "ledger: authz key must be lower_snake_case: $k" >&2; return 2; }
      [[ "$v" == yes || "$v" == no ]] || { echo "ledger: authz value must be yes or no: $v" >&2; return 2; }
      [[ ! "$k" =~ ^[a-z][0-9]+(_.*)?$ ]] || { echo "ledger: authz key must not look like a ref: $k" >&2; return 2; }
      [[ "$v" == no || -n "${QUOTE//[[:space:]]/}" ]] || { echo "ledger: authz yes needs --quote \"<owner's words>\"" >&2; return 2; }
      ledger-with-lock "$(authz-file).lock" authz-update "$k" "$v" "$QUOTE" "$NOTE" || return 1
      ledger-render "$(ledger-read)"
      printf '%s: %s\n' "$k" "$v" ;;
    rules)
      # Print-only: the stricter native fragment (ask for no/unlisted keys, deny for admin_or_bypass, never allow). Writes nothing.
      authz-effective | bash "$(dirname "${BASH_SOURCE[0]}")/authz-rules.sh" || return $?
      {
        echo "ledger: fragment above is NOT applied anywhere; adding it to a settings.json is an owner action."
        echo "ledger: not verified: whether ask still prompts under bypassPermissions, and what ask does in an unattended -p run."
      } >&2 ;;
    *) echo "usage: ledger.sh authz list [--json] | show [<key>] | set <key> yes|no [--quote <owner words>] [--note <text>] | rules" >&2; return 2 ;;
  esac
}

# ---- context set: repoint the stored context path of a decision, Next/Done row, running job or parked item ----

# The directory context files must live in (same rule as agent-pairing/scripts/alerts-due.sh):
# CCXP_CONTEXT_DIR, else <profile dir>/ccxp-context. Prints nothing and fails when neither is known.
ledger-context-dir() {
  if [[ -n "${CCXP_CONTEXT_DIR:-}" ]]; then printf '%s' "$CCXP_CONTEXT_DIR"
  elif [[ -n "${CCXP_PROFILE_DIR:-}" ]]; then printf '%s/ccxp-context' "$CCXP_PROFILE_DIR"
  else return 1
  fi
}

# $1 path: succeed only for an absolute, plain (no . .. // components), at most 500 characters, control-free,
# credential-free path of an existing regular non-symlink file whose real directory is inside the real context dir.
# The checked string is exactly what gets stored. Exit 2 with a message otherwise.
ledger-context-check() {
  local p="${1:-}" dir real rdir n
  [[ -n "$p" && "$p" == /* ]] || { echo "ledger: context path must be an absolute path: $p" >&2; return 2; }
  [[ "$p" != *[[:cntrl:]]* ]] || { echo "ledger: context path has control characters" >&2; return 2; }
  n=$(printf '%s' "$p" | jq -Rrs 'length')
  [[ "$n" -le 500 ]] || { echo "ledger: context path is $n characters, at most 500" >&2; return 2; }
  case "$p/" in
    *//* | */./* | */../*) echo "ledger: context path must not contain ., .. or // components: $p" >&2; return 2 ;;
  esac
  ledger-secret-like "$p" && { echo "ledger: context path looks like it holds a credential; not saved" >&2; return 2; }
  [[ ! -L "$p" ]] || { echo "ledger: context path is a symlink: $p" >&2; return 2; }
  [[ -f "$p" ]] || { echo "ledger: context file does not exist: $p" >&2; return 2; }
  dir=$(ledger-context-dir) || { echo "ledger: cannot find the context dir (set CCXP_CONTEXT_DIR)" >&2; return 2; }
  real=$(cd -P "$dir" 2>/dev/null && pwd) || { echo "ledger: context dir does not exist: $dir" >&2; return 2; }
  rdir=$(cd -P "$(dirname "$p")" 2>/dev/null && pwd) || { echo "ledger: cannot resolve the directory of $p" >&2; return 2; }
  [[ "$rdir/" == "$real/"* ]] || { echo "ledger: context path must be inside $real: $p" >&2; return 2; }
}

# $1 id (d<n> | n<k> | i<k> | a<k> | r<n> | k<n>, case-insensitive), $2 abs path.
# Exit 2 usage / bad id form / bad path; exit 1 refused (unknown id, unreadable or newer-schema file, lock timeout).
# Decisions go through decisions-update (its lock file); ledger rows through ledger-update (<ledger>.lock, like every ledger write).
ledger-context-set() {
  local usage="usage: ledger.sh context set <d<n>|n<k>|r<n>|k<n>> <abs path>"
  [[ $# -eq 2 ]] || { echo "$usage" >&2; return 2; }
  local id p="$2" num
  id=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
  [[ "$id" =~ ^[dniarkDNIARK][0-9]{1,9}$ ]] || { echo "ledger: not an id (d<n>, n<k>, r<n> or k<n>): $1" >&2; return 2; }
  num=$((10#${id:1})); id="${id:0:1}$num"
  ledger-context-check "$p" || return 2
  local f bad filter
  case "${id:0:1}" in
    d)
      f=$(decisions-file)
      if [[ -s "$f" ]]; then
        jq -e 'type == "object"' "$f" >/dev/null 2>&1 \
          || { echo "ledger: $f is not valid JSON; not writing (fix or move it aside)" >&2; return 1; }
        jq -e '(.schema | numbers // 1) > 1' "$f" >/dev/null 2>&1 \
          && { echo "ledger: $f has a newer schema than this script (1); not writing" >&2; return 1; }
      fi
      bad=$(decisions-malformed)
      [[ -z "$bad" ]] || { printf '%s\n' "$bad" >&2; echo "ledger: $f has malformed entries; not writing (fix the file, then retry)" >&2; return 1; }
      [[ -n "$(decisions-status "$id")" ]] || { decisions-missing "$id"; return 1; }
      decisions-update 'if (.decisions | map(.ref) | index($r)) then .decisions |= map(if .ref == $r then .context = $c else . end)
                        else error("unknown ref") end' --arg r "$id" --arg c "$p" \
        || { echo "ledger: could not update $id" >&2; return 1; }
      ;;
    r)
      ledger-read | jq -e --argjson n "$num" '.running | map(.job) | index($n)' >/dev/null 2>&1 \
        || { echo "ledger: no running job $id" >&2; return 1; }
      filter='if (.running | map(.job) | index($n)) then .running |= map(if .job == $n then .context = $c else . end)
              else error("unknown id") end'
      ledger-update "$filter" --argjson n "$num" --arg c "$p" \
        || { echo "ledger: could not update $id" >&2; return 1; }
      ;;
    k)
      ledger-read | jq -e --arg i "$id" '.parked | map(.id) | index($i)' >/dev/null 2>&1 \
        || { echo "ledger: no parked item $id" >&2; return 1; }
      filter='if (.parked | map(.id) | index($i)) then .parked |= map(if .id == $i then .context = $c else . end)
              else error("unknown id") end'
      ledger-update "$filter" --arg i "$id" --arg c "$p" \
        || { echo "ledger: could not update $id" >&2; return 1; }
      ;;
    *)
      ledger-read | jq -e --arg i "$id" '[.next[], .done[] | select(.ref == $i)] | length > 0' >/dev/null 2>&1 \
        || { echo "ledger: no Next or Done row $id" >&2; return 1; }
      filter='if ([.next[], .done[] | select(.ref == $i)] | length) == 0 then error("unknown id")
              else (.next |= map(if .ref == $i then .context = $c else . end))
                   | (.done |= map(if .ref == $i then .context = $c else . end)) end'
      ledger-update "$filter" --arg i "$id" --arg c "$p" \
        || { echo "ledger: could not update $id" >&2; return 1; }
      ;;
  esac
  printf '%s: %s\n' "$id" "$p"
}

# ---- move: copy a thread, Next item or decision into another ledger, then close the source entry with a pointer ----
# ledger.sh move <ref> --to-ledger <path>. <ref> = n<k> (open Next item), d<n> (active decision) or a thread slug/alias.
# The target is written FIRST, by running this script against it (CCXP_LEDGER_FILE=<path>, its own counters, locks and sibling
# decisions file); the source is closed SECOND, so any failure on the target leaves the source open and unchanged.
# Closed source: Next -> Done row "moved to <path> as <ref>: <text>"; decision -> retired, reason names the new ref;
# thread -> state closed, title ends "[moved to <path>]" (its aliases keep resolving to it).
ledger-move() {
  local usage="usage: ledger.sh move <n<k>|d<n>|thread slug> --to-ledger <path>"
  local ref="" to="" self="${BASH_SOURCE[0]}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --to-ledger) [[ $# -ge 2 && -n "$2" ]] || { echo "$usage" >&2; return 2; }; to="$2"; shift 2 ;;
      *) [[ -z "$ref" ]] || { echo "$usage" >&2; return 2; }; ref="$1"; shift ;;
    esac
  done
  [[ -n "$ref" && -n "$to" ]] || { echo "$usage" >&2; return 2; }
  [[ "$to" == /* ]] || to="$(pwd)/$to"
  [[ "$to" != *[[:cntrl:]]* ]] || { echo "ledger: --to-ledger path has control characters" >&2; return 2; }
  local src; src=$(ledger-file)
  [[ "$to" != "$src" ]] || { echo "ledger: --to-ledger is this ledger: $to" >&2; return 2; }
  [[ -e "$to" && -e "$src" && "$to" -ef "$src" ]] && { echo "ledger: --to-ledger is this ledger: $to" >&2; return 2; }
  # the target ledger runs as its own profile: its own ledger, decisions and profile dir
  local -a tgt
  if ledger-isolated; then tgt=(env -u CCXP_DECISIONS_FILE "CCXP_LEDGER_FILE=$to" bash "$self")   # decisions stay profile-wide
  else tgt=(env -u CCXP_DECISIONS_FILE "CCXP_LEDGER_FILE=$to" "CCXP_PROFILE_DIR=$(dirname "$to")" bash "$self"); fi
  local low newref row
  low=$(printf '%s' "$ref" | tr 'A-Z' 'a-z')
  row=""
  if [[ "$low" =~ ^n[0-9]{1,9}$ ]]; then
    low="n$((10#${low:1}))"
    row=$(ledger-read | jq -c --arg r "$low" '.next[] | select(.ref == $r)')   # empty: an alias of a thread, or unknown
  fi
  if [[ -n "$row" ]]; then
    newref=$("${tgt[@]}" next add "$(jq -r .text <<<"$row")" --context "$(jq -r .context <<<"$row")" 2>/dev/null) \
      || { echo "ledger: could not write $to; $low stays open" >&2; return 1; }
    ledger-update '(.next | map(select(.ref == $r))) as $hit
      | .next |= map(select(.ref != $r))
      | .done = ((.done + ($hit | map({ref, text: $t, context, closed_at: $now} + sc(["repo"])))) as $d
          | [range(0; $d | length) as $i | $d[$i] | select(. as $x | ([$d[$i + 1:][] | select((.repo // "") == ($x.repo // ""))] | length) < 20)])
      | .threads |= map(if .question_ref == $r then .question = "" | .question_ref = "" | .question_at = ""
                          | .state = (if .state == "waiting-on-you" then "open" else .state end) else . end)' \
      --arg r "$low" --arg t "$(ledger-text "moved to $to as $newref: $(jq -r .text <<<"$row")")" \
      || { echo "ledger: copied to $to as $newref but could not close $low here" >&2; return 1; }
  elif [[ "$low" =~ ^d[0-9]{1,9}$ ]]; then
    low=$(decisions-id "$low") || return 2
    [[ "$(decisions-status "$low")" == active ]] || { echo "ledger: $low is not an active decision" >&2; return 1; }
    local tdec; if ledger-isolated; then tdec="$(decisions-file)"; else tdec="$(dirname "$to")/ccxp-decisions.json"; fi
    if [[ "$tdec" == "$(decisions-file)" || ( -e "$tdec" && "$tdec" -ef "$(decisions-file)" ) ]]; then
      echo "ledger: the target ledger shares this decisions file ($tdec); not moving $low" >&2; return 2
    fi
    row=$(decisions-read | jq -c --arg r "$low" '.decisions[] | select(.ref == $r)')
    local -a dargs=(decision add "$(jq -r .text <<<"$row")" --scope "$(jq -r .scope <<<"$row")")
    [[ "$(jq -r .quote <<<"$row")" == "" ]] || dargs+=(--quote "$(jq -r .quote <<<"$row")")
    [[ "$(jq -r .context <<<"$row")" == "" ]] || dargs+=(--context "$(jq -r .context <<<"$row")")
    [[ "$(jq -r .source <<<"$row")" == "" ]] || dargs+=(--source "$(jq -r .source <<<"$row")")
    [[ "$(jq -r .enforced_by <<<"$row")" == "" ]] || dargs+=(--enforced-by "$(jq -r .enforced_by <<<"$row")")
    newref=$("${tgt[@]}" "${dargs[@]}" 2>/dev/null | tail -1) && [[ "$newref" =~ ^d[0-9]+$ ]] \
      || { echo "ledger: could not write the decision to $to; $low stays active" >&2; return 1; }
    ledger decision retire "$low" "moved to $to as $newref" >/dev/null \
      || { echo "ledger: copied to $to as $newref but could not retire $low here" >&2; return 1; }
  else
    local th; th=$(thread-resolve "$ref") || { echo "ledger: unknown ref or thread: $ref" >&2; return 1; }
    row=$(ledger-read | jq -c --arg s "$th" '.threads[] | select(.slug == $s)')
    local -a targs=(thread add "$th" --title "$(jq -r .title <<<"$row")" --state "$(jq -r .state <<<"$row")")
    [[ "$(jq -r .question <<<"$row")" == "" ]] || targs+=(--question "$(jq -r .question <<<"$row")")
    [[ "$(jq -r .briefing <<<"$row")" == "" ]] || targs+=(--context "$(jq -r .briefing <<<"$row")")
    "${tgt[@]}" "${targs[@]}" >/dev/null 2>&1 \
      || { echo "ledger: could not write thread $th to $to (already there?); it stays open here" >&2; return 1; }
    local k v
    for k in task pr; do
      while IFS= read -r v; do
        [[ -z "$v" ]] || "${tgt[@]}" thread link "$th" "$k" "$v" >/dev/null 2>&1 \
          || echo "ledger: warning: could not copy $k link $v of thread $th" >&2
      done < <(jq -r --arg k "$k" '.links[($k + "s")][]?' <<<"$row")
    done
    newref="$th"
    ledger-update '.threads |= map(if .slug == $s then .state = "closed" | .question = "" | .question_ref = "" | .question_at = ""
        | .title = (.title + " [moved to " + $to + "]") | .updated_at = $now else . end)' --arg s "$th" --arg to "$to" \
      || { echo "ledger: copied to $to but could not close thread $th here" >&2; return 1; }
  fi
  printf '%s -> %s: %s\n' "$ref" "$to" "$newref"
}

# ---- lint-profile: warn about entries whose repo belongs to the other Claude profile (T20261207-874095) ----
# ledger.sh lint-profile: one line per mismatch, "<ref>: scope repo:<name> belongs to profile <dir> (this one: <dir>); repair: ledger.sh move ...".
# Checked: active decisions with `--scope repo:<name>`. Running, Next and Parked rows and threads record no repo, so there is
# nothing to compare for them yet. The repo -> profile mapping is _session/repo-profile.sh (shared resolver); an entry with no
# repo scope, or whose repo does not resolve to a profile, is skipped silently. Warn only: always exits 0.
ledger-lint-profile() {
  local resolver; resolver="$(dirname "${BASH_SOURCE[0]}")/../../_session/repo-profile.sh"
  [[ -r "$resolver" && -n "${CCXP_PROFILE_DIR:-}" ]] || return 0
  local me; me=$(cd -P "$CCXP_PROFILE_DIR" 2>/dev/null && pwd) || me="${CCXP_PROFILE_DIR%/}"
  local ref scope repo owner rown
  while IFS=$'\t' read -r ref scope; do
    repo="${scope#repo:}"
    owner=$(bash "$resolver" "$repo" 2>/dev/null) || continue
    [[ -n "$owner" ]] || continue
    rown=$(cd -P "$owner" 2>/dev/null && pwd) || continue   # a profile dir that does not exist cannot be told apart: skip
    [[ "$rown" != "$me" ]] || continue
    printf '%s: scope repo:%s belongs to profile %s (this one: %s); repair: ledger.sh move %s --to-ledger %s/ccxp-ledger.json\n' \
      "$ref" "$repo" "$rown" "$me" "$ref" "$rown"
  done < <(decisions-read | jq -r '.decisions[] | select(.status == "active" and (.scope | startswith("repo:"))) | [.ref, .scope] | @tsv')
  return 0
}

# This caller's slot name when isolation is on and its ledger is a slot ledger (<sessions>/<slot>/ledger.json); empty otherwise (legacy,
# unresolved, or a CCXP_LEDGER_FILE outside the sessions dir). Detached jobs are named <slot>.j<job>-<slug> only when this is non-empty.
ledger-job-slot() {
  local lf d s
  ledger-isolated || return 0
  lf=$(ledger-file); d=$(ledger-sessions-dir)
  [[ "$(dirname "$(dirname "$lf")")" == "${d%/}" ]] || return 0
  s=$(basename "$(dirname "$lf")")
  [[ -n "$s" && "$s" != .* ]] || return 0
  printf '%s' "$s"
}

# Alive job numbers from `claude agents --json --all` (agent view is a research preview, so every failure just returns 1).
# Test/override hook: CCXP_AGENTS_JSON_FILE. Prints one number per line (jobs with state working|blocked). Legacy: names j<N>-.
# Isolation on: only names carrying this slot's label (<slot>.j<N>-); plain j<N>- names count for the migrated slot only
# (agent-pairing/scripts/job-names.jq), so two sessions' jobs with the same number never mix.
ledger-native-alive() {
  local json="" t="${CCXP_AGENTS_TIMEOUT:-5}" slot lib
  slot=$(ledger-job-slot)
  lib="$(dirname "${BASH_SOURCE[0]}")/../../agent-pairing/scripts"
  [[ -r "$lib/job-names.jq" ]] || return 1
  [[ "$t" =~ ^[0-9]{1,3}$ ]] || t=5
  if [[ -n "${CCXP_AGENTS_JSON_FILE:-}" ]]; then
    json=$(cat "$CCXP_AGENTS_JSON_FILE" 2>/dev/null) || return 1
  elif command -v claude >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then json=$(timeout "$t" claude agents --json --all 2>/dev/null </dev/null) || return 1
    elif command -v gtimeout >/dev/null 2>&1; then json=$(gtimeout "$t" claude agents --json --all 2>/dev/null </dev/null) || return 1
    elif command -v perl >/dev/null 2>&1; then json=$(perl -e 'alarm shift; exec @ARGV' "$t" claude agents --json --all 2>/dev/null </dev/null) || return 1
    else return 1; fi
  else return 1; fi
  jq -L "$lib" -r --arg slot "$slot" 'include "job-names";
    if type == "array" then [.[] | select(.state == "working" or .state == "blocked") | jobnum($slot)] | .[] else error("not an array") end' <<<"$json" 2>/dev/null
  [[ ${PIPESTATUS[0]} -eq 0 ]] || return 1
}

# --- scope-migrate and scope (T20261211-777743) -----------------------------------------------------------------------
# Backfill `repo` on rows that have none. The write edits the raw file in place: it adds `repo` (and sets "schema":5) and
# nothing else; every other byte-level field, row and order stays as it was. A backup `<ledger>.bak-<UTC>-<pid>` is made first.

# Registry (`/repo scan`): lines `<path><TAB><label>`; label is the owner/name slug, else the name (what `session.sh` stores as repo).
ledger-scope-registry() {
  local f="${CCXP_REPOS_FILE:-${CCXP_PROFILE_DIR:-${CLAUDE_CONFIG_DIR:-}}/ccxp-repos.json}"
  [[ -s "$f" ]] || return 0
  jq -r '(.repos // [])[] | select(type == "object" and (.path | type) == "string")
    | [(.path | rtrimstr("/")), (if (.slug | strings // "") != "" then .slug else (.name | strings // "") end)]
    | select(.[1] != "") | @tsv' "$f" 2>/dev/null || true
}

# $1 = context file path, $2 = registry lines. Prints `<repo><TAB><how>` when the row can be attributed, else `<TAB><why not>` (always rc 0).
ledger-scope-infer() {
  local ctx="$1" reg="$2" line p path label best="" bl=0 base id hits="" n
  local why="no file:// line in a registered repo, and no task id in the file name"
  if [[ -n "$ctx" && -r "$ctx" ]]; then
    line=$(grep -m1 -o 'file://[^][ )<>"]*' "$ctx" 2>/dev/null | head -1) || line=""
    if [[ -n "$line" ]]; then
      p="${line#file://}"; p=$(printf '%b' "${p//%/\\x}")
      while IFS=$'\t' read -r path label; do
        [[ -n "$path" ]] || continue
        if [[ ( "$p" == "$path" || "$p" == "$path/"* ) && ${#path} -gt $bl ]]; then best="$label"; bl=${#path}; fi
      done <<<"$reg"
      if [[ -n "$best" ]]; then printf '%s\tcontext file:// line\n' "$best"; return 0; fi
    fi
  fi
  base="${ctx##*/}"
  if [[ "$base" =~ (^|[-_])[tT]([0-9]{8}-[0-9]{6}|[0-9]{5,7})([-_.]|$) ]]; then
    id="${BASH_REMATCH[2]}"
    while IFS=$'\t' read -r path label; do
      [[ -n "$path" ]] || continue
      if compgen -G "$path/dev/TODO/*[Tt]${id}[-.]*" >/dev/null 2>&1 || compgen -G "$path/dev/JOURNAL/*[Tt]${id}[-.]*" >/dev/null 2>&1; then
        case $'\n'"$hits"$'\n' in *$'\n'"$label"$'\n'*) ;; *) hits+="$label"$'\n' ;; esac
      fi
    done <<<"$reg"
    n=$(printf '%s' "$hits" | grep -c . || true)
    if [[ "$n" == 1 ]]; then printf '%s\ttask t%s in dev/TODO or dev/JOURNAL\n' "${hits%$'\n'}" "$id"; return 0; fi
    if [[ "$n" -gt 1 ]]; then why="task t$id exists in several repos"; else why="task t$id is in no registered repo"; fi
  fi
  printf '\t%s\n' "$why"
}

# $1 = JSON array [{kind, id, repo}], $2 = force (true: overwrite a set repo). Caller holds the lock and has made the backup.
# kind: running (job), next (ref), done (ref), parked (id), threads (slug). Writes only when something would change.
ledger-scope-apply-raw() {
  local f tmp; f=$(ledger-file)
  tmp=$(mktemp "$f.XXXXXX") || return 1
  if jq -c --argjson a "$1" --argjson force "$2" '
      def put($k; $kind; $idf):
        if (has($k) and (.[$k] | type) == "array") then
          .[$k] |= map(. as $r | if ($r | type) == "object" then
              ([$a[] | select(.kind == $kind and .id == ($r[$idf] | tostring))] | first // null) as $m
              | if $m != null and ($force or (($r.repo | strings // "") == "")) then $r + {repo: $m.repo} else $r end
            else $r end)
        else . end;
      . as $orig
      | put("running"; "running"; "job") | put("next"; "next"; "ref") | put("inputs"; "next"; "ref") | put("actions"; "next"; "ref")
      | put("done"; "done"; "ref") | put("parked"; "parked"; "id") | put("threads"; "threads"; "slug")
      | if . == $orig then . else .schema = 5 end' "$f" > "$tmp" 2>/dev/null && [[ -s "$tmp" ]]; then
    if cmp -s "$tmp" "$f"; then unlink "$tmp" 2>/dev/null; return 0; fi
    chmod 600 "$tmp" 2>/dev/null
    mv "$tmp" "$f"
  else
    unlink "$tmp" 2>/dev/null; return 1
  fi
}

ledger-scope-guard() {
  local f; f=$(ledger-file)
  [[ -s "$f" ]] || { echo "ledger: no ledger at $f; nothing to do" >&2; return 1; }
  jq -e 'type == "object"' "$f" >/dev/null 2>&1 || { echo "ledger: $f is not a JSON object; not touching it" >&2; return 1; }
  if jq -e '(.schema | numbers // 0) > 5' "$f" >/dev/null 2>&1; then
    echo "ledger: $f has a newer schema than this script (5); not writing" >&2; return 1
  fi
}

# $1 = apply (true|false). Run under the ledger lock when applying.
ledger-scope-migrate-run() {
  local apply="$1" f reg rows kind id ctx got repo how asg='[]' disp bak="" n=0 un=0 line
  local -a ok=() bad=()
  ledger-scope-guard || return 1
  f=$(ledger-file)
  reg=$(ledger-scope-registry)
  rows=$(ledger-read | jq -r '
    (.running[] | select((.repo // "") == "") | ["running", (.job | tostring), .context]),
    (.next[] | select((.repo // "") == "") | ["next", .ref, .context]),
    (.done[] | select((.repo // "") == "") | ["done", .ref, .context]),
    (.parked[] | select((.repo // "") == "") | ["parked", .id, .context]),
    (.threads[] | select((.repo // "") == "") | ["threads", .slug, .briefing]) | @tsv')
  while IFS=$'\t' read -r kind id ctx; do
    [[ -n "$kind" ]] || continue
    disp="$kind $id"; [[ "$kind" == running ]] && disp="running r$id"
    got=$(ledger-scope-infer "${ctx:-}" "$reg"); repo="${got%%$'\t'*}"; how="${got#*$'\t'}"
    if [[ -n "$repo" ]]; then
      asg=$(jq -c --arg k "$kind" --arg i "$id" --arg r "$repo" '. + [{kind: $k, id: $i, repo: $r}]' <<<"$asg")
      ok+=("  $disp -> $repo ($how)"); n=$((n + 1))
    else
      bad+=("  $disp: $how"); un=$((un + 1))
    fi
  done <<<"$rows"
  if [[ "$apply" == true && $n -gt 0 ]]; then
    bak="$f.bak-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    cp -p "$f" "$bak" 2>/dev/null || { echo "ledger: cannot back up $f; not migrating" >&2; return 1; }
    ledger-scope-apply-raw "$asg" false || { echo "ledger: scope-migrate write failed; the ledger is unchanged, backup at $bak" >&2; return 1; }
  fi
  if [[ "$apply" == true ]]; then
    if [[ $n -gt 0 ]]; then echo "scope-migrate: set repo on $n row(s); backup $bak (rollback: cp -p it over $f)"
    else echo "scope-migrate: nothing to change (no backup written)"; fi
  else
    echo "scope-migrate (dry run, nothing written): would set repo on $n row(s); run with --apply to write"
  fi
  for line in ${ok[@]+"${ok[@]}"}; do printf '%s\n' "$line"; done
  if [[ $un -gt 0 ]]; then
    echo "unattributed: $un row(s) left unchanged; assign one with: ledger.sh scope <ref> <repo>"
    for line in "${bad[@]}"; do printf '%s\n' "$line"; done
  fi
  [[ -n "$reg" ]] || echo "note: no repo registry found (run /repo scan); only rows of the same repo name in dev/ can not be matched" >&2
  return 0
}

# ledger.sh scope-migrate [--dry-run|--apply]: dry run by default.
ledger-scope-migrate() {
  local apply=false a
  for a in "$@"; do
    case "$a" in
      --apply) apply=true ;;
      --dry-run) apply=false ;;
      *) echo "usage: ledger.sh scope-migrate [--dry-run|--apply]" >&2; return 2 ;;
    esac
  done
  if [[ "$apply" == true ]]; then ledger-with-lock "$(ledger-file).lock" ledger-scope-migrate-run true
  else ledger-scope-migrate-run false; fi
}

ledger-scope-set-locked() {
  local ref="$1" repo="$2" kind id r
  r=$(printf '%s' "$ref" | tr 'A-Z' 'a-z')
  ledger-scope-guard || return 1
  if [[ "$r" =~ ^r0*([0-9]+)$ ]]; then kind=running; id="${BASH_REMATCH[1]}"
    ledger-read | jq -e --argjson j "$id" '.running | any(.job == $j)' >/dev/null || { echo "ledger: no running job $ref" >&2; return 1; }
  elif [[ "$r" =~ ^n[0-9]+$ ]]; then id="$r"
    if ledger-read | jq -e --arg i "$id" '.next | any(.ref == $i)' >/dev/null; then kind=next
    elif ledger-read | jq -e --arg i "$id" '.done | any(.ref == $i)' >/dev/null; then kind="done"
    else echo "ledger: no such item: $ref" >&2; return 1; fi
  elif [[ "$r" =~ ^k[0-9]+$ ]]; then kind=parked; id="$r"
    ledger-read | jq -e --arg i "$id" '.parked | any(.id == $i)' >/dev/null || { echo "ledger: no parked item $ref" >&2; return 1; }
  else kind=threads; id="$ref"
    ledger-read | jq -e --arg i "$id" '.threads | any(.slug == $i)' >/dev/null || { echo "ledger: no such ref or thread: $ref" >&2; return 1; }
  fi
  ledger-migrate-backup "$(ledger-file)" 5 || return 1
  # a forced overwrite of a repo that is already set always gets its own backup (the schema 5 rule above makes none)
  if ledger-read | jq -e --arg k "$kind" --arg i "$id" '(if $k == "running" then .running[] | select((.job | tostring) == $i) elif $k == "threads" then .threads[] | select(.slug == $i)
      elif $k == "parked" then .parked[] | select(.id == $i) elif $k == "done" then .done[] | select(.ref == $i) else .next[] | select(.ref == $i) end) | (.repo // "") != ""' >/dev/null 2>&1; then
    cp -p "$(ledger-file)" "$(ledger-file).bak-$(date -u +%Y%m%dT%H%M%SZ)-$$" 2>/dev/null || { echo "ledger: cannot back up; not overwriting" >&2; return 1; }
  fi
  ledger-scope-apply-raw "$(jq -cn --arg k "$kind" --arg i "$id" --arg r "$repo" '[{kind: $k, id: $i, repo: $r}]')" true || return 1
  echo "scope: $ref -> $repo"
}

# ledger.sh scope <ref> <repo>: set the repo of one row by hand (running r<n>, Next or done n<k>, parked k<n>, or a thread slug).
ledger-scope-set() {
  [[ $# -eq 2 && -n "$1" ]] || { echo "usage: ledger.sh scope <ref> <repo>" >&2; return 2; }
  [[ "$2" =~ ^[A-Za-z0-9._/-]{1,80}$ ]] || { echo "ledger: repo must be letters, digits, . _ - / (at most 80): $2" >&2; return 2; }
  ledger-with-lock "$(ledger-file).lock" ledger-scope-set-locked "$1" "$2"
}

# ---- Isolation views: file, sessions, show <label>:<ref> (T20261212-150481; design section 3 and Q9) ----
# ledger.sh file [--md]: the absolute path of this session's ledger.json (or ledger.md with --md).
ledger-file-cmd() {
  case "${1:-}" in
    "") ledger-file ;;
    --md) ledger-md-file ;;
    *) echo "usage: ledger.sh file [--md]" >&2; return 2 ;;
  esac
  printf '\n'
}

# <label>: a slot folder name (what session.sh makes of a label): safe characters, not hidden.
ledger-slot-label() { [[ "${1:-}" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*$ ]]; }

# $1 slot label -> prints that slot's normalized ledger view (JSON; {} when it has none). Read-only: the slot is only read.
ledger-slot-view() {
  local d f; d=$(ledger-sessions-dir); f="$d/$1/ledger.json"
  [[ -n "$d" && -f "$f" ]] || { printf '{}'; return 0; }
  env CCXP_LEDGER_FILE="$f" bash "${BASH_SOURCE[0]}" show 2>/dev/null || printf '{}'
}

# ledger.sh sessions [--rows]: one TSV line per slot (label, live|idle, running=N, next=N); --rows lists the running and Next
# rows of every slot qualified as <label>:<ref>. Read-only; the HUD never shows other sessions, this is the explicit peek.
ledger-sessions() {
  local rows=false d dir label live v script
  case "${1:-}" in "") ;; --rows) rows=true ;; *) echo "usage: ledger.sh sessions [--rows]" >&2; return 2 ;; esac
  dir=$(ledger-sessions-dir); [[ -n "$dir" && -d "$dir" ]] || return 0
  script="$(dirname "${BASH_SOURCE[0]}")/../../_session/session.sh"
  live=$(bash "$script" list --json 2>/dev/null | jq -r '[.[] | (.slot // .label) | strings] | join("\n")' 2>/dev/null) || live=""
  for d in "$dir"/*/; do
    [[ -d "$d" ]] || continue
    label=$(basename "$d"); ledger-slot-label "$label" || continue
    v=$(ledger-slot-view "$label")
    if [[ "$rows" == true ]]; then
      jq -r --arg l "$label" '((.running // [])[] | "\($l):r\(.job)\trunning\t\(.title)"), ((.next // [])[] | "\($l):\(.ref)\tnext\t\(.text)")' <<<"$v" 2>/dev/null || true
    else
      jq -r --arg l "$label" --arg s "$(grep -qxF -- "$label" <<<"$live" && echo live || echo idle)" \
        '[$l, $s, "running=\((.running // []) | length)", "next=\((.next // []) | length)"] | @tsv' <<<"$v" 2>/dev/null || true
    fi
  done
}

# ledger.sh show <label>:<ref>: read another slot's row (r<job> running, n<k> Next or done, k<n> parked, s<n> or a thread slug).
# Strictly read-only; writes to another slot go only through `move --to-ledger`. Decisions (d<n>) are profile-wide: use `decision show`.
ledger-show-remote() {
  local label="${1%%:*}" ref="${1#*:}" v out
  ledger-slot-label "$label" || { echo "ledger: bad slot label in $1" >&2; return 2; }
  [[ "$ref" =~ ^[a-z][0-9]{1,9}$ || "$ref" =~ ^[a-z0-9][a-z0-9-]{0,63}$ ]] || { echo "ledger: bad ref in $1" >&2; return 2; }
  ledger-isolated && [[ -f "$(ledger-sessions-dir)/$label/ledger.json" ]] || { echo "ledger: no ledger for session $label" >&2; return 1; }
  v=$(ledger-slot-view "$label")
  out=$(jq -c --arg l "$label" --arg r "$ref" '
    (if ($r | test("^r[0-9]+$")) then ((.running // [])[] | select(.job == ($r[1:] | tonumber)) | {kind: "running"} + .)
     elif ($r | test("^n[0-9]+$")) then (((.next // []) | map(select(.ref == $r) | {kind: "next"} + .)[]), ((.done // []) | map(select(.ref == $r) | {kind: "done"} + .)[]))
     elif ($r | test("^k[0-9]+$")) then ((.parked // [])[] | select(.id == $r) | {kind: "parked"} + .)
     else ((.threads // [])[] | select(.slug == $r or .slug == ((.aliases // {})[$r] // "")) | {kind: "thread"} + .) end)
    | . + {ref: ($l + ":" + $r)}' <<<"$v" 2>/dev/null | head -n 1)
  if [[ -z "$out" ]]; then
    # a thread alias (s<n>, r<n> of a thread) lives in .aliases of the slot
    out=$(jq -c --arg l "$label" --arg r "$ref" '(.aliases // {})[$r] as $s | select($s != null) | (.threads // [])[] | select(.slug == $s) | {ref: ($l + ":" + $r), kind: "thread"} + .' <<<"$v" 2>/dev/null | head -n 1)
  fi
  [[ -n "$out" ]] || { echo "ledger: $1 not found" >&2; return 1; }
  printf '%s\n' "$out"
}

# Old plugin copy next to an isolated profile (T20261212-295227): the migration renamed <profile>/ccxp-ledger.json away, so a file
# there again means an old copy is writing a fresh legacy ledger that no slot will ever read. Warn on stderr; never fails.
ledger-stray-warn() {
  [[ -z "${CCXP_LEDGER_FILE:-}" && -n "${CCXP_PROFILE_DIR:-}" ]] && ledger-isolated && [[ -e "${CCXP_PROFILE_DIR%/}/ccxp-ledger.json" ]] || return 0
  echo "ledger: warning: ${CCXP_PROFILE_DIR%/}/ccxp-ledger.json exists although per-session isolation is on; an old plugin copy is still writing the legacy ledger. Update or stop it, then move its rows with 'ledger.sh move' and trash the file (rollback: session.sh migrate-isolation --rollback)." >&2
  return 0
}

# ---- Acceptance checks per job (T20261223-204860) ----
# ledger.sh checks bind <n> (<abs-file>|--stdin) [--why <text>] | checks show <n> | checks read <n>: the hash of the dispatcher's
# checks file, kept beside this ledger (<ledger>.checks/<n>.json), so it outlives `finish`. acceptance.py has the format, runs
# the checks and keeps the hidden ones out of what a job sees.
ledger-checks() {
  local sub="${1:-}"
  case "$sub" in
    bind | show | read | lane | card) shift; python3 "$(dirname "${BASH_SOURCE[0]}")/../../agent-pairing/scripts/acceptance.py" "$sub" --ledger "$(ledger-file)" "$@" ;;
    score) shift; local d; d="$(dirname "${BASH_SOURCE[0]}")/../../agent-pairing/scripts"
      python3 "$d/acceptance.py" score --ledger "$(ledger-file)" "$@" || return $?
      [[ ! -f "$d/job-route.py" ]] || python3 "$d/job-route.py" summary || true
      [[ ! -f "$d/local-job.py" ]] || python3 "$d/local-job.py" measured || true ;;
    *) echo "usage: ledger.sh checks bind <n> (<abs-file> | --stdin) [--why <text>] | checks show <n> | checks read <n> (the dispatcher) | checks score" >&2; return 2 ;;
  esac
}

# In AMBER and RED a job bound for a Claude model is asked whether the local lane can take it or a part of it first
# (T20261223-204860). Only where the lane is configured (its config file, or a job ran there); CCXP_LOCAL_REMIND=0 is off.
ledger-local-remind() { # <job>
  [[ -z "$NOLOCAL" && "${CCXP_LOCAL_REMIND:-1}" != 0 ]] || return 0
  local here profile mode
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  profile=$(. "$here/../../_session/profile-dir.sh" && ccxp_profile_dir 2>/dev/null) || return 0
  [[ -f "${CCXP_LOCAL_CONFIG:-$profile/ccxp-local.json}" || -d "${CCXP_LOCAL_DIR:-$profile/state/ccxp-local}/jobs" ]] || return 0
  mode=$(bash "$here/../../agent-pairing/scripts/usage-mode.sh" --no-write 2>/dev/null) || return 0
  [[ "$mode" == AMBER || "$mode" == RED ]] || return 0
  echo "ledger: note: $mode: can the local lane do r$1 or a part of it? Run that there first (agent-pairing/local-lane.md), or say why not with --no-local \"<why>\"" >&2
}

# Which lane a dispatch belongs to is decided by job-route.py's table (T20261226-712038): in AMBER and RED it refuses (4) a job
# without a class, a local-class job with no local try, a script-class job, and a reading class with no local step and no
# --no-local (T20261227-136118). Where its switch is off (10) or it cannot run, the reminder above stays.
ledger-route() { # <job> [--queued]
  local here profile gate rc=0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  gate="$here/../../agent-pairing/scripts/job-route.py"
  [[ -f "$gate" ]] || { ledger-local-remind "$1"; return 0; }
  profile=$(. "$here/../../_session/profile-dir.sh" && ccxp_profile_dir 2>/dev/null) || return 0
  [[ -f "${CCXP_LOCAL_CONFIG:-$profile/ccxp-local.json}" || -d "${CCXP_LOCAL_DIR:-$profile/state/ccxp-local}/jobs" || -n "$CLASS" ]] || return 0
  python3 "$gate" gate --ledger "$(ledger-file)" "$1" --class "$CLASS" ${NOLOCAL:+--no-local} ${2:-} || rc=$?
  case "$rc" in
    0) return 0 ;;
    3) return 2 ;;
    4) return 4 ;;
    *) ledger-local-remind "$1"; return 0 ;;
  esac
}

# A queued job counts as a Claude job once it starts (queue pop, or its own start line), not when it is queued.
ledger-route-started() { # <job>
  local gate; gate="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../agent-pairing/scripts/job-route.py"
  [[ -f "$gate" ]] || return 0
  python3 "$gate" started --ledger "$(ledger-file)" "$1" >/dev/null 2>&1 || true
}

# A job's own start line (a context, no dispatch fields) prints the standing part of its brief: long output, file search
# and pictures go to a script or the local model first (first-pass.py, T20261226-121247). Nothing where that is off.
ledger-first-pass() {
  local script
  script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../agent-pairing/scripts/first-pass.py"
  [[ -f "$script" ]] || return 0
  python3 "$script" brief 2>/dev/null || true
}

# RED with the reading list on: a queued job gets its list from the local lane while it waits (T20261224-145829).
ledger-scout-remind() { # <job>
  local script; script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../agent-pairing/scripts"
  [[ "$(bash "$script/usage-mode.sh" --no-write 2>/dev/null)" == RED ]] || return 0
  local said
  said=$(python3 "$script/scout.py" on 2>/dev/null) || { grep -F 'TELL THE OWNER' <<<"$said" >&2 || true; return 0; }
  echo "ledger: note: RED: reading list for q$1 while it waits: echo \"<goal>\" | python3 <plugin-dir>/agent-pairing/scripts/scout.py run --queued $1 --dir <folder>, in the background" >&2
}

# A dispatch (start or queue add with the job's prompt) of a job with no bound checks says so, on stderr only.
ledger-checks-remind() { # <job>
  if [[ -e "$(ledger-file).checks/$1.json" && -n "$AGT" ]]; then ledger-checks lane "$1" "$AGT" || true; fi   # for the scorecard
  [[ -z "$NOCHECKS" && ! -e "$(ledger-file).checks/$1.json" ]] || return 0
  echo "ledger: note: r$1 has no acceptance checks; bind them (ledger.sh checks bind $1 <file>) or say why with --no-checks \"<why>\"" >&2
}

# ---- Queued jobs (T20261220-268959): jobs the throttle gate refused, held with their prompt until a slot frees ----
# A queued row lives in `.queued`, never in `.running`, so the one running-now definition (ledger-running.sh) never sees it: not
# counted by the gate, the HUD WORKING count or reconcile. Rows survive a restart (they are in the ledger file; the prompt is a file).
# ledger.sh queue add <n> <title> --context <abs> --agent <type/model> [--flags a,b] [--task T<id>|--no-task <why>] (--prompt-stdin | --prompt-file <abs>)
ledger-queue-add() {
  ledger-args "$@" || return 2
  ledger-int "${POS[0]:-}" || return 2
  [[ "$HAVE_TASK" == true && "$HAVE_NOTASK" == true ]] && { echo "ledger: --task and --no-task are exclusive" >&2; return 2; }
  local n title; n=$((10#${POS[0]}))
  title=$(printf '%s' "${POS[1]:-}" | tr -d '\000-\037\177' | cut -c1-120)
  [[ -n "$title" ]] || { echo "ledger: queue add needs a title" >&2; return 2; }
  [[ "$PSTDIN" == true || "$HAVE_PF" == true ]] \
    || { echo "ledger: queue add needs the job prompt (--prompt-stdin or --prompt-file <abs path>): a queued job is dispatched from it" >&2; return 2; }
  [[ "$HAVE_AGT" == true && -n "$AGT" ]] || { echo "ledger: queue add needs --agent <type>/<model> (a queued job is dispatched from the row)" >&2; return 2; }
  if [[ "$HAVE_PF" == true && "$PSTDIN" != true ]]; then
    [[ -f "$PF" && -r "$PF" ]] || { echo "ledger: --prompt-file is not a readable file: $PF" >&2; return 2; }
    ledger-secret-like "$(head -c 200000 "$PF")" && { echo "ledger: prompt looks like it holds a credential; not queued" >&2; return 2; }
  fi
  [[ -n "$CTX" ]] || echo "ledger: warning: queue add without --context (every item needs a context file)" >&2
  if ledger-read | jq -e --argjson n "$n" "$LEDGER_JQ_RUNNING"'.running | any(.job == $n and started)' >/dev/null 2>&1; then
    echo "ledger: r$n is running, not queued" >&2; return 1
  fi
  ledger-route "$n" --queued || return $?
  if [[ -n "$CHECKS" ]]; then ledger-checks bind "$n" "$CHECKS" >/dev/null || return 2; fi
  if [[ "$PSTDIN" == true ]]; then PF=$(ledger-save-prompt "$n") || return 2; HAVE_PF=true; fi
  ledger-update "$LEDGER_JQ_RUNNING"'if (.running | any(.job == $n and started)) then error("running") else
      ((.queued // []) | map(select(.job == $n)) | .[0]) as $old
      | ({job: $n, title: $t, context: $c, prompt: $p, agent: $a, flags: $f, task: $tk, no_task: $nt,
          queued_at: ($old.queued_at // $hm), queued_on: ($old.queued_on // $day)} + $sc
         + (if $nc != "" then {no_checks: $nc} elif ($old.no_checks // "") != "" then {no_checks: $old.no_checks} else {} end)) as $row
      | .queued = (if $old then (.queued | map(if .job == $n then $row else . end)) else ((.queued // []) + [$row]) end)
      | .running |= map(select(((.job == $n) and reserved) | not))
      | .lifetime_jobs = ([.lifetime_jobs, $n] | max) end' \
    --argjson n "$n" --arg t "$title" --arg c "$CTX" --arg p "$PF" --arg a "$AGT" --arg f "$FLG" --arg tk "$TASK" --arg nt "$NOTASK" --arg nc "$NOCHECKS" \
    --arg hm "$(date +%H:%M)" --arg day "$(date +%F)" --argjson sc "$(ledger-scope-stamp)" || return 1
  ledger-checks-remind "$n"
  ledger-scout-remind "$n"
  printf 'q%s\n' "$n"
}

# ledger.sh queue list [--json]: the queued rows, oldest first. TSV: job title queued_at agent flags context prompt ("-" = empty).
ledger-queue-list() {
  local json=false a
  for a in "$@"; do case "$a" in --json) json=true ;; *) echo "usage: ledger.sh queue list [--json]" >&2; return 2 ;; esac; done
  if [[ "$json" == true ]]; then ledger-view | jq -c '.queued // []'
  else ledger-view | jq -r 'def d: if . == "" then "-" else . end; (.queued // [])[] | [.job, .title, (.queued_at | d), (.agent | d), (.flags | d), (.context | d), (.prompt | d)] | @tsv'; fi
}

# ledger.sh queue pop: take the OLDEST queued row and start it (a started `.running` row, so a dispatcher that dies before the Agent
# call leaves a row reconcile finds, never a lost job); prints it as one JSON line (job title context prompt agent flags task no_task).
# Exit 3 and nothing on stdout when the queue is empty. The caller dispatches it with the saved prompt and the description `#<job> <title>`.
ledger-queue-pop-locked() {
  local row n pf sha=""
  # the oldest row whose number is not already a started row (a stale duplicate is never popped over a running job)
  row=$(ledger-view | jq -c "$LEDGER_JQ_RUNNING"'(.running | map(select(started) | .job)) as $run | ((.queued // []) | map(select(.job as $j | ($run | index($j)) == null)) | .[0]) // empty') || return 1
  [[ -n "$row" ]] || { echo "ledger: the queue is empty" >&2; return 3; }
  n=$(jq -r '.job' <<<"$row"); pf=$(jq -r '.prompt' <<<"$row")
  [[ -n "$pf" && -f "$pf" && -r "$pf" ]] || { echo "ledger: the saved prompt of queued r$n is missing ($pf); nothing popped. Re-add it (queue add $n ...) or queue drop $n" >&2; return 4; }
  sha=$(ledger-sha "$pf")
  ledger-log-start "$n"
  ledger-update-locked '.queued = ((.queued // []) | map(select(.job != $r.job)))
    | .running = ([.running[] | select(.job != $r.job)]
        + [{job: $r.job, title: $r.title, context: $r.context, prompt: $r.prompt, sha: $sha, started_on: $day, agent: $r.agent, flags: $r.flags,
            task: $r.task, no_task: $r.no_task, thread: "", resumed: ($r.resumed // 0), started_at: $hm}
           + ($r | {repo, session, session_label, no_checks} | with_entries(select(.value != null and .value != "")))] | sort_by(.job))
    | .lifetime_jobs = ([.lifetime_jobs, $r.job] | max)' \
    --argjson r "$row" --arg sha "$sha" --arg hm "$(date +%H:%M)" --arg day "$(date +%F)" || return 1
  ledger-route-started "$n"
  jq -c '{job, title, context, prompt, agent, flags, task, no_task}' <<<"$row"
}
ledger-queue-pop() { ledger-with-lock "$(ledger-file).lock" ledger-queue-pop-locked; }

# ledger.sh queue drop <n>: remove a queued row and its saved prompt (only the copy `queue add --prompt-stdin` made). Exit 1 when not queued.
ledger-queue-drop-locked() {
  local n="$1" pf own
  pf=$(ledger-read | jq -r --argjson n "$n" '[(.queued // [])[] | select(.job == $n) | .prompt][0] // empty')
  ledger-read | jq -e --argjson n "$n" '(.queued // []) | any(.job == $n)' >/dev/null 2>&1 || { echo "ledger: r$n is not queued" >&2; return 1; }
  ledger-update-locked '.queued = ((.queued // []) | map(select(.job != $n)))' --argjson n "$n" || return 1
  own="$(ledger-prompt-dir)/$n.md"
  # the prompt copy goes only when no started row of the same number uses it (a pop that won an earlier race keeps it)
  if [[ -n "$pf" && "$pf" == "$own" && -f "$pf" ]] \
     && ! ledger-read | jq -e --argjson n "$n" "$LEDGER_JQ_RUNNING"'.running | any(.job == $n and started)' >/dev/null 2>&1; then unlink "$pf" 2>/dev/null; fi
  return 0
}
ledger-queue-drop() {
  ledger-int "${1:-}" || return 2
  ledger-with-lock "$(ledger-file).lock" ledger-queue-drop-locked "$((10#$1))"
}

# ledger.sh queue back <n>: a registered job whose Agent call was refused goes back to the queue, row and saved prompt as they are
# (one update under the lock; no routing gate again: it was passed when the job was registered). Exit 1: not running, or no prompt.
ledger-queue-back-locked() {
  local n="$1"
  ledger-read | jq -e --argjson n "$n" "$LEDGER_JQ_RUNNING"'.running | any(.job == $n and started and (.prompt // "") != "" and (.agent // "") != "")' >/dev/null 2>&1 \
    || { echo "ledger: r$n is not a running job with a saved prompt" >&2; return 1; }
  ledger-update-locked '([.running[] | select(.job == $n)][0]) as $r
    | .running |= map(select(.job != $n))
    | .queued = ((.queued // []) | map(select(.job != $n)))
        + [{job: $n, title: $r.title, context: $r.context, prompt: $r.prompt, agent: $r.agent, flags: $r.flags, task: $r.task,
            no_task: $r.no_task, queued_at: $hm, queued_on: $day}
           + (if ($r.resumed // 0) > 0 then {resumed: $r.resumed} else {} end)
           + ($r | {repo, session, session_label, no_checks} | with_entries(select(.value != null and .value != "")))]' \
    --argjson n "$n" --arg hm "$(date +%H:%M)" --arg day "$(date +%F)" || return 1
  printf 'q%s\n' "$n"
}
ledger-queue-back() {
  ledger-int "${1:-}" || return 2
  ledger-with-lock "$(ledger-file).lock" ledger-queue-back-locked "$((10#$1))"
}

ledger-queue() {
  local sub="${1:-}"; [[ $# -eq 0 ]] || shift
  case "$sub" in
    add) ledger-queue-add "$@" ;;
    list) ledger-queue-list "$@" ;;
    pop) [[ $# -eq 0 ]] || { echo "usage: ledger.sh queue pop" >&2; return 2; }; ledger-queue-pop ;;
    drop) [[ $# -eq 1 ]] || { echo "usage: ledger.sh queue drop <n>" >&2; return 2; }; ledger-queue-drop "$1" ;;
    back) [[ $# -eq 1 ]] || { echo "usage: ledger.sh queue back <n>" >&2; return 2; }; ledger-queue-back "$1" ;;
    *) echo "usage: ledger.sh queue add <n> <title> --context <abs> --agent <type/model> [--flags a,b] (--prompt-stdin | --prompt-file <abs>) | queue list [--json] | queue pop | queue drop <n> | queue back <n>" >&2; return 2 ;;
  esac
}

ledger() {
  local cmd="${1:-show}"; shift || true
  case "$cmd" in show|stats|file|ctxname|decision|authz|lint-profile|sessions) ;; *) ledger-stray-warn ;; esac
  # isolation on: resolve this caller's slot ledger once. Readers fail open (an empty ledger, never someone else's); writers fail.
  case "$cmd" in
    show|render|reply|check|stats|sessions|decision|authz|ctxname|lint-profile) ledger-resolve 1 ;;
    queue) if [[ "${1:-}" == list ]]; then ledger-resolve 1; else ledger-resolve 0 || return $?; fi ;;
    *) ledger-resolve 0 || return $? ;;
  esac
  case "$cmd" in
    start)
      ledger-args "$@" || return 2
      ledger-int "${POS[0]:-}" || return 2
      [[ "$HAVE_TASK" == true && "$HAVE_NOTASK" == true ]] && { echo "ledger: --task and --no-task are exclusive" >&2; return 2; }
      local title; title=$(printf '%s' "${POS[1]:-}" | tr -d '\000-\037\177' | cut -c1-120)
      # a dispatch says who does the job (--agent, a class or the prompt); a job's own start line does not
      if [[ "$PSTDIN" == true || "$HAVE_PF" == true || "$HAVE_AGT" == true || -n "$CLASS" ]]; then
        ledger-route "$((10#${POS[0]}))" || return $?
      fi
      if [[ -n "$CHECKS" ]]; then ledger-checks bind "$((10#${POS[0]}))" "$CHECKS" >/dev/null || return 2; fi
      if [[ "$PSTDIN" == true || "$HAVE_PF" == true ]]; then ledger-checks-remind "$((10#${POS[0]}))"; fi
      if [[ "$PSTDIN" == true ]]; then
        PF=$(ledger-save-prompt "$((10#${POS[0]}))") || return 2; HAVE_PF=true
      fi
      local SHA=""; [[ "$HAVE_PF" == true && -f "$PF" ]] && SHA=$(ledger-sha "$PF")
      local TH=""
      if [[ "$HAVE_THR" == true ]]; then
        TH=$(thread-resolve "$THR") || { echo "ledger: unknown thread: $THR" >&2; return 2; }
      elif [[ -n "${CCXP_THREAD:-}" ]]; then
        TH=$(thread-resolve "$CCXP_THREAD" 2>/dev/null) || TH=""
      fi
      ledger-log-start "$((10#${POS[0]}))"
      ledger-update '(.running | map(select(.job == $n)) | .[0]) as $old
        | .running = ([.running[] | select(.job != $n)]
                      + [{job: $n, title: $t, context: (if $hc then $c else ($old.context // "") end),
                          prompt: (if $hp then $p else ($old.prompt // "") end),
                          sha: (if $hp then $sha else ($old.sha // "") end),
                          started_on: (if ($old.started_on // "") != "" then $old.started_on else $day end),
                          agent: (if $ha then $a else ($old.agent // "") end),
                          flags: (if $hf then $f else ($old.flags // "") end),
                          task: (if $ht then $tk elif $hn then "" else ($old.task // "") end),
                          no_task: (if $hn then $nt elif $ht then "" else ($old.no_task // "") end),
                          thread: (if $th != "" then $th else ($old.thread // "") end),
                          resumed: ($old.resumed // 0),
                          started_at: (if $hs then $s elif ($old.started_at // "") != "" then $old.started_at else $hm end)}
                         + ($sc + ($old | {repo, session, session_label, aliases, no_checks} | with_entries(select(.value != null and .value != ""))))
                         + (if $nc != "" then {no_checks: $nc} else {} end)] | sort_by(.job))
        | .lifetime_jobs = ([.lifetime_jobs, $n] | max)
        | (if has("queued") then .queued |= map(select(.job != $n)) else . end)
        | (.running[] | select(.job == $n) | .thread) as $jt
        | if $jt != "" and (.threads | map(.slug) | index($jt)) then
            .threads |= map(if .slug == $jt then .links.jobs = ((.links.jobs + [$n]) | unique) else .links.jobs -= [$n] end)
            | .aliases["r" + ($n | tostring)] = $jt
          else . end' \
        --argjson n "$((10#${POS[0]}))" --arg t "$title" --arg c "$CTX" --argjson hc "$HAVE_CTX" --arg hm "$(date +%H:%M)" --arg s "$SAT" --argjson hs "$HAVE_SAT" --arg day "$(date +%F)" --arg sha "$SHA" \
        --arg p "$PF" --argjson hp "$HAVE_PF" --arg a "$AGT" --argjson ha "$HAVE_AGT" --arg f "$FLG" --argjson hf "$HAVE_FLG" \
        --arg tk "$TASK" --argjson ht "$HAVE_TASK" --arg nt "$NOTASK" --argjson hn "$HAVE_NOTASK" --arg th "$TH" --arg nc "$NOCHECKS" --argjson sc "$(ledger-scope-stamp)" || return $?
      ledger-route-started "$((10#${POS[0]}))"
      # the job's own start line: a context and nothing that a dispatch or the --task repeat carries
      if [[ "$HAVE_CTX" == true && "$PSTDIN$HAVE_PF$HAVE_AGT$HAVE_TASK" == falsefalsefalsefalse && -z "$CLASS" ]]; then
        ledger-first-pass
      fi ;;
    finish)
      ledger-int "${1:-}" || return 2
      local pf warn; pf="$(ledger-prompt-dir)/$((10#$1)).md"
      warn=$(ledger-read | jq -r --argjson n "$((10#$1))" "$LEDGER_JQ_TASK"'.running[] | select(.job == $n and untasked) | "r\(.job)"' 2>/dev/null) || warn=""
      ledger-update '.running |= map(select(.job != $n)) | (if has("queued") then .queued |= map(select(.job != $n)) else . end)' --argjson n "$((10#$1))" || return 1
      [[ -f "$pf" ]] && unlink "$pf" 2>/dev/null
      [[ -z "$warn" ]] || echo "ledger: warning: $warn is a repo-changing job that ended without a task id; file one with /task new and drive it, or pass --no-task \"<reason>\" (see agent-pairing/task-per-job.md)" >&2
      return 0 ;;
    job)
      case "${1:-}" in
        next)
          # Reserve the next job number under the lock: lifetime_jobs moves up and a "(reserved)" running row holds it until
          # `start <n> <title>` fills it in. Prints the bare number.
          ledger-update '.lifetime_jobs += 1 | .running = ((.running + [{job: .lifetime_jobs, title: "(reserved)", context: "", prompt: "", sha: "", started_on: $day,
              agent: "", flags: "", task: "", no_task: "", thread: "", resumed: 0, started_at: ""} + $sc]) | sort_by(.job))' \
            --arg day "$(date +%F)" --argjson sc "$(ledger-scope-stamp)" || return 1
          jq -r '.lifetime_jobs' <<<"$LEDGER_LAST" ;;
        *) echo "usage: ledger.sh job next" >&2; return 2 ;;
      esac ;;
    queue) ledger-queue "$@" ;;
    checks) ledger-checks "$@" ;;
    stats) ledger-stats "$@" ;;
    reconcile)
      local alive="" have=false native=false
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --alive) [[ $# -ge 2 ]] || { echo "ledger: --alive needs a list (or -)" >&2; return 2; }
            alive="$2"; have=true; shift 2 ;;
          --alive-from-agents) native=true; shift ;;
          *) echo "usage: ledger.sh reconcile --alive <n,n,...|-> [--alive-from-agents]" >&2; return 2 ;;
        esac
      done
      if [[ "$native" == true ]]; then
        local nat
        if nat=$(ledger-native-alive); then
          [[ "$have" == true && "$alive" == "-" ]] && alive=$(cat)
          alive="${alive:-}"$'\n'"$nat"; have=true
        elif [[ "$have" != true ]]; then
          echo "ledger: claude agents --json unavailable; pass --alive <list>" >&2; return 3
        else
          echo "ledger: claude agents --json unavailable; using --alive only" >&2
        fi
      fi
      [[ "$have" == true ]] || { echo "usage: ledger.sh reconcile --alive <n,n,...|->  (the alive list is required, may be empty)" >&2; return 2; }
      [[ "$alive" == "-" ]] && alive=$(cat)
      alive=$(printf '%s' "$alive" | tr ',\n\t' '   ')
      local a ids=""
      for a in $alive; do
        a="${a#[#r]}"
        [[ "$a" =~ ^[0-9]{1,9}$ ]] || { echo "ledger: bad alive job number: $a" >&2; return 2; }
        ids+="$((10#$a)),"
      done
      # Ownership (schema 5), fail closed. Caller resolved: own rows, same-repo rows of a dead session and legacy rows (no other live session)
      # are reported; rows of another live session or of a dead session on another repo are skipped. Caller not resolved: only rows whose
      # session is provably live are skipped, the rest is today's output. A registry that cannot be read leaves today's output.
      local rcur skipped=0 skipnote="" ids_skip=""
      rcur=$(ledger-read)
      ledger-scope-load
      if [[ -n "$LEDGER_SCOPE" || -n "$LEDGER_LIVE" ]]; then
        local own
        own=$(jq -r --argjson sc "${LEDGER_SCOPE:-null}" --argjson lv "${LEDGER_LIVE:-[]}" --argjson alive "[${ids%,}]" '
          ($sc.ids // []) as $mine
          | (if $sc == null then true else ($sc.live_ok == true) end) as $known
          | [$lv[] | select((.ids | any(. as $i | $mine | index($i))) | not)] as $others
          | def foreign_live($o): [$others[] | select(.ids | index($o))] | length > 0;
          [.running[] | select(.job as $j | ($alive | index($j)) == null)
           | (.session // "") as $o
           | if $sc == null then (if $o != "" and foreign_live($o) then (.job | tostring) + "\t" + (.session_label // $o) else empty end)
             elif $known | not then (if $o != "" and ($mine | index($o)) != null then empty else (.job | tostring) + "\t" + (.session_label // $o) end)
             elif $o == "" then (if ($others | length) == 0 then empty else (.job | tostring) + "\t" + (.repo // "") end)
             elif ($mine | index($o)) != null then empty
             elif foreign_live($o) then (.job | tostring) + "\t" + (.session_label // $o)
             elif (.repo // "") == "" or .repo == $sc.repo then empty
             else (.job | tostring) + "\t" + (.repo // "") end] | .[]' <<<"$rcur" 2>/dev/null) \
          || { echo "ledger: reconcile: cannot decide row ownership; nothing reported" >&2; return 3; }
        skipped=$(printf '%s\n' "$own" | sed '/^$/d' | wc -l | tr -d ' ')
        if [[ "$skipped" -gt 0 ]]; then
          skipnote=$(printf '%s\n' "$own" | sed '/^$/d' | cut -f1 | sed 's/^/r/' | paste -sd, -)
          ids_skip=$(printf '%s\n' "$own" | sed '/^$/d' | cut -f1 | paste -sd, -)
          echo "ledger: reconcile: $skipped running row(s) belong to other sessions or other repos, not touched: $skipnote" >&2
        fi
      fi
      local job title ctx prompt started agent flags resumed sha on check
      while IFS=$'\t' read -r job title ctx prompt started agent flags resumed sha on; do
        [[ -n "$job" ]] || continue
        check="-"
        [[ "$prompt" != "-" && ! -f "$prompt" ]] && prompt="-"
        if [[ "$prompt" != "-" ]]; then
          if [[ "$sha" == "-" ]]; then check="unknown"
          elif [[ "$(ledger-sha "$prompt")" == "$sha" ]]; then check="ok"; else check="changed"; fi
        fi
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$job" "$title" "$ctx" "$prompt" "$started" "$agent" "$flags" "$resumed" "$check" "$on"
      done < <(jq -r --argjson alive "[${ids%,}]" --argjson skip "[${ids_skip:-}]" '
        .running[] | select(.job as $j | ($alive | index($j)) == null and ($skip | index($j)) == null)
        | [.job, .title, .context, .prompt, .started_at, .agent, .flags, .resumed, .sha, .started_on]
        | map(if . == "" then "-" else tostring end) | join("\t")' <<<"$rcur") ;;
    set-started)
      ledger-int "${1:-}" || return 2
      ledger-hm "${2:-}" || return 2
      ledger-update 'if (.running | map(.job) | index($n)) then .running |= map(if .job == $n then .started_at = $s else . end)
                     else error("no such running job") end' --argjson n "$((10#$1))" --arg s "$2" \
        || { echo "ledger: no running job r$1" >&2; return 1; } ;;
    resumed)
      ledger-int "${1:-}" || return 2
      ledger-update 'if (.running | map(.job) | index($n)) then .running |= map(if .job == $n then .resumed += 1 | . + $sc else . end)
                     else error("no such running job") end' --argjson n "$((10#$1))" --argjson sc "$(ledger-scope-stamp)" \
        || { echo "ledger: no running job r$1" >&2; return 1; } ;;
    park)
      ledger-args "$@" || return 2
      local k extra; k=$(ledger-kid "${POS[0]:-}") || return 2
      extra=$(jq -nc --arg c "$CTX" --arg t "$TTL" --argjson hc "$HAVE_CTX" --argjson ht "$HAVE_TTL" \
        '(if $hc then {context: $c} else {} end) + (if $ht and $t != "" then {title: $t} else {} end)')
      ledger-update '(if (.parked | map(.id) | index($k)) then .parked |= map(if .id == $k then . + $x else . end)
                      else .parked += [{id: $k, context: ""} + ($sc | del(.session, .session_label)) + $x] end)
        | .ref_counters.k = ([.ref_counters.k, ($k[1:] | tonumber)] | max)' --arg k "$k" --argjson x "$extra" --argjson sc "$(ledger-scope-stamp)" || return 1
      [[ "$(jq -r --arg k "$k" '.parked[] | select(.id == $k) | .context' <<<"$LEDGER_LAST")" != "" ]] \
        || echo "ledger: warning: $k has no context (pass --context <abs path>)" >&2 ;;
    unpark)
      local k; k=$(ledger-kid "${1:-}") || return 2
      ledger-update '.parked |= map(select(.id != $k))' --arg k "$k" ;;
    set-parked)
      ledger-int "${1:-}" || return 2
      echo "ledger: set-parked is deprecated and does nothing (the parked count is the length of the parked array)" >&2 ;;
    set-counter)
      if [[ "${1:-}" == d ]]; then
        ledger-int "${2:-}" || return 2
        [[ ${#2} -le 8 ]] || { echo "ledger: decision counter must be at most 8 digits" >&2; return 2; }
        decisions-update '.counter = ([.counter, $v] | max)' --argjson v "$((10#$2))"; return
      fi
      [[ "${1:-}" =~ ^[nsk]$ ]] || { echo "ledger: set-counter prefix must be n, s, k or d: ${1:-}" >&2; return 2; }
      ledger-int "${2:-}" || return 2
      ledger-update '.ref_counters[$p] = $v' --arg p "$1" --argjson v "$((10#$2))" ;;
    render)
      ledger-footer-strip "$@"; if [[ ${#FOOTER_REST[@]} -gt 0 ]]; then set -- "${FOOTER_REST[@]}"; else set --; fi
      ledger-scope-strip "$@" || return 2
      ledger-render-text ;;
    reply)
      LEDGER_NO_FOOTER=""
      local tldr="" nodec=yes
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --tldr) [[ $# -ge 2 ]] || { echo "ledger: --tldr needs text" >&2; return 2; }
            tldr=$(ledger-clip "$2" 300); shift 2 ;;
          --no-decisions) nodec=no; shift ;;
          --no-footer) LEDGER_NO_FOOTER=1; shift ;;
          --footer) LEDGER_NO_FOOTER=0; shift ;;
          *) ledger-scope-opt "$@" || return 2
            [[ $SCOPE_N -gt 0 ]] || { echo "usage: ledger.sh reply [--tldr <text>] [--no-decisions] [--no-footer] [--all|--repo <name>|--mine]" >&2; return 2; }
            shift "$SCOPE_N" ;;
        esac
      done
      ledger-scope-conflict || return 2
      ledger-reply "$tldr" "$([[ "$nodec" == no ]] && echo no || echo yes)" ;;
    thread) ledger-thread "$@" ;;
    decision) ledger-decision "$@" ;;
    move) ledger-move "$@" ;;
    lint-profile) ledger-lint-profile ;;
    scope-migrate) ledger-scope-migrate "$@" ;;
    scope) ledger-scope-set "$@" ;;
    context) case "${1:-}" in
        set) shift; ledger-context-set "$@" ;;
        *) echo "usage: ledger.sh context set <d<n>|n<k>|r<n>|k<n>> <abs path>" >&2; return 2 ;;
      esac ;;
    authz) ledger-authz "$@" ;;
    ctxname) [[ -n "${1:-}" ]] || { echo "usage: ledger.sh ctxname <file name>" >&2; return 2; }
      ledger-ctxname "$1" ;;
    check)
      ledger-scope-strip "$@" || return 2
      ledger-check "${SCOPE_REST[0]:-}" ;;
    next | input | action) case "${1:-}" in
        add) shift; ledger-args "$@" || return 2
          [[ -n "$CTX" ]] || echo "ledger: warning: next add without --context (every item needs a context file)" >&2
          if [[ "$HAVE_THR" == true ]]; then thread-resolve "$THR" >/dev/null || { echo "ledger: unknown thread: $THR (nothing added)" >&2; return 2; }; fi
          local added; added=$(ledger-add "${POS[0]:-}" "$CTX" "$REF") || return $?
          printf '%s\n' "$added"
          if [[ "$HAVE_THR" == true ]]; then thread-adopt-next "$THR" "$added" || return $?; fi
          # soft naming check: a Next item's context file is n<k>-r<job>-t<taskid>-<slug>.md; every legacy form also passes
          # (prefix test only; reserve the ref first: ref next n, then --ref)
          [[ -z "$CTX" || "${CTX##*/}" == "$added"-* ]] \
            || echo "ledger: warning: context file ${CTX##*/} should start with $added- (n<k>-r<job>-t<taskid>-<slug>.md, parts left out when absent; legacy n<k>-j<job>-<slug>[-t<taskid>].md and n<k>-<slug>[-T<taskid>].md also accepted; reserve the ref with 'ref next n', then pass --ref)" >&2 ;;
        done) ledger-done "${2:-}" ;;
        set) shift; ledger-args "$@" || return 2; ledger-set "${POS[0]:-}" ;;
        *) echo "usage: ledger.sh next add <text> [--context <path>] [--ref nN] | next done <ref> | next set <ref> [--text t] [--context p]  (input/action: deprecated aliases)" >&2; return 2 ;;
      esac ;;
    ref) case "${1:-}" in
        next)
          if [[ "${2:-}" == d ]]; then
            decisions-update '.counter += 1' || return 1
            jq -r '"d" + (.counter | tostring)' <<<"$DECISIONS_LAST"; return
          fi
          [[ "${2:-}" =~ ^[nsk]$ ]] || { echo "ledger: ref next prefix must be n, s, k or d: ${2:-}" >&2; return 2; }
          ledger-update '.ref_counters[$p] += 1' --arg p "$2" || return 1
          jq -r --arg p "$2" '$p + (.ref_counters[$p] | tostring)' <<<"$LEDGER_LAST" ;;
        bump)
          local r p n; r=$(printf '%s' "${2:-}" | tr 'NSKD' 'nskd'); p="${r:0:1}"
          if [[ "$p" == d ]]; then
            n=$(decisions-id "$r") || return 2
            [[ ${#n} -le 9 ]] || { echo "ledger: decision counter must be at most 8 digits" >&2; return 2; }
            decisions-update '.counter = ([.counter, $n] | max)' --argjson n "${n#d}"; return
          fi
          ledger-prefix "$p" || return 2
          n=$(ledger-refnum "$r") || return 2
          ledger-update '.ref_counters[$p] = ([.ref_counters[$p], $n] | max)' --arg p "$p" --argjson n "$n" ;;
        *) echo "usage: ledger.sh ref next <n|s|k|d> | ref bump <ref>" >&2; return 2 ;;
      esac ;;
    file) ledger-file-cmd "$@" ;;
    job-slot) ledger-job-slot; printf '\n' ;;
    sessions) ledger-sessions "$@" ;;
    show)
      local sa brief=false
      if [[ "${1:-}" == *:* && "${1:-}" != -* ]] && ledger-isolated; then ledger-show-remote "$1"; return; fi
      ledger-scope-strip "$@" || return 2
      for sa in ${SCOPE_REST[@]+"${SCOPE_REST[@]}"}; do [[ "$sa" == "--brief" ]] && brief=true; done
      if [[ "$brief" == true ]]; then
        ledger-view | jq -r '"running=\(.running | length) parked=\(.parked | length) next=\(.next | length)" + (if (.queued | length) > 0 then " queued=\(.queued | length)" else "" end)' \
          | { read -r line; [[ -f "$(decisions-file)" ]] && line+=" decisions=$(decisions-read | jq '[.decisions[] | select(.status == "active")] | length')"; printf '%s\n' "$line"; }
      elif jq -e 'type == "object"' "$(ledger-file)" >/dev/null 2>&1; then
        local dsum=null
        [[ -f "$(decisions-file)" ]] && dsum=$(decisions-read | jq -c '[.decisions[] | select(.status == "active")] as $a
          | {active: ($a | length), latest: ($a | max_by(.ref[1:] | tonumber) | if . then {ref, text} else null end)}')
        ledger-view | jq -c --argjson d "$dsum" '. + {next_job: (.lifetime_jobs + 1)} + (if $d then {decisions: $d} else {} end)'
      else
        ledger-warn-unreadable "$(ledger-file)"
        printf '{}\n'
      fi ;;
    *) echo "usage: ledger.sh start <n> <title> [--thread t] | job next | finish <n> | thread add|set|ask|answer|state|link|alias|merge|resolve|default|list|show|migrate | stats [--json] | reconcile --alive <list> | resumed <n> | set-started <n> HH:MM | park <k> | unpark <k> | queue add|list|pop|drop | next add|done|set | set-counter <n|s|k|d> <v> | ref next|bump | decision add|supersede|enforce|retire|list|show | context set <id> <abs path> | move <ref> --to-ledger <path> | lint-profile | scope-migrate [--dry-run|--apply] | scope <ref> <repo> | authz list|show|set|rules | render | reply [--tldr t] | check <file|-> | show [--brief|<label>:<ref>] | file [--md] | sessions [--rows]" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  ledger "$@"
fi
