#!/usr/bin/env bash
# dispatch.sh -- one command for every step of starting a job (T20261230-129241): gate, number, brief from the goal and the
# one template (agent-pairing/assets/job-brief.md), context file, acceptance checks, ledger registration. It prints what the
# Agent call needs; the call itself stays with the model (hooks/dop-hook.sh refuses one whose job misses a part).
#
#   dispatch.sh [new] --title "<3-5 words>" --goal <file|-> (--repo <dir> | --no-repo "<why>") --class <c>
#       --model haiku|sonnet|opus (--checks <file|-> | --no-checks "<why>") (--authz <file|-> | --no-authz)
#       [--type <agent type>] [--number <n>] [--why "<why the checks changed>"] [--task T<id> | --no-task "<why>"]
#       [--limit "<text>"]... [--allow push,pr-create,pr-merge,workflow-run|none] [--read-only] [--isolation worktree|none]
#       [--flags needs-confirmation,detached,autopilot] [--thread <slug>] [--no-local "<why>"]
#   dispatch.sh pop [--checks <file|-> | --no-checks "<why>"]   the oldest queued job, once the gate has a slot
#   dispatch.sh restart <n>                                     a job the ledger still lists after a restart
#   dispatch.sh requeue <n>                                     a registered job the Agent hook refused: back to the queue
#
# The owner's words are never an argument (a shell runs what they hold): --authz names a file, or - for stdin.
# stdin holds the parts given as -, in this order: the goal, `=== AUTHZ ===` and the words, `=== CHECKS ===` and the checks
# (each marker line once), so no file is written. A detached job with --authz says --allow: the tokens, or none.
# Output: one JSON object; state is dispatch, detached or queued. A missing or empty part: one line naming it, exit 2,
# nothing registered. Exit 3 the queue is empty, 10 the gate is closed (pop, restart), 4 the routing gate refused.
set -uo pipefail
umask 077

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN="$(cd "$HERE/../.." && pwd)"
LEDGER_SH="$PLUGIN/hud/scripts/ledger.sh"
ACCEPT="$HERE/acceptance.py"
TEMPLATE="$HERE/../assets/job-brief.md"

die() { printf 'dispatch: %s\n' "$1" >&2; exit "${2:-2}"; }
blank() { [[ "$1" =~ ^[[:space:]]*$ ]]; }
ledger() { bash "$LEDGER_SH" "$@"; }
# shellcheck source=/dev/null
secret_like() { ( . "$LEDGER_SH" >/dev/null 2>&1; ledger-secret-like "$1" ); }
# known_command <name> <repo>: a skill or command of this plugin or of the repo, so "/tmp fills up" is no command
known_command() {
  [[ -f "$PLUGIN/$1/SKILL.md" || -f "$2/.claude/skills/$1/SKILL.md" || -f "$2/.claude/commands/$1.md" ]]
}
# the launcher grants rights from the brief's "## Authorization" section: no other text may open one
authz_heading() { grep -qE '^##[[:space:]]+Authorization' <<<"$1"; }
INTERRUPTED="The previous run was interrupted by a restart; first inspect existing state (branches, local clones in /tmp, open PRs, claims) and continue from where it stopped, do not redo finished steps."
sha_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi | cut -d' ' -f1; }
# slurp <file|->: the bytes as they are (a trailing newline included)
slurp() { local text; text=$( { if [[ "$1" == - ]]; then cat; else cat -- "$1"; fi; } && printf x) || return 1; printf '%sx' "${text%x}"; }

# shellcheck source=/dev/null
profile_dir() { ( . "$PLUGIN/_session/profile-dir.sh" && ccxp_profile_dir ); }
context_dir() {
  local p
  if [[ -n "${CCXP_CONTEXT_DIR:-}" ]]; then printf '%s' "$CCXP_CONTEXT_DIR"; return 0; fi
  p=$(profile_dir) && [[ -n "$p" ]] || return 1
  printf '%s/ccxp-context' "$p"
}
ledger_file() {
  local f
  f=$(ledger file 2>/dev/null) && [[ -n "$f" && "$f" != */.none/* ]] || die "this session's ledger cannot be told (ledger.sh file)"
  printf '%s' "$f"
}
# row <n> <running|queued>: the ledger row as JSON, empty when there is none
row() {
  ledger show --all 2>/dev/null | jq -c --argjson n "$1" --arg k "$2" \
    '[(.[$k] // [])[] | select(.job == $n and .title != "(reserved)")][0] // empty' 2>/dev/null
}
gate() { bash "$HERE/dop-gate.sh" check ${1:+--job "$1"} 2>/dev/null; }

# free_name <dir> <stem> <ext> <reuse>: a path nobody has, or the existing one when the job keeps its number
free_name() {
  local path="$1/$2$3" i=2
  if [[ "$4" != 1 ]]; then
    while [[ -e "$path" ]]; do path="$1/$2-$i$3"; i=$((i + 1)); done
  fi
  printf '%s' "$path"
}

short_prompt() { # <n> <title> <brief file>
  printf 'You are job #%s "%s". Your full brief is the file %s . Read that file first, completely, and carry it out exactly. Start every status message and every tool call description with [#%s]. You cannot ask the user questions: if blocked, return NEEDS INPUT: <question> plus what you did. End with the report and the DELIVERY block as the brief says. Never delete with the shell. To delete anything, run `bash %s/agent-pairing/scripts/trash.sh [--label job%s] <path>...` and list what you moved, and the `TRASH <dir>` line it printed, in your report.' \
    "$1" "$2" "$3" "$1" "$PLUGIN" "$1"
}

# call_json <state> <n> <title> <type> <model> <isolation> <prompt> <brief> <context>
call_json() {
  jq -n --arg s "$1" --argjson n "$2" --arg t "$3" --arg ty "$4" --arg m "$5" --arg i "$6" --arg p "$7" --arg b "$8" --arg c "$9" \
    '{state: $s, job: $n,
      agent: ({description: "#\($n) \($t)", subagent_type: $ty, model: $m, prompt: $p}
              + (if $i == "worktree" then {isolation: $i} else {} end)),
      brief: $b, context: $c}'
}

launch_line() { printf 'bash %s/job-launch.sh %s "%s" %q --model %s' "$HERE" "$1" "$2" "$3" "$4"; }

# read_checks_source <file|->: fills CHECKS_TEXT, CHECKS_BRIEF, CHECKS_HIDDEN, or stops
read_checks_source() {
  [[ "$1" == - || -f "$1" ]] || die "--checks: no such file: $1"
  if [[ -z "${CHECKS_TEXT:-}" ]]; then CHECKS_TEXT=$(slurp "$1") || die "--checks: cannot read $1"; CHECKS_TEXT="${CHECKS_TEXT%x}"; fi
  ! blank "$CHECKS_TEXT" || die "--checks is empty"
  local said
  said=$(printf '%s' "$CHECKS_TEXT" | python3 "$ACCEPT" validate - 2>&1) || die "--checks: ${said#acceptance: }"
  CHECKS_BRIEF=$(printf '%s' "$CHECKS_TEXT" | python3 "$ACCEPT" brief -) || die "--checks: cannot be summarised"
  CHECKS_HIDDEN=$(printf '%s' "$CHECKS_TEXT" | jq '[.checks[] | select(.hidden == true)] | length')
}
# a bound job takes other checks only with a reason
need_why() { # <ledger> <n> <why>
  local old
  [[ -z "$3" && -f "$1.checks/$2.json" ]] || return 0
  old=$(jq -r '.sha // ""' "$1.checks/$2.json" 2>/dev/null) || old=""
  [[ -z "$old" || "$old" == "$(printf '%s' "$CHECKS_TEXT" | sha_of)" ]] || die "--why is missing: r$2 is bound to other checks"
}

render() { # fills the template from JB_* variables, in one pass: a value is never expanded again
  python3 -c '
import os, re, sys
text = open(sys.argv[1], encoding="utf-8").read()
text = re.sub(r"<!--.*?-->\n\n", "", text, flags=re.S)
text = re.sub(r"\{\{#([a-z]+)\}\}\n(.*?)\{\{/\1\}\}\n", lambda m: m.group(2) if os.environ.get("JB_" + m.group(1)) else "",
              text, flags=re.S)
text = re.sub(r"\{\{([A-Z_]+)\}\}", lambda m: os.environ.get("JB_" + m.group(1), ""), text)
sys.stdout.write(re.sub(r"\n{3,}", "\n\n", text))
' "$TEMPLATE"
}

dispatch_new() {
  local title="" goal_src="" repo_arg="" no_repo="" class="" model="" type=general-purpose checks_src="" no_checks=""
  local authz="" authz_src="" no_authz="" number="" why="" task="" no_task="" allow="" read_only="" isolation="" flags="" thread="" no_local=""
  local have_title="" have_repo="" have_checks="" have_authz="" limits=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-authz) no_authz=1; shift; continue ;;
      --read-only) read_only=1; shift; continue ;;
    esac
    [[ $# -ge 2 ]] || die "$1 needs a value"
    case "$1" in
      --title) title="$2"; have_title=1 ;;
      --goal) goal_src="$2" ;;
      --repo) repo_arg="$2"; have_repo=1 ;;
      --no-repo) no_repo="$2" ;;
      --class) class="$2" ;;
      --model) model="$2" ;;
      --type) type="$2" ;;
      --checks) checks_src="$2"; have_checks=1 ;;
      --no-checks) no_checks="$2" ;;
      --authz) authz_src="$2"; have_authz=1 ;;
      --number) number="${2#[rj#]}" ;;
      --why) why="$2" ;;
      --task) task="$2" ;;
      --no-task) no_task="$2" ;;
      --limit) limits+=("$2") ;;
      --allow) allow="$2" ;;
      --isolation) isolation="$2" ;;
      --flags) flags="$2" ;;
      --thread) thread="$2" ;;
      --no-local) no_local="$2" ;;
      *) die "unknown option $1" ;;
    esac
    shift 2
  done

  # ---- every part, before anything is written ----
  [[ -n "$have_title" ]] || die "--title is missing"
  ! blank "$title" || die "--title is empty"
  [[ ${#title} -le 80 && ! "$title" =~ [[:cntrl:]\"\`\$\\] ]] || die "--title: one short line without quotes, \$ or backslashes"
  [[ -n "$goal_src" ]] || die "--goal <file|-> is missing"
  [[ "$goal_src" == - || -f "$goal_src" ]] || die "--goal: no such file: $goal_src"
  if [[ -n "$no_authz" ]]; then
    [[ -z "$have_authz" ]] || die "--authz and --no-authz exclude each other"
  else
    [[ -n "$have_authz" ]] || die "--authz <file|-> is missing (the owner's words, or --no-authz)"
    ! blank "$authz_src" || die "--authz is empty"
    [[ "$authz_src" == - || -f "$authz_src" ]] \
      || die "--authz takes a file, or - for the words on stdin after a '=== AUTHZ ===' line, never the words themselves"
  fi

  # ---- the parts on stdin, cut at their marker lines from the end ----
  local goal="" part i mark value
  local -a parts=()
  [[ "$goal_src" != - ]] || parts+=(goal)
  [[ "$authz_src" != - ]] || parts+=(authz)
  [[ "$checks_src" != - || -n "$no_checks" ]] || parts+=(checks)
  CHECKS_TEXT=""
  if [[ ${#parts[@]} -gt 0 ]]; then
    local all
    all=$(slurp -) || die "stdin cannot be read"
    all=$'\n'"${all%x}"
    for ((i = ${#parts[@]} - 1; i >= 0; i--)); do
      part="${parts[$i]}"
      if [[ $i -gt 0 ]]; then
        mark=$'\n'"=== $(printf '%s' "$part" | tr '[:lower:]' '[:upper:]') ==="$'\n'
        [[ "$all" == *"$mark"* ]] || die "--$part: no '${mark//$'\n'/}' line on stdin"
        value="${all##*"$mark"}"
        all="${all%"$mark"*}"$'\n'
      else
        value="${all#$'\n'}"
      fi
      case "$part" in
        goal) goal="$value" ;;
        authz) authz="$value" ;;
        checks) CHECKS_TEXT="$value" ;;
      esac
    done
  fi
  if [[ "$goal_src" != - ]]; then goal=$(slurp "$goal_src") || die "--goal: cannot read $goal_src"; goal="${goal%x}"; fi
  if [[ -n "$have_authz" && "$authz_src" != - ]]; then
    authz=$(slurp "$authz_src") || die "--authz: cannot read $authz_src"; authz="${authz%x}"
  fi
  while [[ "$goal" == *$'\n' ]]; do goal="${goal%$'\n'}"; done
  while [[ "$authz" == *$'\n' ]]; do authz="${authz%$'\n'}"; done
  for part in "--goal:$goal" "--authz:$authz"; do
    ! grep -qE '^[[:space:]]*=== (AUTHZ|CHECKS) ===[[:space:]]*$' <<<"${part#*:}" \
      || die "${part%%:*} holds a '=== CHECKS ===' or '=== AUTHZ ===' line: each marker stands once, on stdin, before its part"
  done
  ! blank "$goal" || die "--goal is empty"
  [[ ${#goal} -le 60000 ]] || die "--goal is too long (60000 characters)"
  [[ -z "$have_authz" ]] || ! blank "$authz" || die "--authz is empty"

  local path="" slug="" name=""
  if [[ -n "$no_repo" ]]; then
    [[ -z "$have_repo" ]] || die "--repo and --no-repo exclude each other"
  else
    [[ -n "$have_repo" ]] || die "--repo <dir> is missing (or --no-repo \"<why>\")"
    ! blank "$repo_arg" || die "--repo is empty"
    path=$(git -C "$repo_arg" rev-parse --show-toplevel 2>/dev/null) || die "--repo: not a git clone: $repo_arg"
    slug=$(git -C "$path" remote get-url origin 2>/dev/null | sed -E 's#\.git/?$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#') || slug=""
    [[ -n "$slug" ]] || slug=$(basename "$path")
    name="${slug##*/}"
  fi
  [[ -n "$class" ]] || die "--class is missing or empty (job-route.py classes)"
  python3 "$HERE/job-route.py" classes 2>/dev/null | awk -v c="$class" '$1 == c {found = 1} END {exit !found}' \
    || die "--class: no such class: $class (job-route.py classes)"
  [[ "$model" =~ ^(haiku|sonnet|opus)$ ]] || die "--model is missing or not haiku, sonnet or opus"
  [[ "$type" =~ ^[A-Za-z0-9:_-]{1,60}$ ]] || die "--type: not an agent type"

  CHECKS_BRIEF="" CHECKS_HIDDEN=0
  if [[ -n "$no_checks" ]]; then
    [[ -z "$have_checks" ]] || die "--checks and --no-checks exclude each other"
    ! blank "$no_checks" || die "--no-checks needs a reason"
    CHECKS_BRIEF="No acceptance checks are bound: $no_checks"
  else
    [[ -n "$have_checks" ]] || die "--checks <file|-> is missing (or --no-checks \"<why>\")"
    ! blank "$checks_src" || die "--checks is empty"
    read_checks_source "$checks_src"
  fi
  [[ -z "$allow" || "$allow" == none || -n "$have_authz" ]] || die "--allow needs --authz"
  [[ -z "$allow" || "$allow" == none || "$allow" =~ ^(push|pr-create|pr-merge|workflow-run)(,(push|pr-create|pr-merge|workflow-run))*$ ]] \
    || die "--allow takes push, pr-create, pr-merge, workflow-run (comma list), or none"
  [[ -z "$number" || "$number" =~ ^[0-9]{1,9}$ ]] || die "--number: a job number"
  [[ -z "$isolation" || "$isolation" =~ ^(worktree|none)$ ]] || die "--isolation is worktree or none"
  [[ -z "$task" || "$task" =~ ^[Tt]([0-9]{8}-[0-9]{6}|[0-9]{1,6})$ ]] || die "--task: a task id like T20261121-412600"
  [[ -z "$task" || -z "$no_task" ]] || die "--task and --no-task exclude each other"
  [[ -z "$flags" || "$flags" =~ ^(autopilot|needs-confirmation|detached|repo-changing)(,(autopilot|needs-confirmation|detached|repo-changing))*$ ]] \
    || die "--flags takes autopilot, needs-confirmation, detached, repo-changing (comma list)"
  [[ ",$flags," != *,detached,* || -z "$have_authz" || -n "$allow" ]] \
    || die "--allow is missing: a detached job pushes or merges only with it (--allow push,pr-create,pr-merge,workflow-run, or --allow none)"
  [[ "$allow" != none ]] || allow=""
  for part in "--goal:$goal" "--limit:${limits[*]-}" "--checks:$CHECKS_BRIEF"; do
    ! authz_heading "${part#*:}" \
      || die "${part%%:*} holds a '## Authorization' heading: rights come from --authz and --allow only; indent or reword that line"
  done
  for part in "--title:$title" "--goal:$goal" "--authz:$authz" "--limit:${limits[*]-}" "--no-checks:$no_checks"; do
    ! secret_like "${part#*:}" || die "${part%%:*} looks like it holds a credential"
  done

  local ledger ctx_dir
  ledger=$(ledger_file) || exit 2
  ctx_dir=$(context_dir) || die "the context folder cannot be told (set CCXP_CONTEXT_DIR)"
  [[ -z "$thread" ]] || ledger thread resolve "$thread" >/dev/null 2>&1 || die "--thread: unknown thread: $thread"
  if [[ -n "$number" ]]; then
    number=$((10#$number))
    [[ -z "$(row "$number" running)" ]] || die "r$number is already running; after a restart use: dispatch.sh restart $number"
    [[ -n "$no_checks" ]] || need_why "$ledger" "$number" "$why"
  fi

  # ---- isolation and task ----
  local same="" repo_changing=""
  if [[ -n "$path" ]]; then
    local mine theirs
    mine=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || mine=""
    theirs=$(git -C "$path" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || theirs=""
    [[ -n "$mine" && "$mine" -ef "$theirs" ]] && same=1
    [[ -n "$read_only" ]] || repo_changing=1
  fi
  # a typed slash command is run verbatim: its skill owns the task and, for some, its own isolation
  local newtask="" first typed="" verb="" own_tree="" lands=""
  first="${goal#"${goal%%[![:space:]]*}"}"; first="${first%%$'\n'*}"
  if [[ -n "$path" && "$first" =~ ^/(ccxp-skills:)?([a-z][a-z0-9-]*)($|[[:space:]]) ]] && known_command "${BASH_REMATCH[2]}" "$path"; then
    typed="${BASH_REMATCH[2]}"
    read -r _ verb _ <<<"$first"
    case "$typed $verb" in "pr land" | "land "* | "gcpr "*) lands=1 ;; esac
    case "$typed $verb" in
      "drive "* | "autopilot "* | "ipm "* | "pr land" | "pr address" | "task stage" | "task claim" | "land "* | "gcpr "* | "address-pr "*) own_tree=1 ;;
      # /task queue isolates itself only with no place word; top, bottom and before branch in the tree they run in
      "task queue") [[ " $first " =~ [[:space:]](top|bottom|before|--before)[[:space:]] ]] || own_tree=1 ;;
    esac
  fi
  [[ -n "$isolation" ]] || { [[ -n "$same" && -n "$repo_changing" && -z "$own_tree" ]] && isolation=worktree || isolation=none; }
  [[ "$isolation" != worktree || -n "$same" ]] || die "--isolation worktree: only for the repo this session runs in"
  if [[ -n "$repo_changing" && ",$flags," != *,repo-changing,* ]]; then flags="${flags:+$flags,}repo-changing"; fi
  if [[ -n "$repo_changing" && -z "$task" && -z "$no_task" && -n "$typed" ]]; then
    if [[ "$first" =~ ^/(ccxp-skills:)?drive[[:space:]]+(T[0-9]{8}-[0-9]{6})($|[[:space:]]) ]]; then task="${BASH_REMATCH[2]}"
    else no_task="a typed slash command"; fi
  fi
  if [[ -n "$repo_changing" && -z "$task" && -z "$no_task" ]]; then
    if [[ -d "$path/dev/TODO" ]]; then newtask=1; else no_task="the repo has no dev/TODO"; fi
  fi
  # /task new and /drive push and open PRs: a job that may not push is never told to run them
  local local_only=""
  if [[ -n "$no_authz" && -n "$repo_changing" && -z "$typed" ]]; then
    local_only=1
    if [[ -n "$newtask" ]]; then newtask="" no_task="no push authorized: /task new and /drive push"; fi
  fi

  # ---- gate, number ----
  local reason="" state=dispatch rc=0
  reason=$(gate "$number") || rc=$?
  if [[ $rc -eq 10 ]]; then state=queued; else reason=""; fi
  [[ "$state" != dispatch || ",$flags," != *,detached,* ]] || state=detached
  local n="$number" reserved=""
  if [[ -z "$n" ]]; then
    n=$(ledger job next) && [[ "$n" =~ ^[0-9]+$ ]] || die "no job number (ledger.sh job next)"
    reserved=1
  fi

  # ---- the texts ----
  local stem brief_file context_file keep=0 slugged
  slugged=$(printf '%s' "$title" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-40)
  stem="r$n-${task:+t${task#?}-}${slugged:-job}"
  [[ -z "$number" ]] || keep=1
  context_file=$(free_name "$ctx_dir" "$stem" .md "$keep")
  brief_file=$(free_name "$ctx_dir" "job$n-prompt" .md "$keep")

  local ledger_q start_line finish_line ghconf="" gates="" authz_block="" extra="" l
  ledger_q=$(printf '%q' "$ledger")
  start_line="CCXP_LEDGER_FILE=$ledger_q bash $(printf '%q' "$LEDGER_SH") start $n \"$title\" --context $(printf '%q' "$context_file")"
  finish_line="CCXP_LEDGER_FILE=$ledger_q bash $(printf '%q' "$LEDGER_SH") finish $n"
  if [[ -n "$path" && -f "$path/.envrc" ]]; then
    l=$(sed -n -E 's/^(export )?GH_CONFIG_DIR=//p' "$path/.envrc" | head -n 1)
    [[ -z "$l" ]] || ghconf=" The repo's .envrc sets GH_CONFIG_DIR=$l: export it."
  fi
  if [[ -n "$no_authz" ]]; then
    authz_block="No push, merge or release is authorized for this job. If the work needs one, stop with \`NEEDS INPUT\`."
  else
    gates=$(bash "$HERE/job-gates.sh" ${slug:+--repo "$slug"} ${task:+--task "$task"} --authz "the owner's words quoted above") || die "job-gates.sh failed"
    # the words as they are, every line behind the quote mark, so no line of them is a grant or a heading
    while IFS= read -r l || [[ -n "$l" ]]; do authz_block+=">${l:+ $l}"$'\n'; done <<<"$authz"
    authz_block+=$'\n'
    for l in ${allow//,/ }; do authz_block+="allow: $l"$'\n'; done
    [[ -z "$allow" ]] || authz_block+=$'\n'
    authz_block+="$gates"
  fi
  for l in ${limits[@]+"${limits[@]}"}; do extra+="- $l"$'\n'; done

  local brief
  brief=$(
    export JB_N="$n" JB_TITLE="$title" JB_GOAL="$goal" JB_PLUGIN="$PLUGIN" JB_START="$start_line" JB_FINISH="$finish_line" \
      JB_AUTHZ="$authz_block" JB_CHECKS="$CHECKS_BRIEF" JB_EXTRA_LIMITS="${extra%$'\n'}" JB_GHCONF="$ghconf" \
      JB_SLUG="$slug" JB_PATH="$path" JB_NAME="$name" JB_TASK="$task"
    export JB_repo="$path" JB_readonly="$read_only" JB_newtask="$newtask"
    export JB_havetask="$repo_changing"; [[ -n "$task" ]] || JB_havetask=""
    export JB_worktree="" JB_selfisolated="" JB_clone="" JB_inplace="" JB_localonly="$local_only" JB_localtask=""
    if [[ -n "$local_only" ]]; then JB_havetask="" JB_localtask="$task"; fi
    if [[ "$isolation" == worktree ]]; then JB_worktree=1
    elif [[ -n "$repo_changing" && -n "$lands" ]]; then JB_inplace=1
    elif [[ -n "$repo_changing" && -n "$same" ]]; then JB_selfisolated=1
    elif [[ -n "$repo_changing" ]]; then JB_clone=1; fi
    render
  ) && [[ -n "$brief" ]] || { [[ -z "$reserved" ]] || ledger finish "$n" >/dev/null 2>&1; die "the brief template cannot be filled"; }

  # ---- register; a refusal here leaves nothing behind ----
  local -a reg=("$n" "$title" --context "$context_file" --agent "$type/$model" --class "$class")
  [[ -z "$flags" ]] || reg+=(--flags "$flags")
  [[ -z "$no_checks" ]] || reg+=(--no-checks "$no_checks")
  [[ -z "$task" ]] || reg+=(--task "$task")
  [[ -z "$no_task" ]] || reg+=(--no-task "$no_task")
  [[ -z "$no_local" ]] || reg+=(--no-local "$no_local")
  local said sub=(start)
  # a queued row has no thread: it is kept beside the brief and set when the job is popped
  [[ "$state" != queued ]] || thread="${thread:-${CCXP_THREAD:-}}"
  if [[ "$state" == queued ]]; then sub=(queue add); else [[ -z "$thread" ]] || reg+=(--thread "$thread"); fi
  rc=0
  said=$(printf '%s\n' "$brief" | ledger "${sub[@]}" "${reg[@]}" --prompt-stdin 2>&1 >/dev/null) || rc=$?
  if [[ $rc -ne 0 ]]; then
    [[ -z "$reserved" ]] || ledger finish "$n" >/dev/null 2>&1
    printf '%s\n' "$said" >&2
    die "the ledger refused r$n; nothing registered (after what it asks, dispatch again with --number $n)" "$rc"
  fi
  if [[ -z "$no_checks" ]]; then
    local -a bind=(checks bind "$n" --stdin)
    [[ -z "$why" ]] || bind+=(--why "$why")
    said=$(printf '%s' "$CHECKS_TEXT" | ledger "${bind[@]}" 2>&1) || {
      if [[ "$state" == queued ]]; then ledger queue drop "$n" >/dev/null 2>&1; else ledger finish "$n" >/dev/null 2>&1; fi
      die "the checks of r$n could not be bound, nothing registered: ${said##*$'\n'}"
    }
    ledger checks lane "$n" "$type/$model" >/dev/null 2>&1 || true
    # a source file with hidden checks does not stay beside the briefs: it takes the place of the sealed copy
    if [[ "$checks_src" != - && "$CHECKS_HIDDEN" != 0 && -d "$ctx_dir" ]]; then
      local src sha8
      src="$(cd "$(dirname "$checks_src")" && pwd -P)/$(basename "$checks_src")"
      sha8=$(printf '%s' "$CHECKS_TEXT" | sha_of | cut -c1-8)
      [[ "$src" != "$(cd "$ctx_dir" && pwd -P)"/* ]] || mv -f "$src" "$(profile_dir)/state/ccxp-sealed/job$n-checks-$sha8.json"
    fi
  fi

  mkdir -p "$ctx_dir" "$ledger.dispatch" || die "cannot write in $ctx_dir"
  printf '%s\n' "$brief" >"$brief_file"
  if [[ ! -e "$context_file" ]]; then
    {
      printf '# r%s %s\n\n' "$n" "$title"
      printf -- '- Repo: %s\n' "${slug:-none}${path:+ ($path)}"
      printf -- '- Brief: %s\n' "$brief_file"
      printf -- '- State: %s, %s\n\n' "$state" "$(date '+%Y-%m-%d %H:%M')"
      printf '## Goal\n\n%s\n\n## Done so far\n\n- nothing yet\n\n## Next\n\n- the job reads its brief and starts\n' "$goal"
    } >"$context_file"
  fi
  local prompt
  prompt=$(short_prompt "$n" "$title" "$brief_file")
  jq -n --arg t "$title" --arg ty "$type" --arg m "$model" --arg i "$isolation" --arg p "$prompt" --arg b "$brief_file" \
    --arg c "$context_file" --arg k "$class" --arg th "$thread" \
    '{title: $t, type: $ty, model: $m, isolation: $i, prompt: $p, brief: $b, context: $c, class: $k, thread: $th}' >"$ledger.dispatch/$n.json"

  case "$state" in
    dispatch) call_json dispatch "$n" "$title" "$type" "$model" "$isolation" "$prompt" "$brief_file" "$context_file" ;;
    queued)
      jq -n --argjson n "$n" --arg r "$reason" --arg b "$brief_file" --arg c "$context_file" --arg h "bash $HERE/dispatch.sh pop" \
        '{state: "queued", job: $n, reason: $r, brief: $b, context: $c, next: "when a job ends: \($h)"}' ;;
    detached)
      jq -n --argjson n "$n" --arg l "$(launch_line "$n" "$title" "$brief_file" "$model")" --arg b "$brief_file" --arg c "$context_file" \
        '{state: "detached", job: $n, launch: $l, brief: $b, context: $c}' ;;
  esac
}

# saved_call <ledger> <n> <title> <agent> <flags> <saved prompt>: type, model, isolation, brief and context of a registered job
saved_call() {
  local meta="$1.dispatch/$2.json"
  C_TYPE="" C_MODEL="" C_ISO=none C_BRIEF="$6" C_CONTEXT=""
  C_TYPE="${4%%/*}"; [[ "$4" == */* ]] && C_MODEL="${4##*/}"
  [[ ",$5," != *,repo-changing,* ]] || C_ISO=worktree
  if [[ -f "$meta" && "$(jq -r '.title' "$meta" 2>/dev/null)" == "$3" ]]; then
    C_ISO=$(jq -r '.isolation' "$meta")
    C_CONTEXT=$(jq -r '.context' "$meta")
    # the brief beside the context files, as long as it is the registered text
    local b; b=$(jq -r '.brief' "$meta")
    ! cmp -s "$b" "$6" || C_BRIEF="$b"
  fi
  [[ -n "$C_TYPE" ]] || C_TYPE=general-purpose
  [[ "$C_MODEL" =~ ^(haiku|sonnet|opus)$ ]] || C_MODEL=sonnet
}

dispatch_pop() {
  local checks_src="" no_checks="" why=""
  while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || die "$1 needs a value"
    case "$1" in
      --checks) checks_src="$2" ;;
      --no-checks) no_checks="$2" ;;
      --why) why="$2" ;;
      *) die "unknown option $1" ;;
    esac
    shift 2
  done
  local ledger first n title prompt agent flags
  ledger=$(ledger_file) || exit 2
  first=$(ledger queue list --json 2>/dev/null | jq -c '.[0] // empty')
  [[ -n "$first" ]] || die "the queue is empty" 3
  n=$(jq -r '.job' <<<"$first")
  local reason rc=0
  reason=$(gate "$n") || rc=$?
  [[ $rc -ne 10 ]] || die "$reason" 10
  prompt=$(jq -r '.prompt' <<<"$first")
  [[ -s "$prompt" ]] || die "r$n has no saved brief; drop it (ledger.sh queue drop $n) and dispatch again with --number $n" 4
  CHECKS_TEXT=""
  if [[ -n "$checks_src" ]]; then
    read_checks_source "$checks_src"
    need_why "$ledger" "$n" "$why"
  elif [[ -z "$no_checks" ]]; then
    [[ -f "$ledger.checks/$n.json" || -n "$(jq -r '.no_checks // ""' <<<"$first")" ]] \
      || die "r$n has no acceptance checks: dispatch.sh pop --checks <file|-> or --no-checks \"<why>\""
  fi
  local popped
  popped=$(ledger queue pop) || die "queue pop failed" 4
  n=$(jq -r '.job' <<<"$popped") title=$(jq -r '.title' <<<"$popped") agent=$(jq -r '.agent' <<<"$popped")
  flags=$(jq -r '.flags' <<<"$popped") prompt=$(jq -r '.prompt' <<<"$popped")
  if [[ -n "$checks_src" ]]; then
    printf '%s' "$CHECKS_TEXT" | ledger checks bind "$n" --stdin ${why:+--why "$why"} >/dev/null || die "r$n is started but its checks could not be bound"
  elif [[ -n "$no_checks" ]]; then
    ledger start "$n" "$title" --no-checks "$no_checks" >/dev/null 2>&1
  fi
  local thr
  thr=$(jq -r --arg t "$title" 'select(.title == $t) | .thread // ""' "$ledger.dispatch/$n.json" 2>/dev/null) || thr=""
  [[ -z "$thr" ]] || ledger start "$n" "$title" --thread "$thr" >/dev/null 2>&1 \
    || printf 'dispatch: r%s is started, but its thread %s could not be set\n' "$n" "$thr" >&2
  saved_call "$ledger" "$n" "$title" "$agent" "$flags" "$prompt"
  if [[ ",$flags," == *,detached,* ]]; then
    jq -n --argjson n "$n" --arg l "$(launch_line "$n" "$title" "$C_BRIEF" "$C_MODEL")" --arg b "$C_BRIEF" --arg c "$C_CONTEXT" \
      '{state: "detached", job: $n, launch: $l, brief: $b, context: $c}'
  else
    local text; text=$(short_prompt "$n" "$title" "$C_BRIEF")
    [[ "$(jq -r '.resumed // 0' <<<"$first")" == 0 ]] || text="$INTERRUPTED $text"
    call_json dispatch "$n" "$title" "$C_TYPE" "$C_MODEL" "$C_ISO" "$text" "$C_BRIEF" "$C_CONTEXT"
  fi
}

# the running row of <n> and its saved brief, checked; fills R_ROW and R_PROMPT
registered() { # <n> <ledger>
  R_ROW=$(row "$1" running)
  [[ -n "$R_ROW" ]] || die "r$1 is not in this session's ledger; dispatch it again with --number $1 (goal, checks, authorization)"
  R_PROMPT=$(jq -r '.prompt' <<<"$R_ROW")
  [[ -s "$R_PROMPT" ]] || die "r$1 has no saved brief: it cannot be resumed (ledger.sh finish $1)"
  [[ "$(sha_of <"$R_PROMPT")" == "$(jq -r '.sha' <<<"$R_ROW")" ]] \
    || die "the saved brief of r$1 changed since it was registered; ask the owner before running it"
}

dispatch_restart() {
  local n="${1:-}"; n="${n#[rj#]}"
  [[ $# -eq 1 && "$n" =~ ^[0-9]{1,9}$ ]] || die "usage: dispatch.sh restart <n>"
  n=$((10#$n))
  local ledger reason rc=0 title
  ledger=$(ledger_file) || exit 2
  registered "$n" "$ledger"
  reason=$(gate "$n") || rc=$?
  [[ $rc -ne 10 ]] || die "$reason" 10
  title=$(jq -r '.title' <<<"$R_ROW")
  saved_call "$ledger" "$n" "$title" "$(jq -r '.agent' <<<"$R_ROW")" "$(jq -r '.flags' <<<"$R_ROW")" "$R_PROMPT"
  ledger resumed "$n" >/dev/null || die "r$n could not be marked resumed"
  local prompt
  prompt="$INTERRUPTED $(short_prompt "$n" "$title" "$R_PROMPT")"
  call_json dispatch "$n" "$title" "$C_TYPE" "$C_MODEL" "$C_ISO" "$prompt" "$R_PROMPT" "$(jq -r '.context' <<<"$R_ROW")"
}

dispatch_requeue() {
  local n="${1:-}"; n="${n#[rj#]}"
  [[ $# -eq 1 && "$n" =~ ^[0-9]{1,9}$ ]] || die "usage: dispatch.sh requeue <n>"
  n=$((10#$n))
  local ledger said
  ledger=$(ledger_file) || exit 2
  registered "$n" "$ledger"
  # one move inside the ledger: nothing is finished first, so a refusal cannot lose the row or its brief
  said=$(ledger queue back "$n" 2>&1 >/dev/null) || die "r$n could not be queued and stays registered: ${said##*$'\n'}"
  jq -n --argjson n "$n" --arg h "bash $HERE/dispatch.sh pop" '{state: "queued", job: $n, next: "when a job ends: \($h)"}'
}

dispatch() {
  command -v jq >/dev/null 2>&1 || die "jq is needed"
  case "${1:-}" in
    pop) shift; dispatch_pop "$@" ;;
    restart) shift; dispatch_restart "$@" ;;
    requeue) shift; dispatch_requeue "$@" ;;
    new) shift; dispatch_new "$@" ;;
    -h | --help | help) sed -n '2,19p' "${BASH_SOURCE[0]}" ;;
    *) dispatch_new "$@" ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dispatch "$@"
fi
