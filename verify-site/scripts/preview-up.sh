#!/usr/bin/env bash
#
# preview-up.sh — build the site, start a local preview server, wait until it responds.
#
# Writes <VERIFY_SITE_TMP or /tmp>/verify-site.env with PID, URL and LOG_FILE so downstream scripts
# and preview-down.sh can find the running server.
#
# Auto-detects Astro / Next / Vite projects, or reads .verify-site.json if present.
# Never reports somebody else's server as this preview: it refuses when the URL's port already has a
# listener, and when the server it started is gone although the URL answers.
#
# Env (tests): VERIFY_SITE_PROBE <host> <port> overrides the "is something listening" probe.
set -euo pipefail
# Scratch dir for the env file, results and logs; override for hermetic runs.
VS_TMP="${VERIFY_SITE_TMP:-/tmp}"

ENV_FILE="${VS_TMP}/verify-site.env"
LOG_FILE="${VS_TMP}/verify-site-preview.log"

if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE" 2>/dev/null || true
  if [ -n "${PREVIEW_PID:-}" ] && kill -0 "$PREVIEW_PID" 2>/dev/null; then
    echo "error: a preview of another run is up (pid $PREVIEW_PID) in $VS_TMP: stop it with preview-down.sh, or give this run its own VERIFY_SITE_TMP." >&2
    exit 3
  fi
  rm -f "$ENV_FILE"
fi

BUILD=""
START=""
URL=""
READY="/"

if [ -f .verify-site.json ]; then
  READY=$(jq -r '.preview.ready_path // "/"' .verify-site.json)
  BUILD=$(jq -r '.preview.build // empty' .verify-site.json)
  START=$(jq -r '.preview.start // empty' .verify-site.json)
  URL=$(jq -r '.preview.url // empty' .verify-site.json)
fi

if [ -z "$BUILD" ] || [ -z "$START" ] || [ -z "$URL" ]; then
  if ls astro.config.* >/dev/null 2>&1; then
    BUILD="${BUILD:-npm run build}"
    START="${START:-npm run preview -- --host 127.0.0.1 --port 4321}"
    URL="${URL:-http://127.0.0.1:4321}"
  elif ls next.config.* >/dev/null 2>&1; then
    BUILD="${BUILD:-npm run build}"
    START="${START:-npm run start -- -p 3000}"
    URL="${URL:-http://127.0.0.1:3000}"
  elif ls vite.config.* >/dev/null 2>&1; then
    BUILD="${BUILD:-npm run build}"
    START="${START:-npm run preview -- --host 127.0.0.1 --port 4173}"
    URL="${URL:-http://127.0.0.1:4173}"
  else
    echo "error: could not auto-detect framework. Create .verify-site.json with preview.build/start/url." >&2
    exit 2
  fi
fi

echo "Building..."
bash -c "$BUILD" 2>&1 | tail -5

# listening <host> <port>: something accepts connections there.
listening() {
  if [ -n "${VERIFY_SITE_PROBE:-}" ]; then "$VERIFY_SITE_PROBE" "$1" "$2"; return; fi
  (exec 9<>"/dev/tcp/$1/$2") 2>/dev/null
}
[[ "$URL" =~ ^(https?)://(\[[^]]+\]|[^/:]+)(:([0-9]+))? ]] || { echo "error: preview.url is not an http(s) URL: $URL" >&2; exit 2; }
HOST="${BASH_REMATCH[2]#[}"; HOST="${HOST%]}"
PORT="${BASH_REMATCH[4]}"
[ -n "$PORT" ] || { PORT=80; [ "${BASH_REMATCH[1]}" = http ] || PORT=443; }
# One verify-site run per port: two that start together would both find it free, and one would then
# check the other's site. The lock is a link whose target is the pid of its holder.
LOCK="${VERIFY_SITE_LOCKS:-/tmp}/verify-site-port-$PORT.lock"
held() { # refuse when a live process holds the lock
  local holder
  holder="$(readlink "$LOCK" 2>/dev/null || true)"
  [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null || return 0
  echo "error: another verify-site run (pid $holder) holds port $PORT. Wait for it, or set preview.url and preview.start to a free port." >&2
  exit 3
}
if ! ln -sn "$$" "$LOCK" 2>/dev/null; then
  held
  # a dead run's lock: only the run that can make this folder may replace it
  mkdir "$LOCK.reclaim" 2>/dev/null || { echo "error: another run is taking over port $PORT. If none is, remove $LOCK.reclaim." >&2; exit 3; }
  trap 'rmdir "$LOCK.reclaim"' EXIT
  held
  rm -f "$LOCK"
  ln -sn "$$" "$LOCK" || { echo "error: cannot lock port $PORT ($LOCK)." >&2; exit 3; }
  rmdir "$LOCK.reclaim"
fi
unlock() { rm -f "$LOCK"; }
trap unlock EXIT

if listening "$HOST" "$PORT"; then
  echo "error: something already listens on $HOST:$PORT, so a check there would look at another site. Stop it, or set preview.url and preview.start to a free port." >&2
  exit 3
fi

echo "Starting preview server..."
: > "$LOG_FILE"
bash -c "$START" >>"$LOG_FILE" 2>&1 &
PREVIEW_PID=$!

printf 'PREVIEW_PID=%q\nURL=%q\nLOG_FILE=%q\nLOCK=%q\n' "$PREVIEW_PID" "$URL" "$LOG_FILE" "$LOCK" > "$ENV_FILE"

# wait up to 60s for the server to answer
echo "Waiting for $URL ..."
for i in $(seq 1 60); do
  if curl -sf -o /dev/null "${URL%/}$READY" && kill -0 "$PREVIEW_PID" 2>/dev/null; then
    echo "Preview up (pid $PREVIEW_PID) at $URL"
    # the preview holds the port from here; preview-down.sh releases it
    trap - EXIT
    ln -sn "$PREVIEW_PID" "$LOCK.$$"
    mv -f "$LOCK.$$" "$LOCK"   # a rename, so the lock is never missing in between
    exit 0
  fi
  if ! kill -0 "$PREVIEW_PID" 2>/dev/null; then
    echo "error: preview process died. Last log lines:" >&2
    tail -20 "$LOG_FILE" >&2
    rm -f "$ENV_FILE"
    exit 3
  fi
  sleep 1
done

echo "error: preview did not answer within 60s. Last log lines:" >&2
tail -20 "$LOG_FILE" >&2
kill "$PREVIEW_PID" 2>/dev/null || true
rm -f "$ENV_FILE"
exit 4
