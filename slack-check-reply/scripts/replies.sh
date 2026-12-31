#!/usr/bin/env bash
# replies.sh — which Slack replies are orders (T20261230-292643). Only the configured owner's own
# replies are; everybody else's, a bot's or an app's are shown, never obeyed, and a reply already
# worked is not an order again. A note a session posts through the owner's own account (Slack MCP)
# ends with `(session post)` and is never an order, on any machine. Reads nothing from Slack and posts
# nothing.
#
#   replies.sh owner                  the configured owner id; exit 3 and how to set it when unset
#   replies.sh sort <channel_id>      stdin: `_slack/webapi.sh thread-replies` JSON (the parent is left
#                                     out), or TSV `ts<TAB>user_id<TAB>text`, one reply per line (MCP reads)
#                                     stdout: `order|shown|handled<TAB>ts<TAB>user<TAB>text`, plus one
#                                     `note<TAB>...` line when no owner id is configured
#   replies.sh mark <channel_id> <ts>...   record replies as handled (also a session's own posts)
#   replies.sh parent                 stdin: `webapi.sh find-by-text` JSON; prints the newest ts written
#                                     by the owner or a bot (any, with no id configured); exit 3 none
# Exit: 0 ok, 2 usage, 3 see above, 4 the input is not a thread that was read.
# Owner id: SLACK_OWNER_USER_ID, exported or in the profile .env; never from a repo's .env.
# Handled record: $SLACK_HANDLED_FILE, else <profile>/state/slack-handled.tsv (all clones share it).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$HERE/../../_session/profile-dir.sh"

SESSION_POST='\(session post\)[_*[:space:];]*($|Sent using)'
HOWTO="set SLACK_OWNER_USER_ID=<your Slack member ID> in $CCXP_PROFILE_DIR/.env (Slack: your profile, then Copy member ID)"

usage() { echo "usage: replies.sh owner | sort <channel_id> | mark <channel_id> <ts>... | parent" >&2; exit 2; }

# owner_id: prints the configured id, returns 1 when there is none or it is not a member id.
owner_id() {
  local id="${SLACK_OWNER_USER_ID:-}" f
  if [ -z "$id" ]; then
    while IFS= read -r f; do
      [ -f "$f" ] || continue
      # read the one line; the file is not sourced
      id="$(sed -nE "s/^[[:space:]]*(export[[:space:]]+)?SLACK_OWNER_USER_ID=[\"']?([A-Z0-9]+).*/\2/p" "$f" | tail -n 1)"
      [ -n "$id" ] && break
    done < <(ccxp_env_files)
  fi
  [[ "$id" =~ ^[UW][A-Z0-9]{6,}$ ]] || return 1
  printf '%s\n' "$id"
}

handled_file() { printf '%s\n' "${SLACK_HANDLED_FILE:-$CCXP_PROFILE_DIR/state/slack-handled.tsv}"; }

is_handled() { grep -qxF -- "$1"$'\t'"$2" "$(handled_file)" 2>/dev/null; }

sort_replies() {
  local channel="$1" input rows owner kind ts user bot text
  input="$(cat)"
  # rows: ts, user (or the bot id), 1 when a bot or app wrote it, text
  if [[ "$input" =~ ^[[:space:]]*\{ ]]; then
    rows="$(jq -er 'if .ok == true then . else error("not read") end
      | .messages | to_entries[]
      | select((.key == 0 and ((.value.thread_ts // .value.ts) == .value.ts)) | not) | .value
      | [.ts, (.user // .bot_id // "-"),
         (if .bot_id != null or (.subtype != null and .subtype != "thread_broadcast" and .subtype != "file_share") then "1" else "0" end),
         ((.text // "") | gsub("[\r\n\t]+"; " "))] | @tsv' <<<"$input" 2>/dev/null)" || {
      [ "$(jq -r '.ok == true and ((.messages | length) <= 1)' <<<"$input" 2>/dev/null)" = true ] \
        || { echo "replies.sh: the thread was not read" >&2; exit 4; }
      rows=""; }
  else
    rows="$(awk -F'\t' 'NF >= 3 { text = $3; for (i = 4; i <= NF; i++) text = text " " $i; printf "%s\t%s\t0\t%s\n", $1, ($2 == "" ? "-" : $2), text }' <<<"$input")"
  fi
  owner="$(owner_id)" || { owner=""; printf 'note\tno reply is an order: %s\n' "$HOWTO"; }
  while IFS=$'\t' read -r ts user bot text; do
    [ -n "$ts" ] || continue
    if is_handled "$channel" "$ts"; then kind=handled
    elif [ -n "$owner" ] && [ "$user" = "$owner" ] && [ "$bot" = 0 ] && ! [[ "$text" =~ $SESSION_POST ]]; then kind=order
    else kind=shown
    fi
    printf '%s\t%s\t%s\t%s\n' "$kind" "$ts" "$user" "$text"
  done <<<"$rows"
}

mark() {
  local channel="$1" ts file
  shift
  file="$(handled_file)"
  mkdir -p "$(dirname "$file")" || exit 1
  for ts in "$@"; do
    [[ "$ts" =~ ^[0-9]+(\.[0-9]+)?$ ]] || usage
    is_handled "$channel" "$ts" || printf '%s\t%s\n' "$channel" "$ts" >> "$file" || exit 1
  done
}

parent() {
  local owner ts
  owner="$(owner_id)" || owner=""
  ts="$(jq -er --arg o "$owner" 'if type == "array" then . else error("not a list") end
    | [.[] | select($o == "" or .bot_id != null or .user == $o) | .ts][0] // ""' 2>/dev/null)" \
    || { echo "replies.sh: the search was not read" >&2; exit 4; }
  [ -n "$ts" ] || exit 3
  printf '%s\n' "$ts"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  owner) [ $# -eq 0 ] || usage; owner_id || { echo "$HOWTO" >&2; exit 3; } ;;
  sort) [ $# -eq 1 ] || usage; sort_replies "$1" ;;
  mark) [ $# -ge 2 ] || usage; mark "$@" ;;
  parent) [ $# -eq 0 ] || usage; parent ;;
  *) usage ;;
esac
