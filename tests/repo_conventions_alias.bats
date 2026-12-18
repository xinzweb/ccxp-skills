#!/usr/bin/env bats
# /repo conventions routing and the deprecated /repo-conventions alias (T20261217-108227).
# The conventions logic lives in repo/verbs/conventions.md; scripts and templates stay under
# repo-conventions/ so no existing path breaks.

load test_helper

REPO_MD() { echo "$REPO_ROOT/repo/SKILL.md"; }
VERB_MD() { echo "$REPO_ROOT/repo/verbs/conventions.md"; }
ALIAS_MD() { echo "$REPO_ROOT/repo-conventions/SKILL.md"; }
NOTICE_SH() { echo "$REPO_ROOT/repo-conventions/scripts/deprecated.sh"; }

fm_line() { # fm_line <file> <key>: the frontmatter value
  awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} index($0,k":")==1{sub(k": *","");print;exit}' "$1"
}

@test "routing: /repo lists the conventions verb in its hint, description and Argument" {
  [[ "$(fm_line "$(REPO_MD)" argument-hint)" == *"conventions [check|sync|show|setup"* ]]
  [[ "$(fm_line "$(REPO_MD)" description)" == *conventions* ]]
  grep -q '^- `conventions \[check|sync|show|setup\]`' "$(REPO_MD)"
}

@test "routing: /repo conventions reads the verb file, and that file exists" {
  grep -q 'Read `<skills-root>/repo/verbs/conventions.md`' "$(REPO_MD)"
  [ -f "$(VERB_MD)" ]
}

@test "routing: the verb file keeps every sub-mode of the old skill" {
  for mode in check sync show setup; do
    grep -q "^- \`/repo conventions $mode" "$(VERB_MD)"
  done
  grep -q '^### `check` (lint)' "$(VERB_MD)"
  grep -q '^### `sync` (templates)' "$(VERB_MD)"
  grep -q '^### `show` (default)' "$(VERB_MD)"
  grep -q '^### `setup \[team|solo\]`' "$(VERB_MD)"
}

@test "routing: the verb file states the new name, never the old slash command" {
  ! grep -qE '(^|[^/[:alnum:]_.~-])/repo-conventions([^/[:alnum:]_-]|$)' "$(VERB_MD)"
}

@test "routing: every script and template the verb file names still exists at its old path" {
  paths="$(grep -oE '<skills-root>/repo-conventions/[A-Za-z0-9_./-]+' "$(VERB_MD)" | sed 's|<skills-root>/||' | sort -u)"
  [ -n "$paths" ]
  for p in $paths; do
    [ -e "$REPO_ROOT/$p" ] || { echo "missing: $p"; false; }
  done
}

@test "alias: /repo-conventions is a deprecated-alias skill with the same argument hint" {
  [ "$(fm_line "$(ALIAS_MD)" name)" = "repo-conventions" ]
  [[ "$(fm_line "$(ALIAS_MD)" description)" == *"Use when the user types /repo-conventions: deprecated alias for /repo conventions"* ]]
  [ "$(fm_line "$(ALIAS_MD)" argument-hint)" = '"[check|sync|show|setup {team|solo}]"' ]
}

@test "alias: step 1 prints the notice, step 2 follows the same verb file" {
  grep -q 'repo-conventions/scripts/deprecated.sh` and show its output' "$(ALIAS_MD)"
  grep -q 'Read `<skills-root>/repo/verbs/conventions.md` and follow it' "$(ALIAS_MD)"
  # the notice comes before the verb file
  n1="$(grep -n 'deprecated.sh' "$(ALIAS_MD)" | head -1 | cut -d: -f1)"
  n2="$(grep -n 'verbs/conventions.md' "$(ALIAS_MD)" | head -1 | cut -d: -f1)"
  [ "$n1" -lt "$n2" ]
}

@test "docs: no file points at the old SKILL.md for a rule that moved to the verb file" {
  ! git -C "$REPO_ROOT" grep -nE 'repo-conventions/SKILL\.md' -- . ':!dev/JOURNAL' ':!dev/TODO' ':!dev/PARKING' ':!dev/quality' ':!tests/repo_conventions_alias.bats' ':!repo-conventions/scripts/task_aliases_exempt.json'
}

@test "alias: the notice is one line that says it moved and when it goes" {
  run bash "$(NOTICE_SH)"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == "/repo-conventions moved to /repo conventions;"* ]]
  [[ "$output" == *"deprecated"* ]]
  [[ "$output" == *"removed in the next major release"* ]]
}

@test "alias: the notice helper is sourceable and prints nothing on source" {
  run bash -c "source '$(NOTICE_SH)'; declare -F repo-conventions-deprecated-notice"
  [ "$status" -eq 0 ]
  [ "$output" = "repo-conventions-deprecated-notice" ]
}

@test "alias: every old path still works (lint.sh, mode.sh, templates) so nothing else had to move" {
  for f in scripts/lint.sh scripts/mode.sh scripts/lint_tasks.py scripts/lint_refs.py scripts/lint_deprecations.py \
           templates/CLAUDE.md templates/guidelines.md templates/task.md templates/DEPRECATIONS.md; do
    [ -f "$REPO_ROOT/repo-conventions/$f" ]
  done
  bash -n "$REPO_ROOT/repo-conventions/scripts/lint.sh"
  bash -n "$REPO_ROOT/repo-conventions/scripts/mode.sh"
}

@test "registry: the alias has a row with since next, remove in next MAJOR and a removal task on disk" {
  row="$(grep -E '^\| repo-conventions-alias \|' "$REPO_ROOT/dev/DEPRECATIONS.md")"
  [ -n "$row" ]
  [[ "$row" == *"| name |"* ]]
  [[ "$row" == *"| /repo conventions |"* || "$row" == *'`/repo conventions`'* ]]
  [[ "$row" == *"| next | next MAJOR |"* || "$row" =~ \|\ [0-9]+\.[0-9]+\.[0-9]+\ \|\ next\ MAJOR\ \| ]]
  task="$(grep -oE 'T[0-9]{8}-[0-9]{6}' <<<"$row" | head -1)"
  ls "$REPO_ROOT"/dev/PARKING/"$task"-*.md "$REPO_ROOT"/dev/TODO/"$task"-*.md 2>/dev/null | grep -q .
}
