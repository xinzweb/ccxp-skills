#!/usr/bin/env bats
# reads-task-notes: scans the whole tree or a task note, so CI runs it on task-note PRs too (tests.yml notes-tests)
# /repo conventions routing (T20261217-108227); the alias was removed in 10.0.0 (T20261217-263461).
# The conventions logic lives in repo/verbs/conventions.md; scripts and templates stay under
# repo-conventions/ so no existing path breaks.

load test_helper

REPO_MD() { echo "$REPO_ROOT/repo/SKILL.md"; }
VERB_MD() { echo "$REPO_ROOT/repo/verbs/conventions.md"; }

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
  old="repo""-conventions"
  ! grep -qE "(^|[^/[:alnum:]_.~-])/${old}([^/[:alnum:]_-]|\$)" "$(VERB_MD)"
}

@test "routing: every script and template the verb file names still exists at its old path" {
  paths="$(grep -oE '<skills-root>/repo-conventions/[A-Za-z0-9_./-]+' "$(VERB_MD)" | sed 's|<skills-root>/||' | sort -u)"
  [ -n "$paths" ]
  for p in $paths; do
    [ -e "$REPO_ROOT/$p" ] || { echo "missing: $p"; false; }
  done
}

@test "docs: no file points at the old SKILL.md for a rule that moved to the verb file" {
  ! git -C "$REPO_ROOT" grep -nE 'repo-conventions/SKILL\.md' -- . ':!dev/JOURNAL' ':!dev/TODO' ':!dev/PARKING' ':!dev/quality' ':!tests/repo_conventions_alias.bats' ':!repo-conventions/scripts/task_aliases_exempt.json'
}

@test "library: every old path still works (lint.sh, mode.sh, templates) so nothing else had to move" {
  for f in scripts/lint.sh scripts/mode.sh scripts/lint_tasks.py scripts/lint_refs.py scripts/lint_deprecations.py \
           templates/CLAUDE.md templates/guidelines.md templates/task.md templates/DEPRECATIONS.md; do
    [ -f "$REPO_ROOT/repo-conventions/$f" ]
  done
  bash -n "$REPO_ROOT/repo-conventions/scripts/lint.sh"
  bash -n "$REPO_ROOT/repo-conventions/scripts/mode.sh"
}

