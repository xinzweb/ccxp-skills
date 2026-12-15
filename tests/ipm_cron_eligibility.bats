#!/usr/bin/env bats
# T20260820-227478 / T20261212-157032: /ipm step 2's cron-mode eligibility filter is
# ipm/scripts/ipm-eligible.sh. It keeps a second admission path for retro-filed Open
# tasks and keeps excluding every other Open task. Temp fixtures only.

load test_helper

setup() {
  ELIG="$REPO_ROOT/ipm/scripts/ipm-eligible.sh"
  TODO="$BATS_TEST_TMPDIR/TODO"
  mkdir -p "$TODO"
}

# mk_task <id> <status> <est> <source> [extra body line]
mk_task() {
  {
    printf -- '---\nstatus: %s\n' "$2"
    [ -n "$3" ] && printf 'estimation: %s\n' "$3"
    printf 'source: %s\ndescription: d\n---\n\n# %s: Title\n' "$4" "$1"
    [ -n "${5:-}" ] && printf '\n%s\n' "$5"
    return 0
  } > "$TODO/$1-slug.md"
}

verdict() { "$ELIG" "$TODO/$1"-*.md | cut -f1; }

@test "Design with estimation is eligible" {
  mk_task T20261201-000001 Design 2 "user"
  [ "$(verdict T20261201-000001)" = eligible ]
}

@test "Design without estimation is excluded" {
  mk_task T20261201-000002 Design "" "user"
  [ "$(verdict T20261201-000002)" = excluded ]
}

@test "Open with Retro source and estimation is eligible" {
  mk_task T20261201-000003 Open 1 "Retro 2026-12-11"
  [ "$(verdict T20261201-000003)" = eligible ]
}

@test "Open with Retro source but no estimation is excluded" {
  mk_task T20261201-000004 Open "" "Retro 2026-12-11"
  [ "$(verdict T20261201-000004)" = excluded ]
}

@test "Open with Retro source and Category: quality is excluded" {
  mk_task T20261201-000005 Open 1 "Retro 2026-12-11" "Category: quality, restore the metric"
  [ "$(verdict T20261201-000005)" = excluded ]
}

@test "Open with Retro source and Category: process is eligible" {
  mk_task T20261201-000006 Open 1 "Retro 2026-12-11" "Category: process"
  [ "$(verdict T20261201-000006)" = eligible ]
}

@test "every other Open task stays excluded" {
  mk_task T20261201-000007 Open 2 "user"
  mk_task T20261201-000008 Open 2 "T20261211-179014 survey of Retro notes"
  [ "$(verdict T20261201-000007)" = excluded ]
  [ "$(verdict T20261201-000008)" = excluded ]
}

@test "other statuses are excluded even with a Retro source" {
  mk_task T20261201-000009 "In Progress" 1 "Retro 2026-12-11"
  mk_task T20261201-000010 Review 1 "Retro 2026-12-11"
  [ "$(verdict T20261201-000009)" = excluded ]
  [ "$(verdict T20261201-000010)" = excluded ]
}

@test "output is one tab-separated line per file with id and reason" {
  mk_task T20261201-000011 Design 2 "user"
  mk_task T20261201-000012 Open 2 "user"
  run "$ELIG" "$TODO"/T20261201-000011-slug.md "$TODO"/T20261201-000012-slug.md
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  IFS=$'\t' read -r v id reason <<<"${lines[0]}"
  [ "$v" = eligible ]
  [ "$id" = T20261201-000011 ]
  [ -n "$reason" ]
  IFS=$'\t' read -r v id reason <<<"${lines[1]}"
  [ "$v" = excluded ]
  [ "$id" = T20261201-000012 ]
  [ -n "$reason" ]
}

@test "a missing file prints missing and exits 3 after the rest" {
  mk_task T20261201-000013 Design 2 "user"
  run "$ELIG" "$TODO/nope.md" "$TODO"/T20261201-000013-slug.md
  [ "$status" -eq 3 ]
  [ "${lines[0]}" = "$(printf 'missing\t%s' "$TODO/nope.md")" ]
  [[ "${lines[1]}" == eligible* ]]
}

@test "no arguments is a usage error" {
  run "$ELIG"
  [ "$status" -eq 2 ]
}

@test "the tag and the Retro prefix are case-sensitive, as the prose is" {
  mk_task T20261201-000015 Open 1 "Retro 2026-12-11" "Category: Quality"
  mk_task T20261201-000016 Open 1 "retro 2026-12-11"
  [ "$(verdict T20261201-000015)" = eligible ]
  [ "$(verdict T20261201-000016)" = excluded ]
}

@test "--help prints the header and exits 0" {
  run "$ELIG" --help
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == *ipm-eligible.sh* ]]
  [[ "${lines[-1]}" == "# Usage: ipm-eligible.sh <task-file>..." ]]
}

@test "a Design-looking line in the body does not count as frontmatter" {
  {
    printf -- '---\nstatus: Open\nestimation: 1\nsource: user\n---\n\n# T20261201-000014: t\n\nstatus: Design\n'
  } > "$TODO/T20261201-000014-slug.md"
  [ "$(verdict T20261201-000014)" = excluded ]
}

@test "SKILL.md step 2 calls the script and no longer restates the rule inline" {
  grep -q 'ipm/scripts/ipm-eligible.sh' "$REPO_ROOT/ipm/SKILL.md"
  ! grep -q 'drop any `Open` candidate (no interactive pre-IPM design pass ran' "$REPO_ROOT/ipm/SKILL.md"
}

@test "SKILL.md still states the Design and Retro admission paths" {
  SECTION="$(sed -n '/Cron-mode eligibility filter/,/^### 3 /p' "$REPO_ROOT/ipm/SKILL.md")"
  [[ "$SECTION" == *'`status: Design` with a non-empty `estimation`'* ]]
  [[ "$SECTION" == *'`Open` whose `source:` begins "Retro" with a non-empty `estimation` and no `Category: quality` tag'* ]]
  [[ "$SECTION" == *'Every other `Open` task stays excluded'* ]]
}
