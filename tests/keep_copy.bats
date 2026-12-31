#!/usr/bin/env bats
# _files/keep-copy.sh: the copy a script keeps before it writes over a file of the user's (T20261230-172672).

load test_helper

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
KEEP="$REPO_ROOT/_files/keep-copy.sh"

_mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

@test "copies a file, prints the copy and never writes over an older copy" {
  cd "$BATS_TEST_TMPDIR"
  echo one >note.md
  run bash "$KEEP" note.md
  [ "$status" -eq 0 ]
  local first="$output"
  echo two >note.md
  run bash "$KEEP" note.md
  [ "$status" -eq 0 ]
  [ "$output" != "$first" ]
  [ "$(cat "$first")" = one ]
  [ "$(cat "$output")" = two ]
}

@test "copies a folder, and says nothing for a path that is not there" {
  cd "$BATS_TEST_TMPDIR"
  mkdir media
  echo pic >media/a.png
  run bash "$KEEP" media
  [ "$status" -eq 0 ]
  [ "$(cat "$output/a.png")" = pic ]
  run bash "$KEEP" nothing-here
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "--secret: mode 600 and git-ignored, also from a subfolder of the work tree" {
  cd "$BATS_TEST_TMPDIR"
  git init -q work
  mkdir work/sub
  echo token >work/sub/settings.json
  chmod 644 work/sub/settings.json
  run bash "$KEEP" --secret "$BATS_TEST_TMPDIR/work/sub/settings.json"
  [ "$status" -eq 0 ]
  [ "$(_mode "$output")" = 600 ]
  [ -z "$(git -C work status --porcelain -- "sub/${output##*/}")" ]
  [ ! -e work/sub/.gitignore ]
}

@test "--secret: ignored also where .gitignore is a link, which git does not read" {
  cd "$BATS_TEST_TMPDIR"
  git init -q work
  : >shared-ignore
  ln -s ../shared-ignore work/.gitignore
  echo token >work/settings.json
  run bash "$KEEP" --secret work/settings.json
  [ "$status" -eq 0 ]
  git -C work check-ignore -q "${output##*/}"
  [ ! -s shared-ignore ]
}

@test "--secret: ignored also where an earlier ! pattern asks for the name" {
  cd "$BATS_TEST_TMPDIR"
  git init -q work
  printf '.env*\n!.env.*' >work/.gitignore   # no final newline
  echo token >work/.env
  run bash "$KEEP" --secret work/.env
  [ "$status" -eq 0 ]
  git -C work check-ignore -q "${output##*/}"
  grep -qxF '!.env.*' work/.gitignore
}

@test "--secret: no copy when git cannot be made to ignore it" {
  cd "$BATS_TEST_TMPDIR"
  git init -q work
  mv work/.git/info/exclude work/.git/info/exclude.aside 2>/dev/null || mkdir -p work/.git/info
  mkdir work/.git/info/exclude   # nothing can be appended to it
  echo token >work/settings.json
  run bash "$KEEP" --secret work/settings.json
  [ "$status" -eq 1 ]
  [ -z "$(find work -name 'settings.json.bak-*')" ]
}

@test "target follows a chain of links, relative ones too" {
  cd "$BATS_TEST_TMPDIR"
  mkdir real
  echo x >real/file
  ln -s real/file one
  ln -s one two
  run bash "$KEEP" target two
  [ "$status" -eq 0 ]
  [ "$output" = "./real/file" ]
}
