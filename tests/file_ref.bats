#!/usr/bin/env bats
# Tests for agent-pairing/scripts/file-ref.sh: full file references (T20261219-160174).
# A merged, unmodified file gets a default-branch GitHub URL; everything else its absolute path.

load test_helper
FR="$REPO_ROOT/agent-pairing/scripts/file-ref.sh"

setup() {
  T="$(cd "$BATS_TEST_TMPDIR" && pwd -P)"   # physical path: macOS /var is a symlink
  export HOME="$T/home"; mkdir -p "$HOME"
  export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
  git config --global user.email t@t; git config --global user.name t
  git config --global init.defaultBranch main
  BARE="$T/origin.git"; REPO="$T/work"
  mk_repo main
}

# mk_repo <default-branch>: bare origin (github.com URL rewritten to it) + clone with merged docs/a.md
mk_repo() {
  local def="$1"
  rm -rf "$BARE" "$REPO"; git init -q --bare -b "$def" "$BARE"
  git clone -q "$BARE" "$REPO" 2>/dev/null
  git -C "$REPO" checkout -q -b "$def"
  mkdir -p "$REPO/docs"; echo one > "$REPO/docs/a.md"; echo x > "$REPO/docs/b.md"
  git -C "$REPO" add -A; git -C "$REPO" commit -qm init; git -C "$REPO" push -q origin "$def"
  git config --global "url.$BARE.insteadOf" "https://github.com/acme/widgets.git"
  git -C "$REPO" remote set-url origin https://github.com/acme/widgets.git
  git -C "$REPO" fetch -q origin; git -C "$REPO" remote set-head origin "$def" >/dev/null
}

@test "merged unmodified file: default-branch URL, no sha" {
  cd "$REPO"; run bash "$FR" docs/a.md
  [ "$status" -eq 0 ]; [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
}

@test "line anchor on a URL, and :n on an absolute path" {
  cd "$REPO"; run bash "$FR" docs/a.md --line 7
  [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md#L7" ]
  echo more >> docs/a.md; run bash "$FR" docs/a.md --line 7
  [ "$output" = "$REPO/docs/a.md:7" ]
}

@test "locally modified file: absolute path" {
  cd "$REPO"; echo more >> docs/a.md; run bash "$FR" docs/a.md
  [ "$status" -eq 0 ]; [ "$output" = "$REPO/docs/a.md" ]
}

@test "untracked file: absolute path" {
  cd "$REPO"; echo n > new.md; run bash "$FR" new.md
  [ "$output" = "$REPO/new.md" ]
}

@test "file only on a feature branch (committed, pushed, not merged): absolute path" {
  cd "$REPO"; git checkout -q -b feat; echo f > f.md; git add f.md; git commit -qm f; git push -q origin feat
  run bash "$FR" f.md; [ "$output" = "$REPO/f.md" ]
}

@test "file in a /tmp clone that is not merged: absolute path" {
  local c="$T/tmpclone"; git clone -q "$BARE" "$c" 2>/dev/null
  git -C "$c" remote set-url origin https://github.com/acme/widgets.git
  echo t > "$c/t.md"; run bash "$FR" "$c/t.md"; [ "$output" = "$c/t.md" ]
}

@test "relative with ./ and .., and ~ inputs resolve to absolute or URL" {
  cd "$REPO/docs"; run bash "$FR" ../docs/a.md
  [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
  echo n > "$HOME/n.txt"; run bash "$FR" '~/n.txt'; [ "$output" = "$HOME/n.txt" ]
}

@test "bare name: one match resolves, several or none exit non-zero" {
  cd "$REPO"; run bash "$FR" a.md
  [ "$status" -eq 0 ]; [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
  mkdir -p other; echo y > other/a.md; git add other; git commit -qm o
  run bash "$FR" a.md; [ "$status" -ne 0 ]
  run bash "$FR" nothere.md; [ "$status" -ne 0 ]
}

@test "non-main default branch names that branch in the URL" {
  mk_repo trunk; cd "$REPO"; run bash "$FR" docs/a.md
  [ "$output" = "https://github.com/acme/widgets/blob/trunk/docs/a.md" ]
}

@test "non-GitHub origin and a file outside any repo: absolute path" {
  cd "$REPO"; git remote set-url origin https://gitlab.example.com/acme/widgets.git
  run bash "$FR" docs/a.md; [ "$output" = "$REPO/docs/a.md" ]
  echo o > "$HOME/o.txt"; cd "$HOME"; run bash "$FR" o.txt; [ "$output" = "$HOME/o.txt" ]
}

@test "file deleted locally but on origin default: absolute path" {
  cd "$REPO"; rm docs/a.md; run bash "$FR" docs/a.md
  [ "$status" -eq 0 ]; [ "$output" = "$REPO/docs/a.md" ]
}

@test "fetch failure still resolves from the cached origin ref, with a warning" {
  cd "$REPO"; git config --global --unset "url.$BARE.insteadOf"
  git config --global "url.$T/gone.git.insteadOf" "https://github.com/acme/widgets.git"
  run bash "$FR" docs/a.md
  [ "$status" -eq 0 ]; [[ "$output" == *"https://github.com/acme/widgets/blob/main/docs/a.md"* ]]
}

@test "usage errors exit 2; a path that never existed exits 1" {
  cd "$REPO"
  run bash "$FR"; [ "$status" -eq 2 ]
  run bash "$FR" docs/a.md --line; [ "$status" -eq 2 ]
  run bash "$FR" docs/a.md --line x; [ "$status" -eq 2 ]
  run bash "$FR" docs/a.md docs/b.md; [ "$status" -eq 2 ]
  run bash "$FR" docs/zzz.md; [ "$status" -eq 1 ]
}

@test "bare name from a subdirectory searches the whole repo" {
  cd "$REPO/docs"; run bash "$FR" a.md
  [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
}

@test "ssh, user@ and trailing-slash GitHub origins give a URL; special characters are encoded" {
  cd "$REPO"
  for u in git@github.com:acme/widgets.git ssh://git@github.com:22/acme/widgets.git https://me@github.com/acme/widgets/; do
    git remote set-url origin "$u"; run bash -c "bash '$FR' docs/a.md 2>/dev/null"
    [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
  done
  git remote set-url origin https://github.com/acme/widgets.git
  echo s > "docs/a b#1.md"; git add docs; git commit -qm sp; git push -q origin main
  run bash "$FR" "docs/a b#1.md"; [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a%20b%231.md" ]
  echo c > "docs/中.md"; git add docs; git commit -qm cn; git push -q origin main
  LC_ALL=en_US.UTF-8 run bash "$FR" "docs/中.md"; [ "$output" = "https://github.com/acme/widgets/blob/main/docs/%E4%B8%AD.md" ]
  run bash "$FR" docs/a.md --line ""; [ "$status" -eq 2 ]
}

@test "fetch failure warns on stderr" {
  cd "$REPO"; git config --global "url.$T/gone.git.insteadOf" "https://github.com/acme/widgets.git"
  git config --global --unset "url.$BARE.insteadOf"
  run bash -c "bash '$FR' docs/a.md 2>&1 >/dev/null"; [[ "$output" == *"fetch failed"* ]]
}

@test "persona and job prompt carry the rule and the persona stays under the cap" {
  local f="$REPO_ROOT/agent-pairing/assets/ccxp-agent.md" j="$REPO_ROOT/agent-pairing/job-prompt.md" d="$REPO_ROOT/agent-pairing/file-references.md"
  grep -q 'file-ref.sh' "$f"; grep -q 'file-ref.sh' "$j"; [ -f "$d" ]
  grep -q 'never a bare filename, relative path or `~` path' "$f"
  grep -q 'never a bare filename, relative path or `~` path' "$j"
  [ "$(wc -c < "$f")" -lt 48500 ]
}

@test "an SSH host alias of github.com gives a URL (T20261230-324379)" {
  cd "$REPO"
  printf '#!/bin/sh\ncase "$2" in github-work) echo "hostname github.com" ;; *) echo "hostname $2" ;; esac\n' > "$BATS_TEST_TMPDIR/ssh-stub"
  chmod +x "$BATS_TEST_TMPDIR/ssh-stub"
  export CCXP_SSH="$BATS_TEST_TMPDIR/ssh-stub"
  git remote set-url origin git@github-work:acme/widgets.git
  run bash -c "bash '$FR' docs/a.md 2>/dev/null"
  [ "$output" = "https://github.com/acme/widgets/blob/main/docs/a.md" ]
}
