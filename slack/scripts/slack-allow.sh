#!/usr/bin/env bash
# slack-allow.sh - internal-channel whitelist for `--channel <name>` (decision d100).
#
# Sourceable. `slack-channel-allowed <name>` returns:
#   0  allowed        1  refused (not listed)        2  config malformed (fails closed)
#
# Config (owner-edited, outside the repo, one entry per line):
#   SLACK_CHANNELS_FILE, else <profile>/slack-channels.allow
#   - a channel name, with or without a leading '#', matched case-insensitively
#   - "# text" (hash + space) and blank lines are comments
#   - a missing file falls back to the shipped default list below
#   - any other line makes the whole file malformed: every named channel is refused
# No `--channel` (the default webhook) is never gated; the caller skips this check.

# Shipped default: d100's three channels, plus `dev`, the alias the autopilot
# notifier and the ritual fallback wrapper post through.
SLACK_ALLOW_DEFAULTS=(claude-notification slack-automation-alerts synxdb-cloud dev)

slack-allow-file() {
  if [[ -n "${SLACK_CHANNELS_FILE:-}" ]]; then
    printf '%s' "$SLACK_CHANNELS_FILE"
  elif [[ -n "${CCXP_PROFILE_DIR:-}" ]]; then
    printf '%s/slack-channels.allow' "$CCXP_PROFILE_DIR"
  fi
}

slack-channel-allowed() {
  local name file line entry
  name=$(printf '%s' "${1#\#}" | tr '[:upper:]' '[:lower:]')
  file=$(slack-allow-file)
  if [[ -z "$file" || ! -e "$file" ]]; then
    for entry in "${SLACK_ALLOW_DEFAULTS[@]}"; do
      [[ "$entry" == "$name" ]] && return 0
    done
    return 1
  fi
  [[ -f "$file" && -r "$file" ]] || return 2
  local found=1
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == "#" || "$line" == "# "* ]] && continue
    [[ "$line" =~ ^#?[A-Za-z0-9_-]+$ ]] || return 2
    entry=$(printf '%s' "${line#\#}" | tr '[:upper:]' '[:lower:]')
    [[ "$entry" == "$name" ]] && found=0
  done < "$file"
  return "$found"
}

# slack-channel-gate <name>: prints the refusal and returns nonzero unless allowed.
slack-channel-gate() {
  local rc=0
  slack-channel-allowed "$1" || rc=$?
  case "$rc" in
    0) return 0 ;;
    2) echo "Error: Slack channel whitelist $(slack-allow-file) is malformed; refusing --channel $1 (fix or remove the file)." >&2 ;;
    *) echo "Error: --channel $1 is not on the Slack whitelist (decision d100: internal channels only). Only the owner adds channels, by editing $(slack-allow-file)." >&2 ;;
  esac
  return 1
}
