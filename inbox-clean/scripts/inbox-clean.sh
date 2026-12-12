#!/usr/bin/env bash
# inbox-clean.sh <verb> ...   (T20261116-391393, routines part 3)
#
# Fact keeper for /inbox-clean. It never talks to Gmail: it validates the plan the model drew up, names the connector
# calls that plan may make, and keeps the undo note. A send-type operation is not reachable from any verb.
#
#   tools                              the connector tools the skill may call, with the capability each needs
#   check-tool <tool>                  exit 0 allowed; 4 never grantable (send, reply, forward, trash, spam, delete); 1 unknown
#   query [--window all|<N>h|<N>d|<N>m|<N>y]       the search_threads query; no --window = all (whole inbox, no date filter)
#   window [--cap N] [--now E] [--floor D] [--last A B COUNT]   next date window to search (calendar dates YYYY/MM/DD), newest first; see ic-window
#   coverage <windows-file> [--floor D]   windows log (A<TAB>B<TAB>count<TAB>ok|capped per line) -> coverage=complete|incomplete
#   plan [--dry-run] [--routine R] [--repo DIR] [--windows FILE [--floor D]]   TSV on stdin (thread_id, archive|label|draft, [label]) -> ordered calls
#   undo <file>                        the calls that reverse an undo note (archive, label); drafts are listed for hand removal
#   rules [--file F] validate|list|add|remove|match|export-gmail   owner inbox rules (T20261211-188420; see rules.py)
#     match: stdin TSV thread_id, from, to, subject, list_id -> `thread_id<TAB>rule<TAB>name`, pipe-able into `plan` (rule hits first)
#     plan also takes `thread_id<TAB>rule<TAB><name>` lines: the rule's label and archive come from the rules file only
#
# Capabilities (gmail.label, gmail.archive, gmail.draft) are checked only when --routine names a routine, and only
# from the machine-local profile file (run-routine.sh allowed). An interactive run has the user present and checks none.
# Undo notes: ${CCXP_INBOX_CLEAN_DIR:-<profile dir>/ccxp-inbox-clean}/undo-<epoch>-<pid>.tsv (action, thread id, label; never mail text).
# <profile dir> is $CCXP_PROFILE_DIR, else _session/profile-dir.sh (CLAUDE_CONFIG_DIR); the dir is created mode 700, notes mode 600.
# CCXP_INBOX_CLEAN_DIR is a test override only; no env var is needed.
# Rules file (owner addresses, so private): --file F, else $CCXP_INBOX_RULES_FILE, else <profile dir>/ccxp-inbox-rules.yml (mode 600).
set -euo pipefail

_IC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IC_DRAFT_LABEL="ccxp/draft-for-review"
IC_ARCHIVE_LABEL="ccxp/archived"

function ic-die() { echo "inbox-clean: $*" >&2; return "${IC_RC:-2}"; }

# tool<TAB>capability ('-' = read only)
function ic-tools() {
  printf '%s\t%s\n' \
    search_threads - get_thread - get_message - list_labels - \
    create_label gmail.label label_thread gmail.label \
    unlabel_thread gmail.archive create_draft gmail.draft
}

function ic-check-tool() {
  local tool="${1:?check-tool needs a tool name}"
  case "$tool" in
    send_message | reply | forward | trash_* | untrash_* | mark_*spam | unmark_*spam | delete_* | update_draft | update_message_labels | label_message | unlabel_message | apply_sensitive_*)
      echo "never-grantable $tool"; return 4 ;;
  esac
  if ic-tools | cut -f1 | grep -Fqx -- "$tool"; then echo "allowed $tool"; return 0; fi
  echo "unknown $tool"; return 1
}

# Default window is `all` (T20261210-341537): whole inbox, no date filter. A narrower window adds newer_than:<window>.
function ic-query() {
  local window="all"
  while [ $# -gt 0 ]; do
    case "$1" in
      --window) window="${2:?--window needs a value}"; shift 2 ;;
      *) ic-die "query: unknown argument '$1'"; return ;;
    esac
  done
  case "$window" in
    all) echo "in:inbox" ;;
    *)
      [[ "$window" =~ ^[1-9][0-9]*[hdmy]$ ]] || { ic-die "query: window must be all or <N>h|d|m|y, got '$window'"; return; }
      echo "in:inbox newer_than:$window" ;;
  esac
}

# Whole-inbox coverage by calendar-date windows (T20261211-580051, T20261211-240463). Gmail search_threads may return no
# nextPageToken, so the read step slices the inbox into `after:YYYY/MM/DD before:YYYY/MM/DD` windows, newest first.
# The Gmail MCP connector ignores epoch-second after:/before: values, so epoch never reaches a query; it stays internal
# (`--now`, the day arithmetic). Gmail reads date operators in the account's time zone and `before:` is exclusive, so a
# window is [A, B) in whole days and the next window ends exactly where this one starts: contiguous, no gap, no overlap.
# Stateless: pass the last window and its thread count, get the next window.
#   count >= cap  -> the window overflowed: retry its newest half (same B); at the minimum span (1 day) print `stuck`, exit 3
#   count <  cap  -> accept it; next window is [A - span, A); an empty window doubles the span (max 366 days)
#   B <= floor    -> `done` (the floor is the oldest date a Gmail inbox can hold; pass --floor YYYY/MM/DD of the oldest thread if known)
# The first window ends two UTC days after today, so mail from today still falls inside whatever the account's time zone is.
# Output: `window<TAB>A<TAB>B<TAB>query` | `done` | `stuck<TAB>A<TAB>B`
IC_FLOOR="2004/01/01"     # before Gmail existed
IC_MIN_SPAN=1             # days
IC_MAX_SPAN=366
IC_INIT_SPAN=30

# YYYY/MM/DD -> days since 1970-01-01 (proleptic Gregorian, UTC arithmetic, no date(1) so BSD and GNU agree); fails on a malformed or impossible date
function ic-date-days() {
  local s="${1:-}" y m d days back
  [[ "$s" =~ ^([0-9]{4})/([0-9]{2})/([0-9]{2})$ ]] || return 1
  y=$((10#${BASH_REMATCH[1]})); m=$((10#${BASH_REMATCH[2]})); d=$((10#${BASH_REMATCH[3]}))
  (( m >= 1 && m <= 12 && d >= 1 )) || return 1
  days="$(ic-ymd-days "$y" "$m" "$d")"
  back="$(ic-days-date "$days")"
  [ "$back" = "$s" ] || return 1      # round trip rejects 2026/02/30
  echo "$days"
}

function ic-ymd-days() {
  local y=$1 m=$2 d=$3 era yoe doy doe
  (( m <= 2 )) && y=$((y - 1))
  era=$(( (y >= 0 ? y : y - 399) / 400 )); yoe=$((y - era * 400))
  doy=$(( (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1 ))
  doe=$(( yoe * 365 + yoe / 4 - yoe / 100 + doy ))
  echo $(( era * 146097 + doe - 719468 ))
}

# days since 1970-01-01 -> YYYY/MM/DD
function ic-days-date() {
  local z=$(( $1 + 719468 )) era doe yoe y doy mp d m
  era=$(( (z >= 0 ? z : z - 146096) / 146097 )); doe=$((z - era * 146097))
  yoe=$(( (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365 )); y=$((yoe + era * 400))
  doy=$(( doe - (365 * yoe + yoe / 4 - yoe / 100) )); mp=$(( (5 * doy + 2) / 153 ))
  d=$(( doy - (153 * mp + 2) / 5 + 1 )); m=$(( mp < 10 ? mp + 3 : mp - 9 ))
  (( m <= 2 )) && y=$((y + 1))
  printf '%04d/%02d/%02d\n' "$y" "$m" "$d"
}

function ic-window() {
  local cap=100 now floor="$IC_FLOOR" a="" b="" count="" span A B v fl ad bd Ad Bd today
  now="$(date +%s)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --cap) cap="${2:?--cap needs a value}"; shift 2 ;;
      --now) now="${2:?--now needs an epoch}"; shift 2 ;;
      --floor) floor="${2:?--floor needs a date YYYY/MM/DD}"; shift 2 ;;
      --last) a="${2:?--last needs A B COUNT}"; b="${3:?--last needs A B COUNT}"; count="${4:?--last needs A B COUNT}"; shift 4 ;;
      *) ic-die "window: unknown argument '$1'"; return ;;
    esac
  done
  for v in "$cap" "$now" "$count"; do
    [[ -z "$v" || "$v" =~ ^(0|[1-9][0-9]*)$ ]] || { ic-die "window: plain decimal numbers only, got '$v'"; return; }
  done
  (( cap > 0 )) || { ic-die "window: --cap must be positive"; return; }
  fl="$(ic-date-days "$floor")" || { ic-die "window: --floor must be a date YYYY/MM/DD, got '$floor'"; return; }
  if [ -z "$a" ]; then
    today=$((now / 86400)); Bd=$((today + 2)); span=$IC_INIT_SPAN
  else
    ad="$(ic-date-days "$a")" && bd="$(ic-date-days "$b")" || { ic-die "window: --last needs dates YYYY/MM/DD"; return; }
    (( bd > ad )) || { ic-die "window: --last needs B after A"; return; }
    span=$((bd - ad))
    if (( count >= cap )); then
      if (( span <= IC_MIN_SPAN )); then printf 'stuck\t%s\t%s\n' "$a" "$b"; return 3; fi
      Bd=$bd; span=$((span / 2)); (( span >= IC_MIN_SPAN )) || span=$IC_MIN_SPAN
    else
      Bd=$ad
      if (( count == 0 )); then span=$((span * 2)); (( span <= IC_MAX_SPAN )) || span=$IC_MAX_SPAN; fi
    fi
  fi
  if (( Bd <= fl )); then echo done; return 0; fi
  Ad=$((Bd - span)); (( Ad >= fl )) || Ad=$fl
  A="$(ic-days-date "$Ad")"; B="$(ic-days-date "$Bd")"
  printf 'window\t%s\t%s\tin:inbox after:%s before:%s\n' "$A" "$B" "$A" "$B"
}

# coverage <file>: lines `A<TAB>B<TAB>count<TAB>ok|capped` (dates YYYY/MM/DD), newest first. Complete = every window ok, each B equal to the
# previous window's A (no gap), and the last A at or before the floor (--floor YYYY/MM/DD, default the Gmail floor).
function ic-coverage() {
  local file="${1:?coverage needs a windows file}" floor="$IC_FLOOR" a b count st prev="" n=0 total=0 last="" extra="" fl
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --floor) floor="${2:?--floor needs a date YYYY/MM/DD}"; shift 2 ;;
      *) ic-die "coverage: unknown argument '$1'"; return ;;
    esac
  done
  fl="$(ic-date-days "$floor")" || { ic-die "coverage: --floor must be a date YYYY/MM/DD, got '$floor'"; return; }
  [ -r "$file" ] || { IC_RC=3 ic-die "cannot read $file"; return; }
  # validate every line before judging any: the windows file is copied beside the undo note, so it may hold dates, a count and ok|capped only
  while IFS=$'\t' read -r a b count st extra || [ -n "${a:-}" ]; do
    [ -n "$a" ] || continue
    [[ "$count" =~ ^(0|[1-9][0-9]*)$ && "${st:-}" =~ ^(ok|capped)$ && -z "${extra:-}" ]] \
      && ic-date-days "$a" >/dev/null && ic-date-days "$b" >/dev/null \
      || { IC_RC=4 ic-die "bad windows line"; return; }
  done <"$file"
  while IFS=$'\t' read -r a b count st extra || [ -n "${a:-}" ]; do
    [ -n "$a" ] || continue
    n=$((n + 1)); total=$((total + count))
    if [ "$st" != ok ]; then echo "coverage=incomplete reason=window-$a-$b-$st windows=$n threads=$total"; return 1; fi
    if [ -n "$prev" ] && [ "$b" != "$prev" ]; then echo "coverage=incomplete reason=gap-before-$b windows=$n threads=$total"; return 1; fi
    prev="$a"; last="$a"
  done <"$file"
  (( n > 0 )) || { echo "coverage=incomplete reason=no-windows windows=0 threads=0"; return 1; }
  if (( $(ic-date-days "$last") > fl )); then echo "coverage=incomplete reason=stopped-at-$last windows=$n threads=$total"; return 1; fi
  echo "coverage=complete windows=$n threads=$total"
}

# The profile dir: $CCXP_PROFILE_DIR, else _session/profile-dir.sh. Empty when neither resolves (callers must not guess).
function ic-profile-dir() {
  local d="${CCXP_PROFILE_DIR:-}"
  if [ -z "$d" ] && [ -r "$_IC_DIR/../../_session/profile-dir.sh" ]; then
    # shellcheck source=/dev/null
    . "$_IC_DIR/../../_session/profile-dir.sh"; d="${CCXP_PROFILE_DIR:-}"
  fi
  printf '%s' "$d"
}

# rules <verb> ...: all rule logic lives in rules.py (PyYAML); the caller passes the default file in the profile dir.
function ic-rules() {
  local pd default=()
  pd="$(ic-profile-dir)"
  [ -z "$pd" ] || default=(--default-file "$pd/ccxp-inbox-rules.yml")
  python3 -I "$_IC_DIR/rules.py" ${default[@]+"${default[@]}"} "$@"
}

function ic-plan() {
  local dry=0 routine="" repo="." profile_dir line n=0 k=0 tid action arg cap windows="" cov="" floor_arg=() rc=0 rules_file=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1; shift ;;
      --routine) routine="${2:?--routine needs a name}"; shift 2 ;;
      --repo) repo="${2:?--repo needs a dir}"; shift 2 ;;
      --windows) windows="${2:?--windows needs a file}"; shift 2 ;;
      --floor) floor_arg=(--floor "${2:?--floor needs a date YYYY/MM/DD}"); shift 2 ;;
      --rules) rules_file=(--file "${2:?--rules needs a file}"); shift 2 ;;
      *) ic-die "plan: unknown argument '$1'"; return ;;
    esac
  done
  [ "${CCXP_CRON_MODE:-}" != 1 ] || [ -n "$routine" ] || { IC_RC=5 ic-die "unattended run (CCXP_CRON_MODE=1) needs --routine"; return; }
  local -a labels=() archives=() drafts=() undo=() rulehits=()
  local has_label=" " seen_cap=" " seen_tid=" "   # space-delimited sets (no bash 4 associative arrays: stock macOS bash is 3.2)
  while IFS=$'\t' read -r tid action arg || [ -n "${tid:-}" ]; do
    n=$((n + 1))
    [ -n "$tid" ] || continue
    [[ "$tid" =~ ^[0-9a-f]{6,32}$ ]] || { IC_RC=4 ic-die "line $n: bad thread id"; return; }
    # a thread seen in two adjacent windows is planned once (first line wins)
    [[ "$seen_tid" == *" $tid "* ]] && continue
    seen_tid="$seen_tid$tid "
    k=$((k + 1))
    case "$action" in
      label)
        # only the skill's own ccxp/ namespace: system labels (INBOX, TRASH, SPAM, CATEGORY_*, any case) can never match
        [[ "${arg:-}" =~ ^ccxp/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$ ]] || { IC_RC=4 ic-die "line $n: label must be ccxp/<name>"; return; }
        labels+=("$tid"$'\t'"$arg"); has_label="$has_label$tid "; seen_cap="$seen_cap""gmail.label " ;;
      archive) archives+=("$tid"); seen_cap="$seen_cap""gmail.archive " ;;
      draft) drafts+=("$tid"); seen_cap="$seen_cap""gmail.draft gmail.label " ;;
      rule)
        # an owner rule: the label and archive come from the rules file, never from the plan line
        [[ "${arg:-}" =~ ^[a-z0-9][a-z0-9_-]{0,63}$ ]] || { IC_RC=4 ic-die "line $n: bad rule name"; return; }
        rulehits+=("$tid"$'\t'"$arg") ;;
      *) IC_RC=4 ic-die "line $n: action '$action' is not one of archive|label|draft|rule"; return ;;
    esac
  done
  (( k > 0 )) || { IC_RC=3 ic-die "empty plan"; return; }
  local -a owner_labels=()
  local owner_labels_set=$'\n'
  local rule_line="" ex entry ract rlab rnames
  if (( ${#rulehits[@]} > 0 )); then
    rnames="$(printf '%s\n' "${rulehits[@]}" | cut -f2 | sort -u)"
    ex="$(printf '%s\n' "$rnames" | ic-rules ${rules_file[@]+"${rules_file[@]}"} expand)" || { IC_RC=4 ic-die "rule lookup failed (unknown rule name or invalid rules file)"; return; }
    ex=$'\n'"$ex"$'\n'
    for line in "${rulehits[@]}"; do
      IFS=$'\t' read -r tid arg <<<"$line"
      entry="${ex#*$'\n'"$arg"$'\t'}"; entry="${entry%%$'\n'*}"
      ract="${entry%%$'\t'*}"; rlab="${entry#*$'\t'}"
      case "$ract" in label | label+archive)
        labels+=("$tid"$'\t'"$rlab"); has_label="$has_label$tid "; seen_cap="$seen_cap""gmail.label "
        [[ "$rlab" == ccxp/* || "$owner_labels_set" == *$'\n'"$rlab"$'\n'* ]] || { owner_labels+=("$rlab"); owner_labels_set="$owner_labels_set"$'\n'"$rlab"$'\n'; } ;;
      esac
      case "$ract" in archive | label+archive) archives+=("$tid"); seen_cap="$seen_cap""gmail.archive " ;; esac
    done
    # report counts per rule name only, never an address
    rule_line="rules=$(printf '%s\n' "${rulehits[@]}" | cut -f2 | sort | uniq -c | awk '{printf "%s%s:%s", (NR>1?",":""), $2, $1}')"
  fi
  # an archived thread keeps a label so it stays findable
  for tid in ${archives[@]+"${archives[@]}"}; do [[ "$has_label" == *" $tid "* ]] || { labels+=("$tid"$'\t'"$IC_ARCHIVE_LABEL"); seen_cap="$seen_cap""gmail.label "; }; done
  if [ -n "$routine" ]; then
    local runner="$_IC_DIR/../../routine/scripts/run-routine.sh"
    for cap in $(tr ' ' '\n' <<<"$seen_cap" | sort -u); do
      bash "$runner" --repo "$repo" allowed "$routine" "$cap" || { IC_RC=5 ic-die "routine '$routine' lacks $cap (profile file only)"; return; }
    done
  fi
  if [ -n "$windows" ]; then   # an incomplete walk (exit 1) is reported, not refused; a bad or unreadable file stops the plan
    cov="$(ic-coverage "$windows" ${floor_arg[@]+"${floor_arg[@]}"})" || rc=$?
    (( rc <= 1 )) || return "$rc"
  fi
  local pfx=""; (( dry )) && pfx="DRY-RUN "
  local -a calls=()
  for rlab in ${owner_labels[@]+"${owner_labels[@]}"}; do calls+=("${pfx}create_label"$'\t-\t'"$rlab"); done   # a no-op when list_labels already shows it
  for line in ${labels[@]+"${labels[@]}"}; do
    IFS=$'\t' read -r tid arg <<<"$line"
    calls+=("${pfx}label_thread"$'\t'"$tid"$'\t'"$arg"); undo+=("label"$'\t'"$tid"$'\t'"$arg")
  done
  for tid in ${archives[@]+"${archives[@]}"}; do
    calls+=("${pfx}unlabel_thread"$'\t'"$tid"$'\tINBOX'); undo+=("archive"$'\t'"$tid"$'\tINBOX')
  done
  for tid in ${drafts[@]+"${drafts[@]}"}; do
    calls+=("${pfx}create_draft"$'\t'"$tid"$'\t-' "${pfx}label_thread"$'\t'"$tid"$'\t'"$IC_DRAFT_LABEL")
    undo+=("draft"$'\t'"$tid"$'\t'"$IC_DRAFT_LABEL")
  done
  if (( ! dry )); then
    # the undo note is written before any call is printed: no note, no call
    profile_dir="${CCXP_INBOX_CLEAN_DIR:-}"
    if [ -z "$profile_dir" ]; then
      profile_dir="$(ic-profile-dir)"
      [ -z "$profile_dir" ] || profile_dir="$profile_dir/ccxp-inbox-clean"
    fi
    [ -n "$profile_dir" ] || { IC_RC=3 ic-die "no profile dir; make no call without an undo note"; return; }
    umask 077
    mkdir -p "$profile_dir"
    chmod 700 "$profile_dir"
    local file; file="$profile_dir/undo-$(date +%s)-$$.tsv"
    printf '%s\n' "${undo[@]}" >"$file"
    chmod 600 "$file"
    echo "undo=$file"
    if [ -n "$windows" ]; then
      cp "$windows" "${file%.tsv}.windows.tsv"; chmod 600 "${file%.tsv}.windows.tsv"   # window bounds and counts only
      echo "windows=${file%.tsv}.windows.tsv"
    fi
  fi
  [ -z "$cov" ] || echo "$cov"
  [ -z "$rule_line" ] || echo "$rule_line"
  printf '%s\n' "${calls[@]}"
}

function ic-undo() {
  local file="${1:?undo needs a file}" action tid label out="" owner=""
  [ -r "$file" ] || { IC_RC=3 ic-die "cannot read $file"; return; }
  while IFS=$'\t' read -r action tid label; do
    [[ "$tid" =~ ^[0-9a-f]{6,32}$ ]] || { IC_RC=4 ic-die "bad undo line"; return; }
    if ! [[ "$label" =~ ^(ccxp/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*|INBOX)$ ]]; then
      # an owner rule label (rules.py decides what is allowed; system labels never are)
      [ "$action" = label ] || { IC_RC=4 ic-die "bad undo line"; return; }
      owner+="$label"$'\n'
    fi
    case "$action" in
      archive) out+="label_thread"$'\t'"$tid"$'\t'"$label"$'\n' ;;
      label) out+="unlabel_thread"$'\t'"$tid"$'\t'"$label"$'\n' ;;
      draft) out+="MANUAL"$'\t'"$tid"$'\t'"remove the draft by hand (no delete call is made)"$'\n' ;;
      *) IC_RC=4 ic-die "bad undo line"; return ;;
    esac
  done <"$file"
  if [ -n "$owner" ]; then printf '%s' "$owner" | ic-rules check-labels || { IC_RC=4 ic-die "bad undo line"; return; }; fi
  printf '%s' "$out"   # printed only after every line validated
}

function inbox-clean() {
  local verb="${1:-}"
  [ $# -eq 0 ] || shift
  case "$verb" in
    tools) ic-tools ;;
    check-tool) ic-check-tool "$@" ;;
    query) ic-query "$@" ;;
    window) ic-window "$@" ;;
    coverage) ic-coverage "$@" ;;
    plan) ic-plan "$@" ;;
    undo) ic-undo "$@" ;;
    rules) ic-rules "$@" ;;
    *) echo "usage: inbox-clean.sh tools|check-tool|query|window|coverage|plan|undo|rules ..." >&2; return 2 ;;
  esac
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  inbox-clean "$@"
fi
