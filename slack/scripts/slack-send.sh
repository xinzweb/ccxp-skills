#!/usr/bin/env bash
# slack-send.sh - Send a Slack notification from the command line
#
# Usage:
#   slack-send.sh "hello world"
#   slack-send.sh --message-file FILE      (- reads stdin: for text somebody else wrote, which
#                                           must never stand on a command line)
#   slack-send.sh --product NAME --version VER --status STATUS
#
#   slack-send.sh --channel NAME "hello"   (uses SLACK_WEBHOOK_URL_<NAME>)
#
# Environment / .env resolution (in order, first wins):
#   1. SLACK_WEBHOOK_URL already exported in the environment
#   2. <profile>/.env  (machine-global, recommended; the legacy ~/.claude/.env is read too)
#   3. $(pwd)/.env     (consumer repo's env, for back-compat)
# An .env file is read as KEY=value lines and never run: no commands, no expansion but $HOME.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/slack-notify.sh"
# Active profile dir (CCXP_PROFILE_DIR), see _session/profile-dir.sh.
# shellcheck source=/dev/null
[[ -r "${SCRIPT_DIR}/../../_session/profile-dir.sh" ]] && source "${SCRIPT_DIR}/../../_session/profile-dir.sh"

# --channel NAME: select SLACK_WEBHOOK_URL_<NAME_UPPERCASED> (resolved AFTER .env is loaded,
# so a webhook that lives only in <profile>/.env works — a shell-side
# SLACK_WEBHOOK_URL="$SLACK_WEBHOOK_URL_FOO" prefix expands before the script loads .env).
CHANNEL=""
MESSAGE_FILE=""
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --channel)
      if [[ $# -lt 2 || ! "$2" =~ ^[A-Za-z0-9_-]+$ ]]; then
        echo "Error: --channel needs a name made of letters, digits, '-' or '_'." >&2
        exit 1
      fi
      CHANNEL="$2"; shift 2 ;;
    --message-file)
      if [[ $# -lt 2 || -z "$2" || -n "$MESSAGE_FILE" ]]; then
        echo "Error: --message-file needs one file, or - for stdin." >&2
        exit 1
      fi
      MESSAGE_FILE="$2"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- ${ARGS[@]+"${ARGS[@]}"}

CHANNEL_VAR=""
if [[ -n "$CHANNEL" ]]; then
  # shellcheck source=/dev/null
  source "${SCRIPT_DIR}/slack-allow.sh"
  slack-channel-gate "$CHANNEL" || exit 1
  CHANNEL_VAR="SLACK_WEBHOOK_URL_$(printf '%s' "$CHANNEL" | tr '[:lower:]-' '[:upper:]_')"
fi

# Load .env (skip in BATS to keep tests hermetic, unless SLACK_ENV_FILE is given).
need_env() {
  if [[ -n "$CHANNEL_VAR" ]]; then [[ -z "${!CHANNEL_VAR:-}" ]]; else [[ -z "${SLACK_WEBHOOK_URL:-}" ]]; fi
}
if need_env && { [[ -z "${BATS_TEST_TMPDIR:-}" ]] || [[ -n "${SLACK_ENV_FILE:-}" ]]; }; then
  ENV_CANDIDATES=()
  [[ -n "${SLACK_ENV_FILE:-}" ]] && ENV_CANDIDATES+=("$SLACK_ENV_FILE")
  if declare -F ccxp_env_files >/dev/null 2>&1; then
    while IFS= read -r ENV_FILE; do ENV_CANDIDATES+=("$ENV_FILE"); done < <(ccxp_env_files)
  fi
  ENV_CANDIDATES+=("$(pwd)/.env")
  # only the webhook asked for is taken, and as data: a repo's .env is never run
  WANTED="${CHANNEL_VAR:-SLACK_WEBHOOK_URL}"
  for ENV_FILE in "${ENV_CANDIDATES[@]}"; do
    if [[ -f "$ENV_FILE" ]] && VALUE="$(ccxp_env_value "$ENV_FILE" "$WANTED")" && [[ -n "$VALUE" ]]; then
      printf -v "$WANTED" '%s' "$VALUE"
      break
    fi
  done
fi
if [[ -n "$CHANNEL_VAR" ]]; then
  if [[ -z "${!CHANNEL_VAR:-}" ]]; then
    echo "Error: $CHANNEL_VAR is not set (needed for --channel $CHANNEL)." >&2
    exit 1
  fi
  SLACK_WEBHOOK_URL="${!CHANNEL_VAR}"
  export SLACK_WEBHOOK_URL
fi

slack-send-usage() {
  cat <<EOF
Usage:
  $0 <message>                                     Send a plain text message
  $0 --message-file <file | ->                     Send the text of a file, or of stdin
  $0 --product NAME --version VER --status STATUS  Send a build notification

Options:
  --product   Product name (e.g., "AcmeWidget4 Lightning")
  --version   Version string (e.g., "4.4.0")
  --status    Build status: success or failure
  --details   Optional details text
  --duration  Optional build duration

Examples:
  $0 "PR #4 is ready to merge"
  $0 --product "AcmeWidget4" --version "4.4.0" --status success --details "8 RPMs built"
EOF
}

if [[ -n "$MESSAGE_FILE" ]]; then
  if [[ $# -gt 0 ]]; then
    echo "Error: --message-file takes the whole message; nothing else beside --channel." >&2
    exit 1
  fi
  if [[ "$MESSAGE_FILE" == - ]]; then
    MESSAGE=$(cat)
  elif [[ -f "$MESSAGE_FILE" ]]; then
    MESSAGE=$(cat -- "$MESSAGE_FILE")
  else
    echo "Error: no such file: $MESSAGE_FILE" >&2
    exit 1
  fi
  if [[ -z "$MESSAGE" ]]; then
    echo "Error: the message is empty." >&2
    exit 1
  fi
elif [[ $# -eq 0 ]]; then
  slack-send-usage
  exit 1
fi

if [[ -z "${SLACK_WEBHOOK_URL:-}" ]]; then
  echo "Error: SLACK_WEBHOOK_URL is not set." >&2
  echo "Set it in ${CCXP_PROFILE_DIR:-<profile>}/.env, the consumer repo's .env, or export it." >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "Error: jq is required but not installed." >&2
  exit 1
fi

# Build notification mode: first arg starts with --
if [[ -z "$MESSAGE_FILE" && "$1" == --* ]]; then
  PRODUCT="" VERSION="" STATUS="" DETAILS="" DURATION=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --product)  PRODUCT="$2";  shift 2 ;;
      --version)  VERSION="$2";  shift 2 ;;
      --status)   STATUS="$2";   shift 2 ;;
      --details)  DETAILS="$2";  shift 2 ;;
      --duration) DURATION="$2"; shift 2 ;;
      --help|-h)  slack-send-usage; exit 0 ;;
      *)          echo "Unknown option: $1" >&2; exit 1 ;;
    esac
  done
  if [[ -z "$PRODUCT" || -z "$VERSION" || -z "$STATUS" ]]; then
    echo "Error: --product, --version, and --status are required" >&2
    slack-send-usage
    exit 1
  fi
  slack-notify-build "$PRODUCT" "$VERSION" "$STATUS" "$DETAILS" "$DURATION"
else
  # Plain text mode: the file's text, else all args joined
  [[ -n "$MESSAGE_FILE" ]] || MESSAGE="$*"
  # Build the JSON with jq so newlines, quotes, tabs and backslashes are
  # encoded correctly. Hand-rolled escaping left raw newlines in the payload,
  # which is invalid JSON and made Slack collapse multi-line messages.
  PAYLOAD=$(jq -n --arg text "$MESSAGE" '{text: $text}')
  slack-notify "$PAYLOAD"
fi
