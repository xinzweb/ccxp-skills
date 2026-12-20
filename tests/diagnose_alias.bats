#!/usr/bin/env bats
# /diagnose (tier-1 verb skill) and the deprecated /diagnosing-bugs alias (T20261220-279121).

load test_helper

fm_line() { # fm_line <file> <key>: the frontmatter value
  awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} index($0,k":")==1{sub(k": *","");print;exit}' "$1"
}

@test "diagnose: the renamed skill keeps the body and the Use-when description" {
  D="$REPO_ROOT/diagnose/SKILL.md"
  [ "$(fm_line "$D" name)" = "diagnose" ]
  [[ "$(fm_line "$D" description)" == "Use when implementation gets stuck"* ]]
  [ "$(wc -c < "$D")" -gt 4000 ]
}

@test "alias: /diagnosing-bugs forwards to /diagnose with the shared notice first" {
  A="$REPO_ROOT/diagnosing-bugs/SKILL.md"
  [ "$(fm_line "$A" name)" = "diagnosing-bugs" ]
  [[ "$(fm_line "$A" description)" == *"Use when the user types /diagnosing-bugs: deprecated alias for /diagnose, use /diagnose instead"* ]]
  grep -q '_alias/notice.sh diagnosing-bugs diagnose' "$A"
  grep -q 'diagnose/SKILL.md' "$A"
  [ "$(wc -l < "$A")" -le 25 ]
  run bash "$REPO_ROOT/_alias/notice.sh" diagnosing-bugs diagnose
  [ "$output" = "/diagnosing-bugs is deprecated, use /diagnose instead; it will be removed in the next major release." ]
}

@test "registry: the alias has a DEPRECATIONS row naming the removal task" {
  row="$(grep -E '^\| diagnosing-bugs-alias \|' "$REPO_ROOT/dev/DEPRECATIONS.md")"
  [ -n "$row" ]
  [[ "$row" == *"T20261220-170310"* ]]
}
