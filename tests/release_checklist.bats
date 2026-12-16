#!/usr/bin/env bats
# migrate/scripts/release-checklist.sh (T20261215-215382; upgrades.md section 7). Every fixture is a git repo under
# $BATS_TEST_TMPDIR: tags, a registry and migration units are made there, nothing reads or writes a real profile or repo.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  RC="$REPO_ROOT/migrate/scripts/release-checklist.sh"
  FX="$BATS_TEST_TMPDIR/fx"
  mkdir -p "$FX/dev" "$FX/migrate/migrations"
  git -C "$FX" init -q -b main
  git_identity "$FX"
}

# commit_all <message> [tag]
commit_all() {
  git -C "$FX" add -A
  git -C "$FX" commit -q --allow-empty -m "$1"
  [ -z "${2:-}" ] || git -C "$FX" tag "ccxp-skills--v$2"
}

# registry <row>... : writes dev/DEPRECATIONS.md with the given rows (each "id|what|kind|use|since|remove in|task|gate")
registry() {
  {
    printf '# Deprecations\n\n| id | what | kind | use instead | since | remove in | removal task | gate |\n|---|---|---|---|---|---|---|---|\n'
    local r
    for r in "$@"; do printf '| %s |\n' "${r//|/ | }"; done
  } > "$FX/dev/DEPRECATIONS.md"
}

# unit <file-name> <title>
unit() {
  printf '#!/usr/bin/env bash\n[ "${1:-}" = title ] && echo "%s"\nexit 0\n' "$2" > "$FX/migrate/migrations/$1"
}

# a repo that already shipped 7.8.0, 7.9.0 and 7.9.1
shipped() {
  unit 7.8.0-old.sh "old data"
  registry
  commit_all "first" 7.8.0
  commit_all "second" 7.9.0
  commit_all "third" 7.9.1
}

@test "clean repo: nothing due, exit 0, skeleton still printed" {
  shipped
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"# Release checklist for 7.10.0 (last release: 7.9.1)"* ]]
  [[ "$output" == *"## Release notes skeleton"* ]]
  [[ "$output" == *"### Owner steps after updating"* ]]
  [[ "$output" == *'Run `/migrate` until'* ]]
  [[ "$output" != *"WRONG NUMBER"* ]]
}

@test "a row due at a MAJOR with a release inside its window is listed under Due" {
  shipped
  registry 'old-name|the old name|name|new name|7.8.0|8.0.0|T20261201-000001|'
  commit_all "row"
  run bash "$RC" 8.0.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Due"*"- old-name: remove in 8.0.0"* ]]
  [[ "$output" == *"### Removed"*"- old-name: the old name"* ]]
}

@test "the same row is not due below its version" {
  shipped
  registry 'old-name|the old name|name|new name|7.8.0|8.0.0|T20261201-000001|'
  commit_all "row"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" != *"old-name"* ]]
}

@test "a row due with no release between since and the cut is Too early" {
  shipped
  registry 'young|a young name|name|new name|7.9.1|8.0.0|T20261201-000002|'
  commit_all "row"
  run bash "$RC" 8.0.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Too early"*"- young: remove in 8.0.0 but no release lies between 7.9.1 and 8.0.0"* ]]
  [[ "$output" != *"- young: remove in 8.0.0 (task"* ]]
}

@test "next MAJOR is due only when the version being cut is a MAJOR" {
  shipped
  registry 'later|a later one|key|other|7.8.0|next MAJOR|T20261201-000003|'
  commit_all "row"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  run bash "$RC" 8.0.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"- later: remove in next MAJOR"* ]]
}

@test "since: next left in a row is reported and the Deprecated block carries the row" {
  shipped
  registry 'fresh|a fresh deprecation|behaviour|the new way|next|8.0.0|T20261201-000004|'
  commit_all "row"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *'## Leftover `next`'*"- fresh: since is \`next\`; the bump PR sets it to 7.10.0"* ]]
  [[ "$output" == *"### Deprecated"*"- fresh: a fresh deprecation; use instead: the new way; removal in 8.0.0 (task T20261201-000004)"* ]]
}

@test "a row announced in this very version is in Deprecated without being a leftover" {
  shipped
  registry 'fresh|a fresh deprecation|behaviour|the new way|7.10.0|8.0.0|T20261201-000004|'
  commit_all "row"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"### Deprecated"*"- fresh: a fresh deprecation"* ]]
}

@test "units added since the last tag are listed with their title; a fitting number is ok" {
  shipped
  unit 7.10.0-good.sh "good step"
  commit_all "unit"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Units added"*"- 7.10.0-good: good step [ok]"* ]]
  [[ "$output" == *"### Migrations due"*"- 7.10.0-good: good step"* ]]
  [[ "$output" != *"7.8.0-old"* ]]
}

@test "a unit number not above the last tag, or above the version being cut, is a finding" {
  shipped
  unit 7.9.0-stale.sh "stale"
  unit 9.0.0-future.sh "future"
  unit nonsense.sh "nameless"
  commit_all "units"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"- 7.9.0-stale: stale [WRONG NUMBER: 7.9.0 is not above the last release 7.9.1]"* ]]
  [[ "$output" == *"- 9.0.0-future: future [WRONG NUMBER: 9.0.0 is above 7.10.0]"* ]]
  [[ "$output" == *"WRONG NUMBER: name does not start with <release>-"* ]]
}

@test "an install unit is also named under the owner steps" {
  shipped
  unit 7.10.0-ccxp-gh-install.sh "gh helper"
  commit_all "unit"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"- Install step: 7.10.0-ccxp-gh-install (gh helper)"* ]]
}

@test "when the version is already tagged the run measures against the tag before it" {
  shipped
  unit 7.10.0-good.sh "good step"
  commit_all "unit" 7.10.0
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"(last release: 7.9.1)"* ]]
  [[ "$output" == *"- 7.10.0-good: good step [ok]"* ]]
}

@test "--last-tag picks the baseline by hand" {
  shipped
  unit 7.9.5-mid.sh "mid"
  commit_all "unit"
  run bash "$RC" 7.10.0 --root "$FX" --last-tag ccxp-skills--v7.8.0
  [ "$status" -eq 0 ]
  [[ "$output" == *"(last release: 7.8.0)"* ]]
  [[ "$output" == *"- 7.9.5-mid: mid [ok]"* ]]
}

@test "no tag at all: every unit counts as added, no registry is a note" {
  unit 1.0.0-first.sh "first"
  git -C "$FX" add -A; git -C "$FX" commit -q -m init
  run bash "$RC" 1.0.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"note: no earlier release tag"* ]]
  [[ "$output" == *"note: no dev/DEPRECATIONS.md"* ]]
  [[ "$output" == *"- 1.0.0-first: first [ok]"* ]]
}

@test "a registry row with the wrong cell count is reported, not skipped" {
  shipped
  printf '| bad | only | three |\n' >> "$FX/dev/DEPRECATIONS.md"
  commit_all "row"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Registry problems"*"does not have 8 cells"* ]]
}

@test "usage: no version, a bad version, an unknown flag and a missing root exit 2" {
  run bash "$RC"
  [ "$status" -eq 2 ]
  run bash "$RC" seven --root "$FX"
  [ "$status" -eq 2 ]
  run bash "$RC" 7.10.0 --nope
  [ "$status" -eq 2 ]
  run bash "$RC" 7.10.0 --root "$BATS_TEST_TMPDIR/absent"
  [ "$status" -eq 2 ]
}

@test "a leading v on the version is accepted" {
  shipped
  run bash "$RC" v7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"# Release checklist for 7.10.0"* ]]
}

@test "read-only: tags, branch head and working tree are unchanged by a run that finds problems" {
  shipped
  registry 'old-name|the old name|name|new name|7.8.0|8.0.0|T20261201-000001|'
  commit_all "row"
  before="$(git -C "$FX" tag --list; git -C "$FX" rev-parse HEAD; git -C "$FX" status --porcelain)"
  run bash "$RC" 8.0.0 --root "$FX"
  [ "$status" -eq 1 ]
  after="$(git -C "$FX" tag --list; git -C "$FX" rev-parse HEAD; git -C "$FX" status --porcelain)"
  [ "$before" = "$after" ]
}

@test "the real repo: its registry parses without problems" {
  run bash "$RC" 8.0.0 --root "$REPO_ROOT"
  [[ "$output" != *"Registry problems"* ]]
  [[ "$output" == *"## Due"* ]]
}

@test "an unknown --last-tag is an error, not a clean run" {
  shipped
  run bash "$RC" 7.10.0 --root "$FX" --last-tag nosuchtag
  [ "$status" -eq 2 ]
  [[ "$output" == *"--last-tag is not a commit or tag"* ]]
}

@test "a root that is not the top of a git checkout is an error with a message" {
  mkdir -p "$BATS_TEST_TMPDIR/plain"
  run bash "$RC" 7.10.0 --root "$BATS_TEST_TMPDIR/plain"
  [ "$status" -eq 2 ]
  [[ "$output" == *"top level of a git checkout"* ]]
  shipped
  mkdir -p "$FX/dev/sub"
  run bash "$RC" 7.10.0 --root "$FX/dev/sub"
  [ "$status" -eq 2 ]
}

@test "a unit not yet added to git still counts" {
  shipped
  unit 9.0.0-untracked.sh "untracked"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"- 9.0.0-untracked: untracked [WRONG NUMBER: 9.0.0 is above 7.10.0]"* ]]
}

@test "a due row with a broken since, or a remove in that is not a MAJOR, is a registry problem" {
  shipped
  registry 'odd|odd one|name|x||8.0.0|T20261201-000005|' 'minor|minor one|name|x|7.8.0|7.9.0|T20261201-000006|'
  commit_all "rows"
  run bash "$RC" 8.0.0 --root "$FX"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Registry problems"*"row odd: since '' is neither"* ]]
  [[ "$output" == *"row minor: remove in '7.9.0' must be an X.0.0 version"* ]]
}

@test "only top-level units count, and a unit that reads stdin cannot swallow the list" {
  shipped
  mkdir -p "$FX/migrate/migrations/lib"
  printf '#!/usr/bin/env bash\necho helper\n' > "$FX/migrate/migrations/lib/helper.sh"
  printf '#!/usr/bin/env bash\n[ "${1:-}" = title ] && cat\nexit 0\n' > "$FX/migrate/migrations/7.10.0-greedy.sh"
  unit 7.10.0-after.sh "after"
  commit_all "units"
  run bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" != *"helper"* ]]
  [[ "$output" == *"- 7.10.0-after: after [ok]"* ]]
  [[ "$output" == *"- 7.10.0-greedy: 7.10.0-greedy [ok]"* ]]
}

@test "--last-tag must name a version" {
  shipped
  run bash "$RC" 7.10.0 --root "$FX" --last-tag main
  [ "$status" -eq 2 ]
  [[ "$output" == *"must end in a version"* ]]
}

@test "a unit with a non-ASCII name is still listed (git quotePath on)" {
  shipped
  unit "7.10.0-caf$(printf '\303\251').sh" "cafe"
  commit_all "unit"
  run env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.quotePath GIT_CONFIG_VALUE_0=true bash "$RC" 7.10.0 --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"- 7.10.0-caf"*" [ok]"* ]]
}

# --report (T20261215-425450): the weekly view for /retro and /ipm

@test "--report: a row whose release is already cut is Overdue; one still ahead is Waiting" {
  shipped
  commit_all "eight" 8.0.0
  registry 'old-name|the old name|name|new name|7.8.0|8.0.0|T20261201-000001|' \
           'later-name|a later name|name|newer name|7.9.0|9.0.0|T20261201-000002|'
  commit_all "rows"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"# Deprecation rows (latest release: 8.0.0)"* ]]
  over="${output#*## Overdue}"; over="${over%%## Waiting*}"
  wait_part="${output#*## Waiting for a MAJOR}"
  [[ "$over" == *"- old-name:"*"remove in 8.0.0 is cut"* ]]
  [[ "$over" != *"later-name"* ]]
  [[ "$wait_part" == *"- later-name:"*"remove in 9.0.0, deprecated since 7.9.0"* ]]
  [[ "$wait_part" != *"old-name"* ]]
}

@test "--report: next MAJOR waits until an X.0.0 tag newer than since exists" {
  shipped
  registry 'alias|an alias|name|new|7.9.0|next MAJOR|T20261201-000001|'
  commit_all "row"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Overdue"$'\n'"- none"* ]]
  [[ "$output" == *"- alias:"*"remove in next MAJOR"* ]]
  commit_all "eight" 8.0.0
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  over="${output#*## Overdue}"; over="${over%%## Waiting*}"
  [[ "$over" == *"- alias:"* ]]
  [[ "$output" == *"## Waiting for a MAJOR"$'\n'"- none"* ]]
}

@test "--report: a next MAJOR row deprecated at or after the MAJOR is not overdue" {
  shipped
  commit_all "eight" 8.0.0
  registry 'alias|an alias|name|new|8.0.0|next MAJOR|T20261201-000001|'
  commit_all "row"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Overdue"$'\n'"- none"* ]]
  [[ "$output" == *"- alias:"* ]]
}

@test "--report: no tag means nothing is overdue; no registry is a note; both exit 0" {
  registry 'old-name|the old name|name|new name|7.8.0|8.0.0|T20261201-000001|'
  commit_all "row"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"(latest release: none found)"* ]]
  [[ "$output" == *"## Overdue"$'\n'"- none"* ]]
  rm "$FX/dev/DEPRECATIONS.md"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"note: no dev/DEPRECATIONS.md"* ]]
}

@test "--report: root defaults to the checkout of the current directory" {
  shipped
  registry 'later-name|a later name|name|newer name|7.9.0|8.0.0|T20261201-000002|'
  commit_all "row"
  run bash -c 'cd "$1/dev" && bash "$2" --report' _ "$FX" "$RC"
  [ "$status" -eq 0 ]
  [[ "$output" == *"- later-name:"* ]]
}

@test "--report: a bad cell count or remove in is a registry problem, still exit 0" {
  shipped
  registry 'x|y|name|z|7.9.0|soon|T20261201-000001|'
  printf '| broken | row |\n' >> "$FX/dev/DEPRECATIONS.md"
  commit_all "rows"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Registry problems"* ]]
  [[ "$output" == *"row x: remove in 'soon'"* ]]
  [[ "$output" == *"does not have 8 cells"* ]]
}

@test "--report: a registry whose header is wrong is a problem, not a clean none" {
  shipped
  printf '# Deprecations\n\n| name | what |\n|---|---|\n| a | b |\n' > "$FX/dev/DEPRECATIONS.md"
  commit_all "bad header"
  run bash "$RC" --report --root "$FX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Registry problems"* ]]
  [[ "$output" == *"registry header is not"* ]]
}

@test "--report: usage errors exit 2, and it changes nothing" {
  shipped
  commit_all "x"
  run bash "$RC" --report --bogus
  [ "$status" -eq 2 ]
  run bash "$RC" --report 8.0.0
  [ "$status" -eq 2 ]
  run bash "$RC" --report --root "$BATS_TEST_TMPDIR/nope"
  [ "$status" -eq 2 ]
  run bash -c 'cd "$1" && bash "$2" --report' _ "$BATS_TEST_TMPDIR" "$RC"
  [ "$status" -eq 2 ]
  [[ "$output" == *"not inside a git checkout"* ]]
  before="$(git -C "$FX" tag --list; git -C "$FX" rev-parse HEAD; git -C "$FX" status --porcelain)"
  run bash "$RC" --report --root "$FX"
  [ "$before" = "$(git -C "$FX" tag --list; git -C "$FX" rev-parse HEAD; git -C "$FX" status --porcelain)" ]
}

@test "--report: the real repo's registry reads without problems and lists its rows" {
  run bash "$RC" --report --root "$REPO_ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Registry problems"* ]]
  [[ "$output" == *"## Overdue"* ]]
  [[ "$output" == *"## Waiting for a MAJOR"* ]]
}
