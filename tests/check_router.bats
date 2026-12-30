#!/usr/bin/env bats
# /check router and the deprecated aliases it replaced (T20261220-277266, router recipe).

load test_helper

PAIRS="
  design design-score
  probe quality-probe
  secrets secrets-check
  docs proof-read
  done verification-before-completion
"

fm_line() { # fm_line <file> <key>: the frontmatter value
  awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} index($0,k":")==1{sub(k": *","");print;exit}' "$1"
}

@test "router: /check holds only the verb table and each verb file exists" {
  R="$REPO_ROOT/check/SKILL.md"
  [ "$(fm_line "$R" name)" = "check" ]
  [[ "$(fm_line "$R" description)" == *"Use when the user explicitly asks"* || "$(fm_line "$R" description)" == *"Use when on macOS"* ]]
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ -f "$REPO_ROOT/check/verbs/$verb.md" ]
    grep -q "verbs/$verb.md" "$R"
  done
  grep -q 'Never default to a verb' "$R"
  [ "$(wc -c < "$R")" -lt 4000 ]
}

@test "router: the verb table is not printed by any verb file" {
  ! grep -ql 'No verb: print the table' "$REPO_ROOT"/check/verbs/*.md
}

@test "alias: every old skill is a thin forwarder that runs the shared notice first" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "check" ] && continue
    A="$REPO_ROOT/$old/SKILL.md"
    [ "$(fm_line "$A" name)" = "$old" ]
    [[ "$(fm_line "$A" description)" == *"Use when the user types /$old: deprecated alias for /check $verb, use /check $verb instead"* ]]
    grep -q "_alias/notice.sh $old check $verb" "$A"
    grep -q "check/verbs/$verb.md" "$A"
    n1="$(grep -n 'notice.sh' "$A" | head -1 | cut -d: -f1)"
    n2="$(grep -n 'verbs/' "$A" | tail -1 | cut -d: -f1)"
    [ "$n1" -lt "$n2" ]
    [ "$(wc -l < "$A")" -le 25 ]
  done
}

@test "alias: the notice each alias prints is the shared sentence" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "check" ] && continue
    run bash "$REPO_ROOT/_alias/notice.sh" "$old" check "$verb"
    [ "$status" -eq 0 ]
    [ "$output" = "/$old is deprecated, use /check $verb instead; it will be removed in the next major release." ]
  done
}

@test "registry: each alias has a DEPRECATIONS row naming the removal task" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "check" ] && continue
    row="$(grep -E "^\\| $old-alias \\|" "$REPO_ROOT/dev/DEPRECATIONS.md")"
    [ -n "$row" ]
    [[ "$row" == *"T20261220-170310"* ]]
  done
}

@test "router: /check skills is offered, has its verb file, its scripts and the usage wait" {
  R="$REPO_ROOT/check/SKILL.md"
  V="$REPO_ROOT/check/verbs/skills.md"
  [[ "$(fm_line "$R" argument-hint)" == *"skills"* ]]
  grep -q 'verbs/skills.md' "$R"
  grep -q 'skills_check.py scan' "$V"
  grep -q 'skills_check.py gate' "$V"
  grep -q 'usage-mode.sh' "$V"
  grep -q 'mends nothing' "$V"
}
