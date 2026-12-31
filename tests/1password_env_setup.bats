#!/usr/bin/env bats
# Tests for 1password-env-setup/scripts/1password-env-setup.sh — bootstraps a
# repo's .env (materialized from .env.tpl via `op inject`) plus a
# skip-if-populated .envrc (direnv), per hub-repo T20260722-399461.
#
# Helper functions (pes-*) are sourced and tested directly (function-wrapped,
# BASH_SOURCE-guarded — same pattern as quality-probe/scripts/probe.sh).
# `op`/`direnv` presence is controlled via a PATH-stub dir so
# tests never touch a real 1Password session or shell hook.

load test_helper

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPT="$REPO_ROOT/1password-env-setup/scripts/1password-env-setup.sh"

setup() {
  # A PATH-stub dir that symlinks ONLY the core utilities the script needs
  # (bash, cat, printf, …) but NOT op/direnv — so both appear "missing" by
  # default. Individual tests add fake op/direnv executables on top when they
  # need to exercise the "installed" path.
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$STUB_BIN"
  local tool src
  for tool in bash sh cat printf env rm rmdir mkdir dirname basename head wc cut mktemp mv chmod cp cmp grep sleep kill shasum sha256sum perl tr sed find touch ls date readlink tail; do
    src="$(command -v "$tool" 2>/dev/null || true)"
    [ -n "$src" ] && ln -sf "$src" "$STUB_BIN/$tool"
  done

  REPO="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$REPO"
}

_load() { source "$SCRIPT"; }

_mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

# Make $REPO a git work tree the script can ask about ignored files.
_git_stub_repo() {
  ln -sf "$(command -v git)" "$STUB_BIN/git"
  git init -q "$REPO"
}

# A fake `op` that records its args to a file instead of touching 1Password.
_stub_op() {
  cat >"$STUB_BIN/op" <<'EOF'
#!/usr/bin/env bash
echo "op $*" >>"$OP_CALLS"
# `op inject -i <tpl> -o <out>` -- write a marker file so callers can assert materialization happened.
if [ "$1" = "inject" ]; then
  shift
  out=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -o) out="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  [ -n "$out" ] && echo "materialized" >"$out"
fi
EOF
  chmod +x "$STUB_BIN/op"
}

# A fake `direnv` that records its args to a file instead of hooking a shell.
_stub_direnv() {
  cat >"$STUB_BIN/direnv" <<'EOF'
#!/usr/bin/env bash
echo "direnv $*" >>"$DIRENV_CALLS"
EOF
  chmod +x "$STUB_BIN/direnv"
}

# ---------------------------------------------------------------------------
# Structure
# ---------------------------------------------------------------------------

@test "1password-env-setup.sh exists and is executable" {
  [ -x "$SCRIPT" ]
}

@test "1password-env-setup.sh is sourceable without executing its main (function-wrapped)" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; type 1password-env-setup >/dev/null 2>&1 && echo OK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK"* ]]
}

# ---------------------------------------------------------------------------
# pes-envrc-content
# ---------------------------------------------------------------------------

@test "pes-envrc-content emits the skip-if-populated template" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-envrc-content"
  [ "$status" -eq 0 ]
  [[ "$output" == *'./refresh-env .'* ]]
  [[ "$output" == *'dotenv .env'* ]]
  [[ "$output" == *'log_error'* ]]
  [[ "$output" != *'-nt'* ]]
}

# ---------------------------------------------------------------------------
# pes-check-env-tpl
# ---------------------------------------------------------------------------

@test "pes-check-env-tpl fails with guidance when .env.tpl is missing" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-check-env-tpl '$REPO' 2>&1"
  [ "$status" -eq 1 ]
  [[ "$output" == *".env.tpl not found"* ]]
}

@test "pes-check-env-tpl succeeds when .env.tpl exists" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-check-env-tpl '$REPO'"
  [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# pes-write-envrc
# ---------------------------------------------------------------------------

@test "pes-write-envrc writes .envrc when missing" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-write-envrc '$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == "wrote: $REPO/.envrc" ]]
  [ -f "$REPO/.envrc" ]
  grep -q "./refresh-env ." "$REPO/.envrc"
}

@test "pes-write-envrc is idempotent when content already matches" {
  env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-write-envrc '$REPO'" >/dev/null
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-write-envrc '$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == "unchanged: $REPO/.envrc" ]]
}

@test "pes-write-envrc leaves a hand-written .envrc unchanged and says so (T20261230-172672)" {
  echo "export MINE=1" >"$REPO/.envrc"
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-write-envrc '$REPO'"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept: $REPO/.envrc was not written by /env setup"* ]]
  [ "$(cat "$REPO/.envrc")" = "export MINE=1" ]
}

@test "pes-write-envrc copies an edited generated .envrc (mode 600, git-ignored) before replacing it" {
  _git_stub_repo
  env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-envrc-content" >"$REPO/.envrc"
  echo "export MINE=1" >>"$REPO/.envrc"
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-write-envrc '$REPO'"
  [ "$status" -eq 0 ]
  local copy
  copy="$(ls "$REPO"/.envrc.bak-*)"
  [[ "$output" == *"copy: $copy"* ]]
  grep -q "export MINE=1" "$copy"
  [ "$(_mode "$copy")" = "600" ]
  git -C "$REPO" check-ignore -q "${copy##*/}"
  ! grep -q "export MINE=1" "$REPO/.envrc"
}

@test "setup neither rewrites nor approves a hand-written .envrc" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  echo "export MINE=1" >"$REPO/.envrc"
  _stub_op
  _stub_direnv
  run env PATH="$STUB_BIN" OP_CALLS="$BATS_TEST_TMPDIR/op_calls" DIRENV_CALLS="$BATS_TEST_TMPDIR/direnv_calls" \
    bash -c "source '$SCRIPT'; 1password-env-setup '$REPO'"
  [ "$status" -eq 0 ]
  [ "$(cat "$REPO/.envrc")" = "export MINE=1" ]
  [ -f "$REPO/.env" ]
  [ ! -f "$BATS_TEST_TMPDIR/direnv_calls" ]
}

@test "pes-install-helper keeps a copy of a refresh-env that differs" {
  printf '#!/bin/sh\necho mine\n' >"$REPO/refresh-env"
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-install-helper '$REPO'"
  [ "$status" -eq 0 ]
  local copy
  copy="$(ls "$REPO"/refresh-env.bak-*)"
  [[ "$output" == *"copy: $copy"* ]]
  grep -q "echo mine" "$copy"
}

@test "refresh-env keeps a hand-edited .env in a copy before replacing it" {
  _re_setup
  _git_stub_repo
  _run_re "'$REPO'"
  echo "FOO=fake-hand-value" >"$REPO/.env"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  local copy
  copy="$(ls "$REPO"/.env.bak-*)"
  [[ "$output" == *"$copy"* ]]
  [ "$(cat "$copy")" = "FOO=fake-hand-value" ]
  [ "$(_mode "$copy")" = "600" ]
  git -C "$REPO" check-ignore -q "${copy##*/}"
}

@test "refresh-env leaves .env as it is when no copy of it can be kept" {
  _re_setup
  _git_stub_repo
  mv "$REPO/.git/info/exclude" "$REPO/.git/info/exclude.aside" 2>/dev/null || mkdir -p "$REPO/.git/info"
  mkdir "$REPO/.git/info/exclude"   # nothing can be appended to it
  echo "FOO=fake-hand-value" >"$REPO/.env"
  _run_re "'$REPO'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"was not replaced"* ]]
  [ "$(cat "$REPO/.env")" = "FOO=fake-hand-value" ]
  [ -z "$(find "$REPO" -name '.env.bak-*')" ]
  _no_temp_files
}

@test "refresh-env ignores its copy also where an earlier ! pattern asks for the name" {
  _re_setup
  _git_stub_repo
  printf '.env*\n!.env.*\n' >"$REPO/.gitignore"
  echo "FOO=fake-hand-value" >"$REPO/.env"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  local copy
  copy="$(ls "$REPO"/.env.bak-*)"
  git -C "$REPO" check-ignore -q "${copy##*/}"
}

@test "refresh-env makes no copy when it replaces its own output" {
  _re_setup
  _run_re "'$REPO'"
  echo "BAR=op://vault/item/other" >>"$REPO/.env.tpl"
  echo "older output" >"$REPO/.env"
  bash -c "source '$REFRESH'; re-sha256 '$REPO/.env'" >"$REPO/.env.sha256"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [ -z "$(find "$REPO" -name '.env.bak-*')" ]
}

# ---------------------------------------------------------------------------
# pes-materialize-env
# ---------------------------------------------------------------------------

@test "pes-materialize-env prints install guidance and skips when op is not installed" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO' 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"op (1Password CLI) not installed"* ]]
  [ ! -f "$REPO/.env" ]
}

@test "pes-materialize-env invokes op inject when op is installed" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"materialized: $REPO/.env"* ]]
  [ -f "$REPO/.env" ]
  grep -q "inject -i $REPO/.env.tpl -o $REPO/.env.tmp." "$OP_CALLS"
}

# A fake `op` whose `inject` always fails (T20260918-214522). $1, when set to
# "vault", emits the exact "isn't a vault in this account" message the real
# incident produced; otherwise a generic failure.
_stub_op_failing() {
  local kind="${1:-generic}"
  cat >"$STUB_BIN/op" <<EOF
#!/usr/bin/env bash
echo "op \$*" >>"$OP_CALLS"
if [ "\$1" = "inject" ]; then
  if [ "$kind" = "vault" ]; then
    echo '[ERROR] 2026/09/18 10:00:00 "Personal" isn'"'"'t a vault in this account' >&2
  else
    echo "[ERROR] some other op inject failure" >&2
  fi
  exit 1
fi
EOF
  chmod +x "$STUB_BIN/op"
}

@test "pes-materialize-env reports failure (not materialized) and returns non-zero when op inject fails" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  _stub_op_failing generic
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO' 2>&1"
  [ "$status" -ne 0 ]
  [[ "$output" != *"materialized: $REPO/.env"* ]]
  [[ "$output" == *"failed"* ]]
}

@test "pes-materialize-env gives an actionable hint for an account-mismatch failure" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  _stub_op_failing vault
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO' 2>&1"
  [ "$status" -ne 0 ]
  [[ "$output" == *"OP_ACCOUNT"* ]]
}

@test "pes-materialize-env passes --account to op inject when OP_ACCOUNT is set" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" OP_ACCOUNT="my.1password.com" \
    bash -c "source '$SCRIPT'; pes-materialize-env '$REPO'"
  [ "$status" -eq 0 ]
  grep -q -- "--account my.1password.com" "$OP_CALLS"
}

@test "pes-materialize-env surfaces op's own stderr warning on an otherwise-successful run" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  cat >"$STUB_BIN/op" <<EOF
#!/usr/bin/env bash
echo "op \$*" >>"$OP_CALLS"
if [ "\$1" = "inject" ]; then
  echo "[WARNING] some benign op warning" >&2
  [ "\$2" = "-i" ] && echo "materialized" >"\$5"
fi
EOF
  chmod +x "$STUB_BIN/op"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO' 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"some benign op warning"* ]]
  [[ "$output" == *"materialized: $REPO/.env"* ]]
}

@test "pes-materialize-env omits --account when OP_ACCOUNT is unset" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$SCRIPT'; pes-materialize-env '$REPO'"
  [ "$status" -eq 0 ]
  ! grep -q -- "--account" "$OP_CALLS"
}

# ---------------------------------------------------------------------------
# pes-direnv-allow
# ---------------------------------------------------------------------------

@test "pes-direnv-allow prints install guidance and skips when direnv is not installed" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-direnv-allow '$REPO' 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"direnv not installed"* ]]
}

@test "pes-direnv-allow invokes direnv allow when direnv is installed" {
  _stub_direnv
  DIRENV_CALLS="$BATS_TEST_TMPDIR/direnv_calls"
  run env PATH="$STUB_BIN" DIRENV_CALLS="$DIRENV_CALLS" bash -c "source '$SCRIPT'; pes-direnv-allow '$REPO'"
  [ "$status" -eq 0 ]
  grep -q "^direnv allow$" "$DIRENV_CALLS"
}

# ---------------------------------------------------------------------------
# 1password-env-setup (full entry point)
# ---------------------------------------------------------------------------

@test "1password-env-setup fails and writes nothing when .env.tpl is missing" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; 1password-env-setup '$REPO' 2>&1"
  [ "$status" -eq 1 ]
  [[ "$output" == *".env.tpl not found"* ]]
  [ ! -f "$REPO/.envrc" ]
}

@test "1password-env-setup fails with a clear error for a nonexistent directory" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; 1password-env-setup '$REPO/does-not-exist' 2>&1"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no such directory"* ]]
}

@test "1password-env-setup writes .envrc and materializes .env end to end (op+direnv stubbed)" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  _stub_direnv
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  DIRENV_CALLS="$BATS_TEST_TMPDIR/direnv_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" DIRENV_CALLS="$DIRENV_CALLS" \
    bash -c "source '$SCRIPT'; 1password-env-setup '$REPO'"
  [ "$status" -eq 0 ]
  [ -f "$REPO/.envrc" ]
  [ -f "$REPO/.env" ]
  grep -q "inject" "$OP_CALLS"
  grep -q "^direnv allow$" "$DIRENV_CALLS"
}

@test "1password-env-setup propagates a pes-materialize-env failure instead of silently succeeding" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op_failing generic
  _stub_direnv
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  DIRENV_CALLS="$BATS_TEST_TMPDIR/direnv_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" DIRENV_CALLS="$DIRENV_CALLS" \
    bash -c "source '$SCRIPT'; 1password-env-setup '$REPO'"
  [ "$status" -ne 0 ]
  # the failure short-circuits before pes-direnv-allow -- direnv never runs
  [ ! -f "$DIRENV_CALLS" ]
}

@test "1password-env-setup defaults to the current directory when no path is given" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  run env PATH="$STUB_BIN" bash -c "cd '$REPO' && source '$SCRIPT' && 1password-env-setup 2>&1"
  [ "$status" -eq 0 ]
  [ -f "$REPO/.envrc" ]
}

# ---------------------------------------------------------------------------
# refresh-env (T20261107-939110): content-hash freshness, drift, unlock message
# ---------------------------------------------------------------------------

REFRESH="$REPO_ROOT/1password-env-setup/scripts/refresh-env.sh"

# Run refresh-env (sourced) with the stubbed PATH; extra env as leading args.
_re() { env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" "$@" ; }
_run_re() {
  local args="$*"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c "source '$REFRESH'; refresh-env $args 2>&1"
}

_re_setup() {
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  : >"$OP_CALLS"
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
}

# Fails when a temp file of EITHER kind is left (`! ls a b` passes when only one is).
_no_temp_files() {
  local left
  left="$(find "$REPO" -maxdepth 1 \( -name '.env.tmp.*' -o -name '.env.err.*' \))"
  [ -z "$left" ] || { echo "left behind: $left" >&2; return 1; }
}

# Start a refresh whose op hangs, and return only once op itself runs. A signal
# sent earlier can catch op half started: it outlives a SIGKILL, then runs the
# stub that replaced it and writes new temp files (T20261214-235304).
# Sets REFRESH_PID and OP_PID. fd 3 is closed so a survivor cannot hold bats.
# $1: an optional line the op stub runs first. $2: "sourced" to run refresh-env
# as a function of a caller's shell instead of executing the script.
_start_hanging_refresh() {
  local pidfile="$BATS_TEST_TMPDIR/op.pid" i
  printf '#!/usr/bin/env bash\n%s\necho $$ >"%s"\nexec sleep 30\n' "${1:-:}" "$pidfile" >"$STUB_BIN/op"
  chmod +x "$STUB_BIN/op"
  local cmd=(bash "$REFRESH" "$REPO")
  # The trailing exit keeps the caller a shell of its own, never exec'd away.
  [ "${2:-}" != sourced ] || cmd=(bash -c "source '$REFRESH'; refresh-env '$REPO'; exit \$?")
  env PATH="$STUB_BIN" REFRESH_ENV_OP_TIMEOUT=30 "${cmd[@]}" >/dev/null 2>&1 3>&- &
  REFRESH_PID=$!
  for i in $(seq 1 300); do [ -s "$pidfile" ] && break; sleep 0.1; done
  OP_PID="$(cat "$pidfile")"
}

# End the op stub _start_hanging_refresh started, and wait until it is gone.
_stop_op() {
  local i
  kill "$OP_PID"
  for i in $(seq 1 100); do kill -0 "$OP_PID" 2>/dev/null || return 0; sleep 0.1; done
  return 1
}

@test "refresh-env first run (no state) refreshes, records both hashes, mode 0600" {
  _re_setup
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reason: missing"* ]]
  [[ "$output" == *"materialized: $REPO/.env"* ]]
  [ -s "$REPO/.env.tpl.sha256" ]
  [ -s "$REPO/.env.sha256" ]
  [ "$(stat -c %a "$REPO/.env" 2>/dev/null || stat -f %Lp "$REPO/.env")" = "600" ]
}

@test "refresh-env skips op when template and cache hashes match" {
  _re_setup
  _run_re "'$REPO'"
  : >"$OP_CALLS"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"unchanged: $REPO/.env fresh"* ]]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env refreshes when .env.tpl content changes even if .env is newer" {
  _re_setup
  _run_re "'$REPO'"
  echo "BAR=op://vault/item/other" >>"$REPO/.env.tpl"
  touch -t 203001010000 "$REPO/.env"   # .env looks newer than the template
  : >"$OP_CALLS"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reason: tpl-changed"* ]]
  grep -q "inject" "$OP_CALLS"
}

@test "refresh-env refreshes when .env was edited outside the generator (the incident)" {
  _re_setup
  _run_re "'$REPO'"
  echo "FOO=fake-literal-value" >"$REPO/.env"   # hand edit, newer than the template
  : >"$OP_CALLS"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reason: env-edited-outside-generator"* ]]
  grep -q "inject" "$OP_CALLS"
  [ "$(cat "$REPO/.env")" = "materialized" ]
}

@test "refresh-env treats a populated .env with no hash files as stale (no-state)" {
  _re_setup
  echo "FOO=fake" >"$REPO/.env"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reason: no-state"* ]]
  grep -q "inject" "$OP_CALLS"
}

@test "refresh-env --force refreshes even when hashes match" {
  _re_setup
  _run_re "'$REPO'"
  : >"$OP_CALLS"
  _run_re "--force '$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reason: forced"* ]]
  grep -q "inject" "$OP_CALLS"
}

@test "refresh-env --check reports fresh with exit 0 and never calls op" {
  _re_setup
  _run_re "'$REPO'"
  : >"$OP_CALLS"
  _run_re "--check '$REPO'"
  [ "$status" -eq 0 ]
  [ "$output" = "fresh" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env --check reports stale (exit 3) with drift key NAMES only, no values" {
  _re_setup
  printf 'FOO=op://vault/item/field\nBAR=op://vault/item/b\nBAZ=plain\n' >"$REPO/.env.tpl"
  printf 'FOO=fake-secret-literal\nBAZ=plain\n' >"$REPO/.env"
  _run_re "--check '$REPO'"
  [ "$status" -eq 3 ]
  [[ "$output" == *"stale: no-state"* ]]
  [[ "$output" == *"drift: BAR"* ]]            # missing from .env
  [[ "$output" != *"drift: FOO"* ]]            # resolved literal is normal
  [[ "$output" != *"fake-secret-literal"* ]]   # values never printed
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env --check flags a key left as an unresolved op:// string" {
  _re_setup
  echo "FOO=op://vault/item/field" >"$REPO/.env"
  _run_re "--check '$REPO'"
  [ "$status" -eq 3 ]
  [[ "$output" == *"drift: FOO"* ]]
}

@test "refresh-env errors (exit 2) when .env.tpl is missing" {
  _re_setup
  rm "$REPO/.env.tpl"
  _run_re "'$REPO'"
  [ "$status" -eq 2 ]
  [[ "$output" == *".env.tpl not found"* ]]
}

@test "refresh-env exits 10 with install guidance when op is missing and a refresh is needed" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  _run_re "'$REPO'"
  [ "$status" -eq 10 ]
  [[ "$output" == *"op (1Password CLI) not installed"* ]]
  [ ! -f "$REPO/.env" ]
}

@test "refresh-env op needing unlock: clear message, exit 75, old cache and hashes untouched" {
  _re_setup
  _run_re "'$REPO'"
  cp "$REPO/.env.sha256" "$BATS_TEST_TMPDIR/env.sha.before"
  echo "FOO=fake-edited" >"$REPO/.env"
  cat >"$STUB_BIN/op" <<'EOF'
#!/usr/bin/env bash
echo "[ERROR] you are not signed in; unlock 1Password to authorize" >&2
exit 1
EOF
  chmod +x "$STUB_BIN/op"
  _run_re "'$REPO'"
  [ "$status" -eq 75 ]
  [[ "$output" == *"needs your unlock"* ]]
  [[ "$output" == *"NOT changed"* ]]
  [ "$(cat "$REPO/.env")" = "FOO=fake-edited" ]
  cmp -s "$REPO/.env.sha256" "$BATS_TEST_TMPDIR/env.sha.before"
  # next call still sees it as stale (hash not recorded), so it retries
  _run_re "--check '$REPO'"
  [ "$status" -eq 3 ]
}

@test "refresh-env op hanging past REFRESH_ENV_OP_TIMEOUT exits 75 with the unlock message" {
  _re_setup
  cat >"$STUB_BIN/op" <<'EOF'
#!/usr/bin/env bash
exec sleep 30
EOF
  chmod +x "$STUB_BIN/op"
  run env PATH="$STUB_BIN" REFRESH_ENV_OP_TIMEOUT=1 bash -c "source '$REFRESH'; refresh-env '$REPO' 2>&1"
  [ "$status" -eq 75 ]
  [[ "$output" == *"needs your unlock"* ]]
  [ ! -f "$REPO/.env" ]
  [ ! -f "$REPO/.env.tpl.sha256" ]
}

@test "refresh-env generic op failure exits 1, keeps old cache, leaves no temp files" {
  _re_setup
  _stub_op_failing generic
  echo "FOO=fake-old" >"$REPO/.env"
  _run_re "'$REPO'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"failed: op inject"* ]]
  [ "$(cat "$REPO/.env")" = "FOO=fake-old" ]
  _no_temp_files
  [ ! -d "$REPO/.env.refresh.lock" ]
}

@test "refresh-env does not echo template-quoting op stderr lines" {
  _re_setup
  cat >"$STUB_BIN/op" <<'EOF'
#!/usr/bin/env bash
echo "could not resolve FOO=op://vault/item/field" >&2
echo "[ERROR] plain failure line" >&2
exit 1
EOF
  chmod +x "$STUB_BIN/op"
  _run_re "'$REPO'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plain failure line"* ]]
  [[ "$output" != *"op://vault/item/field"* ]]
}

@test "refresh-env exits 75 when another live refresh holds the lock, cache untouched" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  echo "$$" >"$REPO/.env.refresh.lock/pid"   # this bats process is alive
  run env PATH="$STUB_BIN" REFRESH_ENV_LOCK_WAIT=1 bash -c "source '$REFRESH'; refresh-env '$REPO' 2>&1"
  [ "$status" -eq 75 ]
  [[ "$output" == *"holds"* ]]
  [ ! -f "$REPO/.env" ]
}

@test "refresh-env breaks a stale lock left by a dead process" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  echo "999999" >"$REPO/.env.refresh.lock/pid"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
}

# A lock left by the dead process 999999.
_dead_lock() {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  echo 999999 >"$REPO/.env.refresh.lock/pid"
}

# A second run (pid: this bats process) breaks and retakes the dead lock between
# the first one's check of the holder and its removal (T20261214-339983).
_late_breaker() {
  _dead_lock
  run env PATH="$STUB_BIN" REFRESH_ENV_LOCK_WAIT=1 OTHER="$$" LOCK_DIR="$REPO" RACED="$BATS_TEST_TMPDIR/raced" "$1" -c '
    source "$1"
    kill() {
      if [ "$*" = "-0 999999" ] && [ ! -e "$RACED" ]; then
        : >"$RACED"
        ( unset -f kill; re-self-pid() { echo "$OTHER"; }; re-lock "$LOCK_DIR" ) && echo "second run: locked"
        return 1
      fi
      builtin kill "$@"
    }
    re-lock "$LOCK_DIR"; echo "first run: $?"' _ "$REFRESH"
  [ "$status" -eq 0 ]
  [[ "$output" == *"second run: locked"* ]]
  [[ "$output" == *"first run: 1"* ]]
  [ "$(cat "$REPO/.env.refresh.lock/pid")" = "$$" ]
}

@test "refresh-env lock: a late waiter leaves a retaken lock alone" {
  _late_breaker bash
}

@test "refresh-env lock: a late waiter leaves a retaken lock alone under /bin/bash too" {
  _late_breaker /bin/bash
}

@test "refresh-env leaves a dead lock that a live run is breaking" {
  _dead_lock
  echo "$$" >"$REPO/.env.refresh.lock/break.999999.1"
  _run_direct bash
  [ "$status" -eq 75 ]
  [ "$(cat "$REPO/.env.refresh.lock/pid")" = 999999 ]
  [ ! -s "$OP_CALLS" ]
}

# Run with the dead lock already claimed: the refresh goes through.
_expect_broken() {
  _run_direct bash
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
}

@test "refresh-env breaks a dead lock past a dead breaker's claim" {
  _dead_lock
  echo 999998 >"$REPO/.env.refresh.lock/break.999999.1"
  _expect_broken
}

@test "refresh-env waits on a young empty claim" {
  _dead_lock
  : >"$REPO/.env.refresh.lock/break.999999.1"
  _run_direct bash
  [ "$status" -eq 75 ]
  [ -d "$REPO/.env.refresh.lock" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env breaks a dead lock past an old empty claim" {
  _dead_lock
  : >"$REPO/.env.refresh.lock/break.999999.1"
  touch -t 200001010000 "$REPO/.env.refresh.lock/break.999999.1"
  _expect_broken
}

@test "refresh-env exits 75, without looping, when no claim can be created" {
  [ "$(id -u)" -ne 0 ] || skip "root can write anywhere"
  _dead_lock
  chmod 500 "$REPO/.env.refresh.lock"
  # perl's alarm ends a run that spins on the claim instead of waiting
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" REFRESH_ENV_LOCK_WAIT=1 \
    perl -e 'alarm 60; exec @ARGV' bash "$REFRESH" "$REPO"
  chmod 700 "$REPO/.env.refresh.lock"
  [ "$status" -eq 75 ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env breaks an old lock with no pid that holds an old claim" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  echo 999998 >"$REPO/.env.refresh.lock/break.999999.1"
  touch -t 200001010000 "$REPO/.env.refresh.lock/break.999999.1" "$REPO/.env.refresh.lock"
  _expect_broken
}

@test "refresh-env fails cleanly (exit 1) when op produces an empty file" {
  _re_setup
  printf '#!/usr/bin/env bash\nexit 0\n' >"$STUB_BIN/op"
  chmod +x "$STUB_BIN/op"
  _run_re "'$REPO'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"empty file"* ]]
  [ ! -f "$REPO/.env.tpl.sha256" ]
}

@test "refresh-env rejects an unknown flag with usage (exit 2)" {
  _re_setup
  _run_re "--bogus '$REPO'"
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage:"* ]]
}

@test "refresh-env executed directly works (standalone, no argument defaults to its own dir when named refresh-env)" {
  _re_setup
  cp "$REFRESH" "$REPO/refresh-env"
  chmod +x "$REPO/refresh-env"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" "$REPO/refresh-env"
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
}

@test "pes-install-helper copies an executable refresh-env and is idempotent" {
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-install-helper '$REPO'"
  [ "$status" -eq 0 ]
  [[ "$output" == "wrote: $REPO/refresh-env" ]]
  [ -x "$REPO/refresh-env" ]
  run env PATH="$STUB_BIN" bash -c "source '$SCRIPT'; pes-install-helper '$REPO'"
  [[ "$output" == "unchanged: $REPO/refresh-env" ]]
}

@test "1password-env-setup end to end installs refresh-env and a hash-based .envrc" {
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  _stub_direnv
  OP_CALLS="$BATS_TEST_TMPDIR/op_calls"
  DIRENV_CALLS="$BATS_TEST_TMPDIR/direnv_calls"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" DIRENV_CALLS="$DIRENV_CALLS" \
    bash -c "source '$SCRIPT'; 1password-env-setup '$REPO'"
  [ "$status" -eq 0 ]
  [ -x "$REPO/refresh-env" ]
  [ -s "$REPO/.env.tpl.sha256" ]
  grep -q "./refresh-env ." "$REPO/.envrc"
}

@test "refresh-env works under macOS /bin/bash 3.2 semantics with OP_ACCOUNT unset (no empty-array expansion)" {
  _re_setup
  [ -x /bin/bash ] || skip "no /bin/bash"
  cp "$REFRESH" "$REPO/refresh-env"
  run env -u OP_ACCOUNT PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" /bin/bash "$REPO/refresh-env" 2>&1
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
}

@test "refresh-env wrong-account vault error is a plain failure (exit 1), not an unlock request" {
  _re_setup
  _stub_op_failing vault
  _run_re "'$REPO'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"OP_ACCOUNT"* ]]
}

@test "refresh-env killed mid-refresh removes temp files and the lock" {
  _re_setup
  _start_hanging_refresh
  local rc=0
  kill -TERM "$REFRESH_PID"
  wait "$REFRESH_PID" 2>/dev/null || rc=$?
  [ "$rc" -eq 75 ]
  if kill -0 "$OP_PID" 2>/dev/null; then false; fi   # op went with it
  [ ! -d "$REPO/.env.refresh.lock" ]
  _no_temp_files
}

# Run refresh-env and send it TERM from inside, right before the first command
# that starts with $1. It runs in its own process group, with a bystander (the
# wrapper) and a background job of the caller: a `kill 0` cannot reach bats.
# $2: the shell that runs refresh-env (default: bash).
_term_before() {
  local d="$BATS_TEST_TMPDIR/term"
  mkdir -p "$d"
  printf '#!/usr/bin/env bash\nexec sleep 30\n' >"$STUB_BIN/op"; chmod +x "$STUB_BIN/op"
  cat >"$d/inner.sh" <<'INNER'
set -T
source "$1"
_RE_DIRECT=1   # the executed script's path: refresh in this shell, where the hooks below are
d=$3 at=$4
sleep 30 >/dev/null 2>&1 3>&- &
echo $! >"$d/own"
kill() { printf '%s\n' "$*" >>"$d/kills"; builtin kill "$@"; }   # records what refresh-env signals
trap 'case "$BASH_COMMAND" in "$at"*) trap - DEBUG; : >"$d/hit"; builtin kill -TERM "$$" ;; esac' DEBUG
refresh-env "$2"
INNER
  cat >"$d/wrapper.sh" <<'WRAPPER'
kill -0 -- -$$ || exit 9   # not a group leader: stop before anything is signalled
echo $$ >"$3/pgid"
trap ': >"$d/signalled"' TERM
d=$3
"$SH_UNDER_TEST" "$d/inner.sh" "$@"
echo "rc=$?"
WRAPPER
  run env PATH="$STUB_BIN" REFRESH_ENV_OP_TIMEOUT=30 SH_UNDER_TEST="${2:-bash}" \
    perl -e 'setpgrp(0,0); exec @ARGV' bash "$d/wrapper.sh" "$REFRESH" "$REPO" "$d" "$1"
}

# After _term_before: only refresh-env and its own op ended.
_assert_only_refresh_stopped() {
  local d="$BATS_TEST_TMPDIR/term" own pgid i
  own="$(cat "$d/own")"; pgid="$(cat "$d/pgid")"
  [ -e "$d/hit" ]                       # the TERM was sent where intended
  [[ "$output" == *"rc=75"* ]]
  [ ! -e "$d/signalled" ]               # the bystander got nothing
  kill -0 "$own"                        # nor did the caller's own job
  kill "$own"
  [ ! -d "$REPO/.env.refresh.lock" ]
  _no_temp_files
  # op is gone too: the group empties
  for i in $(seq 1 100); do kill -0 -- -"$pgid" 2>/dev/null || return 0; sleep 0.1; done
  kill -KILL -- -"$pgid"
  return 1
}

@test "refresh-env TERM before op is forked stops only refresh-env" {
  _re_setup
  _term_before 're-run-op "'
  _assert_only_refresh_stopped
  [ ! -e "$BATS_TEST_TMPDIR/term/kills" ]   # there is no op yet: nothing is signalled
}

@test "refresh-env TERM before op's PID is recorded still stops that op, and nothing else" {
  _re_setup
  _term_before '_RE_PID=$pid'
  _assert_only_refresh_stopped
}

# /bin/bash is 3.2 on macOS, which differs on $! and on traps in a new child.
@test "refresh-env TERM before op's PID is recorded also works under /bin/bash" {
  _re_setup
  _term_before '_RE_PID=$pid' /bin/bash
  _assert_only_refresh_stopped
}

# A TERM that reaches a just-forked op can be lost (the child still has the
# shell's trap), so op is stood in for by one that ignores TERM.
@test "refresh-env TERM ends op even when the TERM does not" {
  _re_setup
  _start_hanging_refresh "trap '' TERM"
  local rc=0 start=$SECONDS
  kill -TERM "$REFRESH_PID"
  wait "$REFRESH_PID" 2>/dev/null || rc=$?
  [ $((SECONDS - start)) -lt 20 ]   # the trap did not sit out op's 30 s
  if kill -0 "$OP_PID" 2>/dev/null; then kill -KILL "$OP_PID"; false; fi
  [ "$rc" -eq 75 ]
  [ ! -d "$REPO/.env.refresh.lock" ]
  _no_temp_files
}

@test "refresh-env ends an op that ignores TERM at the timeout" {
  _re_setup
  local pidfile="$BATS_TEST_TMPDIR/op.pid" start=$SECONDS
  printf '#!/usr/bin/env bash\ntrap "" TERM\necho $$ >"%s"\nexec sleep 30\n' "$pidfile" >"$STUB_BIN/op"
  chmod +x "$STUB_BIN/op"
  run env PATH="$STUB_BIN" REFRESH_ENV_OP_TIMEOUT=1 bash "$REFRESH" "$REPO"
  [ "$status" -eq 75 ]
  [ $((SECONDS - start)) -lt 20 ]   # not op's 30 s
  if kill -0 "$(cat "$pidfile")" 2>/dev/null; then false; fi
  _no_temp_files
}

@test "refresh-env TERM after op was reaped signals nothing" {
  _re_setup
  local real kills="$BATS_TEST_TMPDIR/kills"
  real="$(command -v mv)"
  rm -f "$STUB_BIN/mv"   # a symlink: writing through it would hit the real mv
  # mv runs after op was reaped: TERM the refresh from there
  printf '#!/usr/bin/env bash\n"%s" "$@"\nkill -TERM "$PPID"\n' "$real" >"$STUB_BIN/mv"
  chmod +x "$STUB_BIN/mv"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" KILLS="$kills" bash -c '
    kill() { printf "%s\n" "$*" >>"$KILLS"; builtin kill "$@"; }
    source "$1"; refresh-env "$2"' _ "$REFRESH" "$REPO"
  [ "$status" -eq 75 ]        # the TERM arrived
  grep -q -- '^-0 ' "$kills"  # and the recorder was in place
  if grep -- '-KILL' "$kills"; then false; fi
}

@test "sourced refresh-env leaves the caller's traps as they were" {
  _re_setup
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash -c '
    trap "echo mine >/dev/null" INT TERM HUP EXIT
    source "$1"; before="$(trap -p)"
    refresh-env "$2" || exit 8
    [ "$(trap -p)" = "$before" ] && echo same-traps' _ "$REFRESH" "$REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"materialized: $REPO/.env"* ]]
  [[ "$output" == *"same-traps"* ]]
}

# Run a sourced refresh in a caller shell with its own process group, and have op
# signal that whole group, as Ctrl-C does. perl keeps bats out of the group and
# gives INT and HUP their defaults (a background test job inherits INT ignored).
# $1: signal, $2: the caller's "trapped", "untrapped" or "ignored" disposition,
# $3: the caller's shell.
_signal_caller_group() {
  local d="$BATS_TEST_TMPDIR/group"
  mkdir -p "$d"
  printf '#!/usr/bin/env bash\nkill -s "$SIG" -- "-$CALLER"\nexec sleep 30\n' >"$STUB_BIN/op"
  chmod +x "$STUB_BIN/op"
  cat >"$d/caller.sh" <<'CALLER'
kill -0 -- -$$ || exit 9   # not a group leader: stop before anything is signalled
export CALLER=$$
echo $$ >"$3/pgid"
[ "$4" != trapped ] || trap 'echo "caller trap ran"' "$SIG"
[ "$4" != ignored ] || trap '' "$SIG"
source "$1"
rc=0; refresh-env "$2" || rc=$?
echo "caller goes on, rc=$rc"
trap -p "$SIG"
CALLER
  run env PATH="$STUB_BIN" REFRESH_ENV_OP_TIMEOUT=30 SIG="$1" \
    perl -e '$SIG{INT} = $SIG{HUP} = "DEFAULT"; setpgrp(0,0); exec @ARGV' "${3:-bash}" "$d/caller.sh" "$REFRESH" "$REPO" "$d" "$2"
}

# After _signal_caller_group: nothing of the refresh is left, and the group empties.
_assert_group_cleaned() {
  local i pgid
  pgid="$(cat "$BATS_TEST_TMPDIR/group/pgid")"
  [ ! -d "$REPO/.env.refresh.lock" ]
  _no_temp_files
  for i in $(seq 1 100); do kill -0 -- -"$pgid" 2>/dev/null || return 0; sleep 0.1; done
  kill -KILL -- -"$pgid"
  return 1
}

# $1: the caller's shell.
_check_trapped_caller() {
  local sig rc
  for sig in INT:130 TERM:75 HUP:75; do
    rc="${sig#*:}"; sig="${sig%:*}"
    _signal_caller_group "$sig" trapped "$1"
    [ "$status" -eq 0 ]
    [[ "$output" == *"caller trap ran"* ]]
    [[ "$output" == *"caller goes on, rc=$rc"* ]]
    [[ "$output" == *"trap -- 'echo \"caller trap ran\"' SIG$sig"* ]]   # still the caller's trap
    _assert_group_cleaned
  done
}

@test "sourced refresh-env: a signal mid-refresh runs the caller's trap and keeps its shell" {
  _re_setup
  _check_trapped_caller bash
}

@test "sourced refresh-env: a signal mid-refresh runs the caller's trap under /bin/bash too" {
  _re_setup
  _check_trapped_caller /bin/bash
}

@test "sourced refresh-env: Ctrl-C ends a caller with no INT trap" {
  _re_setup
  local shell
  for shell in bash /bin/bash; do
    _signal_caller_group INT untrapped "$shell"
    [ "$status" -eq 130 ]
    [[ "$output" != *"caller goes on"* ]]
    _assert_group_cleaned
  done
}

@test "sourced refresh-env: a caller that ignores INT gets 75 and goes on" {
  _re_setup
  local shell
  for shell in bash /bin/bash; do
    _signal_caller_group INT ignored "$shell"
    [ "$status" -eq 0 ]
    [[ "$output" == *"caller goes on, rc=75"* ]]
    [[ "$output" == *"trap -- '' SIGINT"* ]]
    _assert_group_cleaned
  done
}

# Wait for an orphaned refresh to drop its lock, the last thing it does.
_wait_unlocked() {
  local i
  for i in $(seq 1 100); do [ -d "$REPO/.env.refresh.lock" ] || return 0; sleep 0.1; done
  return 1
}

@test "sourced refresh-env: a TERM to the caller alone ends it by TERM, then op and files go" {
  _re_setup
  _start_hanging_refresh "trap '' TERM" sourced
  local rc=0
  kill -TERM "$REFRESH_PID"
  wait "$REFRESH_PID" 2>/dev/null || rc=$?
  [ "$rc" -eq 143 ]   # the caller's own (default) action, not an exit of ours
  _wait_unlocked
  if kill -0 "$OP_PID" 2>/dev/null; then kill -KILL "$OP_PID"; false; fi
  _no_temp_files
}

@test "sourced refresh-env whose caller died never starts op" {
  _re_setup
  local kills="$BATS_TEST_TMPDIR/kills"
  env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" KILLS="$kills" bash -c '
    source "$1"
    kill() { printf "%s\n" "$*" >>"$KILLS"; builtin kill "$@"; }
    # hashing runs under the lock, before op: kill the caller there
    re-sha256() { kill -KILL "$$"; while kill -0 "$$" 2>/dev/null; do sleep 0.05; done; echo hash; }
    refresh-env "$2"; exit $?' _ "$REFRESH" "$REPO" >/dev/null 2>&1 3>&- &
  wait $! 2>/dev/null || true
  _wait_unlocked
  [ ! -s "$OP_CALLS" ]
  # the one SIGKILL is the hook's: an op that was started would have drawn another
  [ "$(grep -c -- '^-KILL' "$kills")" -eq 1 ]
  _no_temp_files
}

@test "refresh-env TERM while it looks up its own PID leaves no lock behind" {
  _re_setup
  rm -f "$STUB_BIN/sh"   # a symlink: writing through it would hit the real sh
  # refresh-env asks sh for its PID: TERM it from there, before any trap is set
  printf '#!/usr/bin/env bash\nkill -TERM "$PPID"\nsleep 0.2\necho "$PPID"\n' >"$STUB_BIN/sh"
  chmod +x "$STUB_BIN/sh"
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" bash "$REFRESH" "$REPO"
  [ "$status" -ne 0 ]
  [ ! -d "$REPO/.env.refresh.lock" ]   # one with no pid file blocks runs for a minute
}

# A mkdir that runs $1 right after it first creates the lock, $lock
# (T20261214-395478). Its $PPID is refresh-env.
_after_lock_mkdir() {
  local real
  real="$(command -v mkdir)"
  rm -f "$STUB_BIN/mkdir"   # a symlink: writing through it would hit the real one
  cat >"$STUB_BIN/mkdir" <<EOF
#!/usr/bin/env bash
"$real" "\$@" || exit
lock="\$1"
[ -e "$BATS_TEST_TMPDIR/hooked" ] || { : >"$BATS_TEST_TMPDIR/hooked"; $1; }
EOF
  chmod +x "$STUB_BIN/mkdir"
}

# Run refresh-env directly under shell $1.
_run_direct() {
  run env PATH="$STUB_BIN" OP_CALLS="$OP_CALLS" REFRESH_ENV_LOCK_WAIT=1 "$1" "$REFRESH" "$REPO"
}

_term_during_mkdir_then_rerun() {
  _re_setup
  _after_lock_mkdir 'kill -TERM "$PPID"; sleep 0.2'
  _run_direct "$1"
  [ "$status" -ne 0 ]
  [ -d "$REPO/.env.refresh.lock" ]
  [ ! -e "$REPO/.env.refresh.lock/pid" ]
  touch -t 200001010000 "$REPO/.env.refresh.lock"   # a minute or more later
  _run_direct "$1"
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
}

@test "refresh-env breaks an old lock that a TERM during mkdir left with no pid" {
  _term_during_mkdir_then_rerun bash
}

@test "refresh-env breaks an old lock with no pid under /bin/bash too" {
  _term_during_mkdir_then_rerun /bin/bash
}

@test "refresh-env breaks an old lock with an empty pid file" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  : >"$REPO/.env.refresh.lock/pid"
  touch -t 200001010000 "$REPO/.env.refresh.lock/pid" "$REPO/.env.refresh.lock"
  _run_direct bash
  [ "$status" -eq 0 ]
  [ -f "$REPO/.env" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
}

@test "refresh-env keeps a fresh empty pid file in an old lock" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  : >"$REPO/.env.refresh.lock/pid"   # a creator between opening and writing it
  touch -t 200001010000 "$REPO/.env.refresh.lock"
  _run_direct bash
  [ "$status" -eq 75 ]
  [ -e "$REPO/.env.refresh.lock/pid" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env leaves a young lock with no pid alone" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  _run_direct bash
  [ "$status" -eq 75 ]
  [ -d "$REPO/.env.refresh.lock" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env leaves an old lock with a live pid alone" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  echo "$$" >"$REPO/.env.refresh.lock/pid"
  touch -t 200001010000 "$REPO/.env.refresh.lock/pid" "$REPO/.env.refresh.lock"
  _run_direct bash
  [ "$status" -eq 75 ]
  [ "$(cat "$REPO/.env.refresh.lock/pid")" = "$$" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env waits, then exits 75, on an old lock rmdir cannot remove" {
  _re_setup
  mkdir "$REPO/.env.refresh.lock"
  : >"$REPO/.env.refresh.lock/stray"
  touch -t 200001010000 "$REPO/.env.refresh.lock"
  _run_direct bash
  [ "$status" -eq 75 ]
  [[ "$output" == *"holds"* ]]
  [ -e "$REPO/.env.refresh.lock/stray" ]
}

@test "refresh-env takes the lock again when its new directory is removed" {
  _re_setup
  _after_lock_mkdir 'rmdir "$lock"'
  _run_direct bash
  [ "$status" -eq 0 ]
  [ -e "$BATS_TEST_TMPDIR/hooked" ]
  [ -f "$REPO/.env" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
}

@test "refresh-env does not overwrite the pid another run wrote" {
  _re_setup
  _after_lock_mkdir "echo $$ >\"\$lock/pid\""   # this bats process is alive
  _run_direct bash
  [ "$status" -eq 75 ]
  [ "$(cat "$REPO/.env.refresh.lock/pid")" = "$$" ]
  [ ! -s "$OP_CALLS" ]
}

@test "refresh-env TERM mid-refresh does not evaluate the directory name" {
  REPO="$BATS_TEST_TMPDIR/repo\$(echo x >evaluated)"
  mkdir -p "$REPO"
  _re_setup
  cd "$BATS_TEST_TMPDIR"
  _start_hanging_refresh
  local rc=0
  kill -TERM "$REFRESH_PID"
  wait "$REFRESH_PID" 2>/dev/null || rc=$?
  [ "$rc" -eq 75 ]
  [ ! -e "$BATS_TEST_TMPDIR/evaluated" ]
  [ ! -d "$REPO/.env.refresh.lock" ]
  _no_temp_files
}

@test "sourced refresh-env: TERM to the calling subshell stops op though the top shell lives" {
  _re_setup
  local pidfile="$BATS_TEST_TMPDIR/op.pid" sub="$BATS_TEST_TMPDIR/sub.pid" shell i
  printf '#!/usr/bin/env bash\necho $$ >"%s"\nexec sleep 30\n' "$pidfile" >"$STUB_BIN/op"
  chmod +x "$STUB_BIN/op"
  for shell in bash /bin/bash; do
    rm -f "$pidfile" "$sub"
    env PATH="$STUB_BIN" SUB="$sub" REFRESH_ENV_OP_TIMEOUT=30 "$shell" -c '
      source "$1"
      ( refresh-env "$2"; true ) & echo $! >"$SUB"
      wait; sleep 3' _ "$REFRESH" "$REPO" >/dev/null 2>&1 3>&- &
    local top=$!
    for i in $(seq 1 300); do [ -s "$pidfile" ] && break; sleep 0.1; done
    kill -TERM "$(cat "$sub")"
    _wait_unlocked
    kill -0 "$top"   # the top shell is still there
    if kill -0 "$(cat "$pidfile")" 2>/dev/null; then kill -KILL "$(cat "$pidfile")"; false; fi
    _no_temp_files
    wait "$top" 2>/dev/null || true
  done
}

@test "sourced refresh-env in the background completes after its parent script exits" {
  _re_setup
  local shell i
  for shell in bash /bin/bash; do
    rm -f "$REPO/.env"
    # op answers only after the parent script is gone
    printf '#!/usr/bin/env bash\nwhile kill -0 "$PARENT" 2>/dev/null; do sleep 0.1; done\nsleep 0.5\nwhile [ $# -gt 0 ]; do [ "$1" != -o ] || echo materialized >"$2"; shift; done\n' >"$STUB_BIN/op"
    chmod +x "$STUB_BIN/op"
    env PATH="$STUB_BIN" "$shell" -c 'export PARENT=$$; source "$1"; refresh-env "$2" & sleep 0.3' _ "$REFRESH" "$REPO" >/dev/null 2>&1 3>&-
    for i in $(seq 1 100); do [ -s "$REPO/.env" ] && break; sleep 0.1; done
    [ -s "$REPO/.env" ]
    _wait_unlocked
  done
}

@test "refresh-env success leaves no .env.tmp.* or .env.err.* behind" {
  _re_setup
  _stub_op
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [ -s "$REPO/.env" ]
  _no_temp_files
}

@test "refresh-env SIGKILLed mid-refresh: next run sweeps the stale leftovers" {
  _re_setup
  _start_hanging_refresh
  kill -KILL "$REFRESH_PID"
  wait "$REFRESH_PID" 2>/dev/null || true
  _stop_op   # op outlives the SIGKILL; it must be gone before its file is replaced
  # SIGKILL cannot be trapped: the leftovers and stale lock stay until the next run.
  ls "$REPO"/.env.tmp.* >/dev/null
  touch -t 202001010000 "$REPO"/.env.tmp.* "$REPO"/.env.err.*
  _stub_op
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  _no_temp_files
}

@test "refresh-env sweep removes only old exact-shape temp files" {
  _re_setup
  _stub_op
  : >"$REPO/.env.tmp.OLD123"; : >"$REPO/.env.err.OLD123"
  : >"$REPO/.env.tmp.NEW123"
  : >"$REPO/.env.tmp.keepme-not-mktemp-shape"
  touch -t 202001010000 "$REPO/.env.tmp.OLD123" "$REPO/.env.err.OLD123" "$REPO/.env.tmp.keepme-not-mktemp-shape"
  _run_re "'$REPO'"
  [ "$status" -eq 0 ]
  [ ! -e "$REPO/.env.tmp.OLD123" ]
  [ ! -e "$REPO/.env.err.OLD123" ]
  [ -e "$REPO/.env.tmp.NEW123" ]
  [ -e "$REPO/.env.tmp.keepme-not-mktemp-shape" ]
}

# a git repo for the whole flow: a fake op, no direnv
_git_setup() {
  git init -q "$REPO"
  echo "FOO=op://vault/item/field" >"$REPO/.env.tpl"
  _stub_op
  ln -sf "$(command -v git)" "$STUB_BIN/git"
}

_full_setup() {
  run env PATH="$STUB_BIN" OP_CALLS="$BATS_TEST_TMPDIR/op_calls" bash "$SCRIPT" "$REPO"
}

@test "setup: .env and its state files are git-ignored before .env is written (T20261230-407320)" {
  _git_setup
  printf 'node_modules' >"$REPO/.gitignore"
  _full_setup
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -f "$REPO/.env" ]
  : >"$REPO/.env.tmp.abc123"
  for f in .env .env.sha256 .env.tpl.sha256 .env.tmp.abc123; do
    git -C "$REPO" check-ignore -q "$f" || { echo "not ignored: $f"; return 1; }
  done
  ! git -C "$REPO" check-ignore -q .env.tpl
  grep -qx node_modules "$REPO/.gitignore"
  cp "$REPO/.gitignore" "$BATS_TEST_TMPDIR/first"
  _full_setup
  cmp "$REPO/.gitignore" "$BATS_TEST_TMPDIR/first"
}

@test "setup: a repo that ignores them already keeps its .gitignore (T20261230-407320)" {
  _git_setup
  printf '.env*\n!.env.tpl\n' >"$REPO/.gitignore"
  _full_setup
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$REPO/.gitignore")" = "$(printf '.env*\n!.env.tpl')" ]
}

@test "setup: committed hash files stop nothing and no line is added twice (T20261230-407320)" {
  _git_setup
  echo x >"$REPO/.env.sha256"; echo x >"$REPO/.env.tpl.sha256"
  git -C "$REPO" add -f .env.sha256 .env.tpl.sha256
  _full_setup
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cp "$REPO/.gitignore" "$BATS_TEST_TMPDIR/first"
  _full_setup
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$REPO/.gitignore" "$BATS_TEST_TMPDIR/first"
}

@test "setup: a tracked .env gets no secrets written into it (T20261230-407320)" {
  _git_setup
  echo "FOO=example" >"$REPO/.env"
  git -C "$REPO" add -f .env
  _full_setup
  [ "$status" -ne 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$REPO/.env")" = "FOO=example" ]
  [[ "$output" == *"git rm --cached .env"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/op_calls" ]
}

@test "refresh-env --check does not sweep (read-only)" {
  _re_setup
  : >"$REPO/.env.tmp.OLD123"; touch -t 202001010000 "$REPO/.env.tmp.OLD123"
  run env PATH="$STUB_BIN" bash -c "source '$REFRESH'; refresh-env --check '$REPO' 2>&1"
  [ -e "$REPO/.env.tmp.OLD123" ]
}
