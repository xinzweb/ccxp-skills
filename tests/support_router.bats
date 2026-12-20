#!/usr/bin/env bats
# /support router and the deprecated /customer-support alias (T20261220-660896, router recipe).
# The lifecycle body lives in support/lifecycle.md; each verb file points at its sections.

load test_helper

VERBS="run triage start deliver links request-confirm accept sweep autoclose reject block unblock needs-upstream audit"

fm_line() { # fm_line <file> <key>: the frontmatter value
  awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} index($0,k":")==1{sub(k": *","");print;exit}' "$1"
}

@test "router: /support lists every verb of the old skill, each with an existing verb file" {
  R="$REPO_ROOT/support/SKILL.md"
  [ "$(fm_line "$R" name)" = "support" ]
  [[ "$(fm_line "$R" description)" == *"Use when the user explicitly asks"* ]]
  for v in $VERBS; do
    [ -f "$REPO_ROOT/support/verbs/$v.md" ]
    grep -q "verbs/$v.md" "$R"
    grep -q "transition.sh $v\|/support $v\|run.md\|lifecycle.md" "$REPO_ROOT/support/verbs/$v.md"
  done
  grep -q 'Never default to a verb' "$R"
  [ "$(wc -c < "$R")" -lt 5000 ]
}

@test "router: every subcommand the old argument-hint listed is a verb" {
  for v in run triage start deliver request-confirm accept reject block unblock needs-upstream audit links sweep autoclose; do
    grep -q "^| \`$v" "$REPO_ROOT/support/SKILL.md"
  done
}

@test "router: the lifecycle body keeps the gates and its relative links resolve" {
  L="$REPO_ROOT/support/lifecycle.md"
  grep -q 'evidence gate' "$L"
  grep -q 'identity gate' "$L"
  grep -q 'transition.sh' "$L"
  links="$(grep -oE '\]\((\.\./|[a-z_]+\.md)[^)#]*' "$L" | sed 's/^](//' | sort -u)"
  for p in $links; do [ -e "$REPO_ROOT/support/$p" ] || { echo "broken link: $p"; false; }; done
}

@test "alias: /customer-support forwards to /support with the shared notice first" {
  A="$REPO_ROOT/customer-support/SKILL.md"
  [ "$(fm_line "$A" name)" = "customer-support" ]
  [[ "$(fm_line "$A" description)" == *"Use when the user types /customer-support: deprecated alias for /support <verb>, use /support <verb> instead"* ]]
  grep -q '_alias/notice.sh customer-support support <verb>' "$A"
  grep -q 'support/verbs/<verb>.md' "$A"
  [ "$(wc -l < "$A")" -le 25 ]
  run bash "$REPO_ROOT/_alias/notice.sh" customer-support support triage
  [ "$output" = "/customer-support is deprecated, use /support triage instead; it will be removed in the next major release." ]
}

@test "alias: the scripts and run.md stay where the tests and the lifecycle expect them" {
  for f in scripts/transition.sh scripts/audit.sh scripts/sweep.sh run.md; do
    [ -f "$REPO_ROOT/customer-support/$f" ]
  done
}

@test "registry: the alias has a DEPRECATIONS row naming the removal task" {
  row="$(grep -E '^\| customer-support-alias \|' "$REPO_ROOT/dev/DEPRECATIONS.md")"
  [ -n "$row" ]
  [[ "$row" == *"T20261220-170310"* ]]
}
