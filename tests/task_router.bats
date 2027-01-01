#!/usr/bin/env bats
# /task router core (T20261212-134335): router table and verb files. The deprecated skill aliases are
# gone (T20261212-146673). Nine verbs, and the seven older verb words as aliases (T20270101-134018).
load test_helper

NINE="new queue claim send list next one hands sweep"

router() { echo "$REPO_ROOT/task/SKILL.md"; }
verb() { echo "$REPO_ROOT/task/verbs/$1.md"; }

# section <heading>: the router's lines under `## <heading>`
section() { awk -v h="## $1" '$0 == h {on = 1; next} /^## / {on = 0} on' "$(router)"; }

# first word of the first cell of every table row under `## <heading>`
words() { section "$1" | sed -n 's/^| `\([a-z]*\)[ `].*/\1/p'; }

# target <old>: the second cell of that row of the "Old names" table
target() { section "Old names" | awk -F'|' -v o=" \`$1\` " '$2 == o {sub(/^ /, "", $3); sub(/ $/, "", $3); print $3}'; }

@test "the verbs table holds exactly the nine verbs, each with its own verb file" {
  [ "$(words Verbs | tr '\n' ' ')" = "$NINE " ]
  pairs=$(section Verbs | sed -n 's/^| `\([a-z]*\)[ `].*verbs\/\([a-z]*\)\.md.*/\1 \2/p')
  [ "$(wc -l <<<"$pairs" | tr -d ' ')" -eq 9 ]
  while read -r v f; do
    [ "$v" = "$f" ]
    [ -f "$(verb "$f")" ]
  done <<<"$pairs"
}

@test "there is no verb file outside the nine" {
  got=$(ls "$REPO_ROOT/task/verbs" | sed 's/\.md$//' | sort | tr '\n' ' ')
  [ "$got" = "$(tr ' ' '\n' <<<"$NINE" | sort | tr '\n' ' ')" ]
}

@test "the old names table holds exactly the seven old words" {
  got=$(section "Old names" | sed -n 's/^| `\([a-z]*\)` |.*/\1/p' | tr '\n' ' ')
  [ "$got" = "stage top bottom track release hub migrate " ]
}

@test "each old word reaches the right verb, with the words it adds" {
  [ "$(target stage)" = '`queue`' ]
  [ "$(target top)" = '`queue`, place `top`' ]
  [ "$(target bottom)" = '`queue`, place `bottom`' ]
  [ "$(target track)" = '`new`' ]
  [ "$(target release)" = '`claim release`' ]
  [ "$(target hub)" = '`list --hub`' ]
  [ "$(target migrate)" = '`send`' ]
}

@test "an old word prints one line naming the new form and passes its arguments unchanged" {
  section "Old names" | grep -qF '`/task <old> is deprecated, use /task <new> instead; it will be removed in the next major release.`'
  section "Old names" | grep -qF 'arguments unchanged'
}

@test "an unknown verb and no verb still give the table" {
  section Workflow | grep -q 'No verb: print the verbs table and stop'
  section Workflow | grep -q 'Unknown verb: print the verbs table and the nearest verb, and stop'
}

@test "router SKILL.md stays under 3 KB and keeps the migrate pairing" {
  [ "$(wc -c < "$(router)")" -lt 3072 ]
  grep -q "that is /migrate" "$(router)"
}

@test "verb files carry no frontmatter (only the router is a skill)" {
  for f in "$REPO_ROOT"/task/verbs/*.md; do
    [ "$(head -1 "$f")" != "---" ]
  done
}

@test "every argument form of an old verb is written in the verb file that takes it over" {
  grep -qF 'T<id>... [top | bottom | before T<targetId>]' "$(verb queue)"
  grep -qF -- '--before T<id>' "$(verb queue)"
  grep -qF -- '--hub' "$(verb queue)"
  grep -qF '[<url | owner/repo#N>]' "$(verb new)"
  grep -qF '`/task claim release T<id> [<final-status>] [--no-isolate] [--repo <path|name>]`' "$(verb claim)"
  grep -qF '`/task claim status`' "$(verb claim)"
  grep -qF '`--hub [<path>] [--worktree] [--json] [--limit N]`' "$(verb list)"
  grep -qF '`/task send <task-id> <target-repo> [--dry-run]`' "$(verb send)"
}

@test "verb files keep the script paths and the shared backlog reference" {
  for v in list next sweep queue; do
    grep -q "../backlog.md" "$(verb "$v")"
  done
  [ -f "$REPO_ROOT/task/backlog.md" ]
  grep -q "task/scripts/todo-list.sh" "$(verb list)"
  grep -q "task/scripts/todo-hub.sh" "$(verb list)"
  grep -q "task/hub.md" "$(verb list)"
  [ -f "$REPO_ROOT/task/hub.md" ]
  grep -q "task/scripts/todo-next.sh" "$(verb next)"
  grep -q "task/scripts/todo-sweep.sh" "$(verb sweep)"
  grep -q "task/scripts/top.sh" "$(verb queue)"
  grep -q "task/scripts/bottom.sh" "$(verb queue)"
  grep -q "task/scripts/stage.sh" "$(verb queue)"
  grep -q "task/scripts/migrate.sh" "$(verb send)"
  grep -q "_session/task_claim.sh" "$(verb claim)"
  grep -q "task_claim.sh release T<id>" "$(verb claim)"
  grep -q "_support/parse-issue-url.sh" "$(verb new)"
}

@test "claim verb keeps the worktree as claimant until /task claim release" {
  grep -q 'until `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"` after `/task claim release`' "$(verb claim)"
  grep -q "claim and claim release only" "$(verb claim)"
}

@test "queue keeps the two ways of making its branch" {
  grep -q 'git checkout -b "$BRANCH" origin/main' "$(verb queue)"
  grep -q 'git checkout "$ORIG_BRANCH"' "$(verb queue)"
  grep -q '_worktree/self-isolate.sh isolated' "$(verb queue)"
}

@test "the eight deprecated task skill aliases and their notice helper are gone" {
  for d in new-task migrate-task to-task todo top bottom stage claim; do
    [ ! -e "$REPO_ROOT/$d/SKILL.md" ]
  done
  [ ! -e "$REPO_ROOT/_task/deprecated.sh" ]
}

@test "no script changed its name: the queue, send and hub scripts live under task/scripts" {
  for f in migrate.sh top.sh bottom.sh stage.sh _lib.sh todo-next.sh todo-list.sh todo-sweep.sh todo-deps.sh todo-hub.sh; do
    [ -f "$REPO_ROOT/task/scripts/$f" ]
  done
  [ ! -e "$REPO_ROOT/todo/scripts" ]
}
