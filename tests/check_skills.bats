#!/usr/bin/env bats
# check/scripts/skills_check.py: the script part of /check skills and its gate (T20261230-617903).
# Every test builds its own small plugin; nothing outside the test dir is read or written.

bats_require_minimum_version 1.5.0
load test_helper
SC="$REPO_ROOT/check/scripts/skills_check.py"

skill() { # skill <name> <body> [extra frontmatter line]
  mkdir -p "$R/$1"
  printf -- '---\nname: %s\ndescription: Use when the user explicitly asks to try the %s fixture skill\n%s---\n\n# %s\n\n## Workflow\n\n%s\n' \
    "$1" "$1" "${3:+$3$'\n'}" "$1" "$2" >"$R/$1/SKILL.md"
}

setup() {
  export CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/profile"
  unset CCXP_LESSONS_FILE CLAUDE_CONFIG_DIR
  mkdir -p "$CCXP_PROFILE_DIR"
  R="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$R/dev/TODO" "$R/dev/quality" "$R/tests"
  skill good 'Run `bash <skills-root>/good/scripts/good.sh list --json`.'
  mkdir -p "$R/good/scripts"
  cat >"$R/good/scripts/good.sh" <<'S'
#!/usr/bin/env bash
case "$1" in list) shift ;; esac
case "${1:-}" in --json) ;; esac
echo "${CCXP_GOOD_TRIES:-3}"
S
  echo '@test "x" { bash good.sh; }' >"$R/tests/good.bats"
}

scan() { python3 "$SC" scan --repo "$R" --date 2027-04-01 --out "$BATS_TEST_TMPDIR/scan.json" "$@" >/dev/null; }
q() { jq -r "$1" "$BATS_TEST_TMPDIR/scan.json"; }
found() { q '.findings[] | "\(.severity) \(.check) \(.file) \(.what)"'; }

@test "a clean plugin has no findings, and the result is one JSON object with the parts the verb reads" {
  scan
  [ -z "$(found)" ]
  [ "$(q 'keys | join(" ")')" = "batches commit counts date feedback_notes findings left_out lessons no_evals only previous repo scores sizes tasks units" ]
  [ "$(q '.scores.good.class')" = skill ]
  [ "$(q '.no_evals | join(",")')" = good ]
}

@test "broken paths and links, unknown commands and flags, unread switches and wrong defaults are found" {
  cat >>"$R/good/SKILL.md" <<'M'
See [the guide](guide.md) and run `bash <skills-root>/good/scripts/gone.sh`.

```bash
bash <skills-root>/good/scripts/good.sh purge
bash <skills-root>/good/scripts/good.sh list --wipe
```

Set `CCXP_GOOD_NOPE=1` to skip. `CCXP_GOOD_TRIES` (default 5) tries are made.
M
  scan
  out="$(found)"
  [[ "$out" == *"medium broken-ref good/SKILL.md names guide.md"* ]]
  [[ "$out" == *"names good/scripts/gone.sh, which does not exist"* ]]
  [[ "$out" == *"unknown-command good/SKILL.md passes \`purge\`"* ]]
  [[ "$out" == *"unknown-flag good/SKILL.md passes \`--wipe\`"* ]]
  [[ "$out" == *"unread-switch good/SKILL.md names CCXP_GOOD_NOPE"* ]]
  [[ "$out" == *"wrong-default good/SKILL.md says CCXP_GOOD_TRIES defaults to 5; the code says 3"* ]]
}

@test "a call through a shell variable and one split over two lines are read too" {
  cat >>"$R/good/SKILL.md" <<'M'
- `G=<skills-root>/good/scripts/good.sh`

```bash
bash $G list \
  --erase
```
M
  scan
  [[ "$(found)" == *"passes \`--erase\`"* ]]
}

@test "a skill that does not load, a name clash, a script bash cannot parse and a dead hook command are severe" {
  mkdir -p "$R/bad" "$R/hooks"
  printf -- '---\nname: bad\ndescription: Use when: broken\n---\n' >"$R/bad/SKILL.md"
  skill twin 'x'
  sed -i.bak 's/^name: twin/name: good/' "$R/twin/SKILL.md"
  printf 'if true; then\n' >"$R/good/scripts/broken.sh"
  printf '{"hooks":{"Stop":[{"hooks":[{"command":"\\"${CLAUDE_PLUGIN_ROOT}/hooks/gone.sh\\""}]}]}}\n' >"$R/hooks/hooks.json"
  scan
  out="$(found)"
  [[ "$out" == *"severe loads bad/SKILL.md frontmatter does not parse"* ]]
  [[ "$out" == *"severe name-clash"*"two skills are named 'good'"* ]]
  [[ "$out" == *"severe syntax good/scripts/broken.sh"* ]]
  [[ "$out" == *"severe hook-target hooks/hooks.json"* ]]
}

@test "routers, deprecated names, caps, missing tests and open feedback are found" {
  mkdir -p "$R/r/verbs" "$R/_alias" "$R/agent-pairing"
  skill r '| `go` | `verbs/go.md` |' 'argument-hint: "go"'
  echo '# go' >"$R/r/verbs/go.md"
  echo '# lost' >"$R/r/verbs/lost.md"
  skill old 'Run `bash <skills-root>/_alias/notice.sh old r go`.'
  echo 'echo moved' >"$R/_alias/notice.sh"
  printf '%s\n' 'Then `/old` and `/r fly now`.' >>"$R/good/SKILL.md"
  printf '# Rules\n\nCap: 2 lines.\nx\n' >"$R/agent-pairing/rules.md"
  printf '{"id":"F0001","skill":"good","status":"open","note":"it skipped a step"}\n' >"$R/dev/quality/skill-feedback.jsonl"
  scan
  out="$(found)"
  [[ "$out" == *"medium router r/SKILL.md verbs/lost.md is not in the router's table"* ]]
  [[ "$out" == *"medium unknown-verb good/SKILL.md names \`/r fly\`"* ]]
  [[ "$out" == *"low deprecated-name good/SKILL.md uses the deprecated name /old"* ]]
  [[ "$out" == *"medium over-cap agent-pairing/rules.md over its cap of 2 lines"* ]]
  [[ "$out" == *"low untested _alias/notice.sh no test names this script"* ]]
  [[ "$out" == *"medium open-feedback dev/quality/skill-feedback.jsonl open feedback F0001 on /good"* ]]
}

@test "a vendored skill is only checked for loading and name clashes, and is not reviewed as ours" {
  skill far 'See [gone](gone.md), set CCXP_FAR_NOPE=1.'
  printf 'far\tvendored\tcopied from upstream\n' >"$R/dev/quality/script-exemptions.txt"
  scan
  [ -z "$(found)" ]
  [ "$(q '.units[] | select(.name == "vendored") | .files')" = 1 ]
}

@test "a lesson learned twice is a finding by id only: its words stay out of the findings and the record" {
  printf '%s\n' '{"id":"l1","date":"2027-01-01","text":"the secretword cache hides a fresh skill","promoted":"","seen":2}' \
    '{"id":"l2","date":"2027-02-01","text":"something else entirely","promoted":""}' >"$CCXP_PROFILE_DIR/ccxp-lessons.jsonl"
  scan
  [[ "$(found)" == *"lesson-came-back ccxp-lessons.jsonl lesson l1 learned 2 times"* ]]
  [[ "$(q '.findings')" != *secretword* ]]
  [ "$(q '.lessons.open')" = 2 ]
  printf '[{"id":"S1","by":"v1","verdict":"proven"}]\n' >"$BATS_TEST_TMPDIR/v.json"
  python3 "$SC" gate --scan "$BATS_TEST_TMPDIR/scan.json" --verdicts "$BATS_TEST_TMPDIR/v.json" \
    --record "$BATS_TEST_TMPDIR/rec.json" >/dev/null
  ! grep -q secretword "$BATS_TEST_TMPDIR/rec.json"
}

@test "two lessons in nearly the same words count as one that came back, over several session files" {
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-sessions/a" "$CCXP_PROFILE_DIR/ccxp-sessions/b"
  echo '{"id":"l1","text":"the plugin cache hides newly added skills until restart","promoted":""}' >"$CCXP_PROFILE_DIR/ccxp-sessions/a/ccxp-lessons.jsonl"
  echo '{"id":"l1","text":"plugin cache hides newly added skills until a restart","promoted":"memory"}' >"$CCXP_PROFILE_DIR/ccxp-sessions/b/ccxp-lessons.jsonl"
  scan
  [ "$(q '.lessons.came_back[0].times')" = 2 ]
}

@test "live code beside an alias and in a folder without a SKILL.md is reviewed and checked" {
  mkdir -p "$R/_alias" "$R/old/scripts" "$R/notaskill/scripts"
  echo 'echo moved' >"$R/_alias/notice.sh"
  skill old 'Run `bash <skills-root>/_alias/notice.sh old good list`.'
  echo 'echo live' >"$R/old/scripts/merge.sh"
  echo 'echo lint' >"$R/notaskill/scripts/lint.sh"
  scan
  all="$(q '.batches[].files[]')"
  [[ "$all" == *"old/scripts/merge.sh"* && "$all" == *"notaskill/scripts/lint.sh"* ]]
  [[ "$all" != *"old/SKILL.md"* ]]
  [[ "$(found)" == *"untested old/scripts/merge.sh"* ]]
  scan --only old
  [ "$(q '.batches[0].files | join(",")')" = old/scripts/merge.sh ]
}

@test "on this repository every script and skill text of ours is in a batch" {
  run python3 - "$REPO_ROOT" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/check/scripts")
import skills_check as sc
scan = sc.Scan(sys.argv[1])
batched = {f for b in scan.batches() for f in b["files"]}
def ours(f):
    top = f.split("/")[0]
    cls = scan.classes.get(top)
    return not (cls == "vendored" or (cls == "alias" and f == top + "/SKILL.md"))
print("\n".join(f for f in scan.product if ours(f) and f not in batched))
PY
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "--only reviews just the named units and refuses an unknown name" {
  skill other 'See [gone](gone.md).'
  scan --only good
  [ "$(q '.units | map(.name) | join(",")')" = good ]
  [ -z "$(found)" ]
  [ "$(q '.batches | length')" = 1 ]
  run -2 python3 "$SC" scan --repo "$R" --only nosuch
  [[ "$output" == *"no unit named nosuch"* ]]
}

@test "batches hold at most 12 units each and every unit but the aliases is in one" {
  for i in $(seq 1 30); do skill "s$i" x; done
  scan
  [ "$(q '[.batches[].units | length] | max')" -le 12 ]
  [ "$(q '[.batches[].units[]] | unique | length')" = 31 ]
  [ "$(q '[.batches[].units[]] | length')" = 31 ]
}

@test "open and parked tasks are listed for the duplicate search" {
  mkdir -p "$R/dev/PARKING"
  printf -- '---\nstatus: Open\ndescription: mend the cache\n---\n\n# T20270101-000001: The cache\n' >"$R/dev/TODO/T20270101-000001-cache.md"
  printf '# T20270101-000002: Later\n' >"$R/dev/PARKING/T20270101-000002-later.md"
  scan
  [ "$(q '.tasks | map(.id + ":" + .where) | join(" ")')" = "T20270101-000001:TODO T20270101-000002:PARKING" ]
  [ "$(q '.tasks[0].description')" = "mend the cache" ]
}

# --- gate ---------------------------------------------------------------------

finding() { # finding <id> <severity> [line] [finder]
  printf '{"id":"%s","unit":"good","file":"good/SKILL.md","line":%s,"what":"w %s","proof":"p","severity":"%s","finder":"%s"}' \
    "$1" "${3:-1}" "$1" "$2" "${4:-b1}"
}
list() { local IFS=,; echo "[$*]"; }
verdict() { printf '{"id":"%s","by":"%s","verdict":"%s"}' "$1" "$2" "$3"; }
group() { printf '{"title":"t %s","cause":"c","findings":[%s],"wanted":"w","test":"red today"}' "$1" "$2"; }
gate() { python3 "$SC" gate --scan "$BATS_TEST_TMPDIR/scan.json" --findings "$BATS_TEST_TMPDIR/f.json" --verdicts "$BATS_TEST_TMPDIR/v.json" "$@"; }

@test "gate: a severe or medium finding counts only when somebody else proved it; the rest is dropped and counted" {
  scan
  list "$(finding a severe)" "$(finding b medium)" "$(finding c medium)" "$(finding d medium)" "$(finding e severe)" \
    "$(finding f low)" "$(finding g medium 999)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict a v1 proven)" "$(verdict b b1 proven)" "$(verdict c v1 refuted)" "$(verdict d v1 unclear)" \
    "$(verdict g v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$status" -eq 0 ]
  [ "$(jq -r '.proven | map(.id) | join("")' <<<"$output")" = a ]
  [ "$(jq -r '.low_not_grouped | map(.id) | join("")' <<<"$output")" = f ]
  [ "$(jq -r '.dropped | map(.id + "=" + .why) | join("; ")' <<<"$output")" = \
    "b=checked only by its finder; c=refuted; d=not proven; e=not checked; g=no such line" ]
  [ "$(jq -r '.counts | "\(.found) \(.proven) \(.dropped)"' <<<"$output")" = "7 1 5" ]
}

@test "gate: a checker may lower a severity, never raise it" {
  scan
  list "$(finding a severe)" "$(finding b medium)" "$(finding c medium)" >"$BATS_TEST_TMPDIR/f.json"
  list '{"id":"a","by":"v1","verdict":"proven","severity":"medium"}' \
    '{"id":"b","by":"v1","verdict":"proven","severity":"severe"}' \
    '{"id":"c","by":"v1","verdict":"proven","severity":"low"}' >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$(jq -r '.proven | map(.id + "=" + .severity) | join(" ")' <<<"$output")" = "a=medium b=medium" ]
  [ "$(jq -r '.low_not_grouped | map(.id) | join("")' <<<"$output")" = c ]
}

@test "gate: a script finding needs a checker too" {
  printf 'See [gone](gone.md).\n' >>"$R/good/SKILL.md"
  scan
  echo '[]' >"$BATS_TEST_TMPDIR/f.json"
  echo '[]' >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$(jq -r '.dropped[0].why' <<<"$output")" = "not checked" ]
  list "$(verdict S1 v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$(jq -r '.counts.proven' <<<"$output")" = 1 ]
}

@test "gate: at most 12 new tasks, severe first, the rest in one list; an existing task gets a line, not a twin" {
  scan
  f=() v=() g=()
  for i in $(seq 1 15); do
    sev=medium; [ "$i" -ne 15 ] || sev=severe
    f+=("$(finding "x$i" "$sev")"); v+=("$(verdict "x$i" v1 proven)")
    [ "$i" -eq 14 ] || g+=("$(group "x$i" "\"x$i\"")")
  done
  g+=('{"title":"seen","findings":["x14"],"existing_task":"T20270101-000001"}')
  list "${f[@]}" >"$BATS_TEST_TMPDIR/f.json"; list "${v[@]}" >"$BATS_TEST_TMPDIR/v.json"; list "${g[@]}" >"$BATS_TEST_TMPDIR/g.json"
  run gate --groups "$BATS_TEST_TMPDIR/g.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.tasks | length' <<<"$output")" = 12 ]
  [ "$(jq -r '.tasks[0].title' <<<"$output")" = "t x15" ]
  [ "$(jq -r '.rest | length' <<<"$output")" = 2 ]
  [ "$(jq -r '.existing[0].existing_task' <<<"$output")" = T20270101-000001 ]
}

@test "gate: a group without a red test, a dropped finding in a group and a kept finding in no group are problems" {
  scan
  list "$(finding a severe)" "$(finding b medium)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict a v1 proven)" "$(verdict b v1 refuted)" >"$BATS_TEST_TMPDIR/v.json"
  list '{"title":"t","cause":"c","findings":["a"],"wanted":"w"}' "$(group u '"b"')" >"$BATS_TEST_TMPDIR/g.json"
  run -1 gate --groups "$BATS_TEST_TMPDIR/g.json" --record "$BATS_TEST_TMPDIR/rec.json"
  [[ "$output" == *"group 1: missing test"* ]]
  [[ "$output" == *"group 2: not a kept finding: b"* ]]
  [[ "$output" == *"finding a (severe) is in no group"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/rec.json" ]
}

@test "the next run compares with the record: mended, still open, new, recheck and the score trend" {
  printf 'See [gone](gone.md) and [lost](lost.md).\n' >>"$R/good/SKILL.md"
  scan
  list "$(finding a medium)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict a v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  mkdir -p "$R/dev/quality/skill-review-2027-04-01"
  gate --record "$R/dev/quality/skill-review-2027-04-01/findings.json" >/dev/null
  : >"$R/good/gone.md"
  printf 'And [new](new.md).\n' >>"$R/good/SKILL.md"
  python3 "$SC" scan --repo "$R" --date 2027-07-01 --out "$BATS_TEST_TMPDIR/scan.json" >/dev/null
  [ "$(q '.previous.dir')" = skill-review-2027-04-01 ]
  [[ "$(q '.previous.mended[]')" == *"gone.md"* ]]
  [[ "$(q '.previous.still_open[]')" == *"lost.md"* ]]
  [[ "$(q '.previous.new[]')" == *"new.md"* ]]
  [ "$(q '.previous.recheck[0].what')" = "w a" ]
  [ "$(q '.previous.trend.skills_in_both')" = 1 ]
}

# one run that records a proven reviewer finding under <date>
record_run() { # record_run <date> [scan args]
  local d="$1"; shift
  python3 "$SC" scan --repo "$R" --date "$d" --out "$BATS_TEST_TMPDIR/scan.json" "$@" >/dev/null
  list "$(finding b1-1 medium)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict b1-1 v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  mkdir -p "$R/dev/quality/skill-review-$d"
  gate --record "$R/dev/quality/skill-review-$d/findings.json" >/dev/null
}
later() { python3 "$SC" scan --repo "$R" --date 2027-07-01 --out "$BATS_TEST_TMPDIR/scan.json" >/dev/null; }

@test "a recheck finding needs only a verdict: proven stays open, refuted is mended, unclear stays on the record" {
  record_run 2027-04-01
  ! grep -q '"proof"' "$R/dev/quality/skill-review-2027-04-01/findings.json"
  later
  id="$(q '.previous.recheck[0].id')"
  [[ "$id" =~ ^r[0-9a-f]{8}$ ]]
  echo '[]' >"$BATS_TEST_TMPDIR/f.json"
  echo '[]' >"$BATS_TEST_TMPDIR/v.json"
  run -1 gate
  [[ "$output" == *"recheck finding $id has no verdict"* ]]
  list "$(verdict "$id" v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  run gate --record "$BATS_TEST_TMPDIR/rec.json"
  [ "$(jq -r '.counts.proven' "$BATS_TEST_TMPDIR/rec.json")" = 1 ]
  [ "$(jq -r '.reviewed[0].id' "$BATS_TEST_TMPDIR/rec.json")" = "$id" ]
  list "$(verdict "$id" v1 refuted)" >"$BATS_TEST_TMPDIR/v.json"
  run gate --record "$BATS_TEST_TMPDIR/rec.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.counts.mended' "$BATS_TEST_TMPDIR/rec.json")" = 1 ]
  [ "$(jq -r '.reviewed | length' "$BATS_TEST_TMPDIR/rec.json")" = 0 ]
  list "$(verdict "$id" v1 unclear)" >"$BATS_TEST_TMPDIR/v.json"
  run gate --record "$BATS_TEST_TMPDIR/rec.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.counts.unsettled' "$BATS_TEST_TMPDIR/rec.json")" = 1 ]
  [ "$(jq -r '.reviewed[0].id' "$BATS_TEST_TMPDIR/rec.json")" = "$id" ]
}

@test "one finding reported twice is one recheck, also from an old record that holds it twice" {
  scan
  list "$(finding a medium 1)" "$(finding b low 2 | sed 's/"w b"/"w a"/')" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict a v1 proven)" "$(verdict b v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  d="$R/dev/quality/skill-review-2027-04-01"; mkdir -p "$d"
  gate --record "$d/findings.json" >/dev/null
  [ "$(jq -r '.reviewed | map(.severity) | join(",")' "$d/findings.json")" = medium ]
  jq '.reviewed += .reviewed' "$d/findings.json" >"$d/twice" && mv "$d/twice" "$d/findings.json"
  later
  id="$(q '.previous.recheck[0].id')"
  echo '[]' >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict "$id" v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$status" -eq 0 ]
}

@test "gate: an --only run cannot replace the record of a full run" {
  record_run 2027-04-01
  full="$R/dev/quality/skill-review-2027-04-01/findings.json"
  before="$(cksum "$full")"
  scan --only good
  echo '[]' >"$BATS_TEST_TMPDIR/f.json"
  list "$(q '.previous.recheck // [] | .[].id' | while read -r i; do verdict "$i" v1 proven; done)" >"$BATS_TEST_TMPDIR/v.json"
  run -1 gate --record "$full"
  [[ "$output" == *"record of a full run"* ]]
  [ "$before" = "$(cksum "$full")" ]
  mkdir -p "$R/dev/quality/skill-review-2027-04-01-partial"
  run gate --record "$R/dev/quality/skill-review-2027-04-01-partial/findings.json"
  [ "$status" -eq 0 ]
}

@test "the record of an --only run is not what the next full run compares with" {
  record_run 2027-04-01
  mkdir -p "$R/dev/quality/skill-review-2027-05-01"
  echo '{"only":["good"]}' >"$R/dev/quality/skill-review-2027-05-01/findings.json"
  later
  [ "$(q '.previous.dir')" = skill-review-2027-04-01 ]
}

@test "a later near copy of a lesson in an earlier file does not make it a new lesson" {
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-sessions/a" "$CCXP_PROFILE_DIR/ccxp-sessions/b"
  echo '{"id":"l1","date":"2027-01-01","text":"the plugin cache hides newly added skills until restart","promoted":"","seen":2}' \
    >"$CCXP_PROFILE_DIR/ccxp-sessions/b/ccxp-lessons.jsonl"
  scan
  key="$(q '.findings[0].key')"
  echo '{"id":"l1","date":"2027-02-01","text":"plugin cache hides newly added skills until a restart","promoted":""}' \
    >"$CCXP_PROFILE_DIR/ccxp-sessions/a/ccxp-lessons.jsonl"
  scan
  [ "$(q '.findings[0].key')" = "$key" ]
  [ "$(q '.lessons.came_back[0].times')" = 3 ]
}

@test "two lessons with the same id from two files are two findings, and a count going up is still open" {
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-sessions/a" "$CCXP_PROFILE_DIR/ccxp-sessions/b"
  a="$CCXP_PROFILE_DIR/ccxp-sessions/a/ccxp-lessons.jsonl"
  echo '{"id":"l1","text":"the cache hides a fresh skill","promoted":"","seen":2}' >"$a"
  echo '{"id":"l1","text":"quote the branch name before the push","promoted":"","seen":2}' >"$CCXP_PROFILE_DIR/ccxp-sessions/b/ccxp-lessons.jsonl"
  scan
  [ "$(q '[.findings[] | select(.check == "lesson-came-back")] | length')" = 2 ]
  echo '[]' >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict S1 v1 proven)" "$(verdict S2 v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  mkdir -p "$R/dev/quality/skill-review-2027-04-01"
  gate --record "$R/dev/quality/skill-review-2027-04-01/findings.json" >/dev/null
  sed -i.bak 's/"seen":2/"seen":3/' "$a"
  later
  [ "$(q '.previous.mended | length')" = 0 ]
  [ "$(q '.previous.new | length')" = 0 ]
  [ "$(q '.previous.still_open | length')" = 2 ]
}

@test "the scan writes only the file it is told to" {
  before="$(find "$R" "$CCXP_PROFILE_DIR" -type f | sort | xargs cksum)"
  scan
  [ "$before" = "$(find "$R" "$CCXP_PROFILE_DIR" -type f | sort | xargs cksum)" ]
}

@test "without CCXP_PROFILE_DIR the lessons are looked for in the session's own profile" {
  export CLAUDE_CONFIG_DIR="$CCXP_PROFILE_DIR"
  unset CCXP_PROFILE_DIR
  echo '{"id":"l1","text":"x","promoted":""}' >"$CLAUDE_CONFIG_DIR/ccxp-lessons.jsonl"
  scan
  [ "$(q '.lessons.open')" = 1 ]
}

@test "open feedback that an installed plugin logged in the profile is found too (T20261230-172672)" {
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-skill-quality"
  printf '{"id":"F0001","skill":"good","status":"open","note":"it skipped a step"}\n' \
    >"$CCXP_PROFILE_DIR/ccxp-skill-quality/skill-feedback.jsonl"
  scan
  [[ "$(found)" == *"medium open-feedback ccxp-skill-quality/skill-feedback.jsonl open feedback F0001 on /good"* ]]
}

@test "the words of feedback from the profile stay out of the finding: a task may be public (T20261230-172672)" {
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-skill-quality"
  printf '{"id":"F0001","skill":"good","status":"open","note":"the secretword step"}\n' \
    >"$CCXP_PROFILE_DIR/ccxp-skill-quality/skill-feedback.jsonl"
  scan
  [[ "$(q '.findings')" != *secretword* ]]
  [[ "$(q '.feedback_notes')" == *secretword* ]]
}

@test "shipped Go, HTML, text and CSS files are reviewed; anything else shipped is named as left out (T20261230-148815)" {
  mkdir -p "$R/_gh/go" "$R/hooks" "$R/hud/web"
  echo 'package main' >"$R/_gh/go/run.go"
  echo 'package main' >"$R/_gh/go/run_test.go"
  echo 'ask about these' >"$R/hooks/ask-skills.txt"
  echo '<p>x</p>' >"$R/hud/web/index.html"
  echo 'p {}' >"$R/hud/web/a.css"
  echo 'terms' >"$R/LICENSE"
  scan
  batched="$(q '[.batches[].files[]] | join(" ")')"
  [[ "$batched" == *_gh/go/run.go* && "$batched" == *hooks/ask-skills.txt* && "$batched" == *hud/web/index.html* ]]
  [[ "$batched" == *hud/web/a.css* ]]
  [[ "$batched" != *run_test.go* ]]
  [ "$(q '.left_out | join(" ")')" = LICENSE ]
}

@test "a batch says which unit each of its files belongs to (T20261230-148815)" {
  scan
  [ "$(q '.batches[0].by_unit.good | join(" ")')" = "good/SKILL.md good/scripts/good.sh" ]
}

@test "gate: the unit of a finding comes from its file, not from the reviewer (T20261230-148815)" {
  scan
  printf '[{"id":"a","unit":"wrong","file":"good/SKILL.md","line":1,"what":"w","proof":"p","severity":"low","finder":"b1"},
    {"id":"b","file":"good/scripts/good.sh","line":1,"what":"w","proof":"p","severity":"low","finder":"b1"}]' \
    >"$BATS_TEST_TMPDIR/f.json"
  echo '[]' >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$status" -eq 0 ]
  [ "$(jq -r '.low_not_grouped | map(.unit) | join(" ")' <<<"$output")" = "good good" ]
}

@test "gate: low findings nobody proved make no task; they stay listed (T20261230-148815)" {
  scan
  list "$(finding a low)" "$(finding b low)" "$(finding c low)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict c v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  list "$(group one '"a","b"')" "$(group two '"c"')" >"$BATS_TEST_TMPDIR/g.json"
  run gate --groups "$BATS_TEST_TMPDIR/g.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.tasks | map(.title) | join(",")' <<<"$output")" = "t two" ]
  [ "$(jq -r '.low_not_grouped | map(.id) | sort | join("")' <<<"$output")" = ab ]
}

@test "gate: within one severity the tasks keep the order of the groups file (T20261230-148815)" {
  scan
  list "$(finding a medium)" "$(finding b medium)" "$(finding c medium)" >"$BATS_TEST_TMPDIR/f.json"
  list "$(verdict a v1 proven)" "$(verdict b v1 proven)" "$(verdict c v1 proven)" >"$BATS_TEST_TMPDIR/v.json"
  list "$(group first '"a"')" "$(group second '"b","c"')" >"$BATS_TEST_TMPDIR/g.json"
  run gate --groups "$BATS_TEST_TMPDIR/g.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.tasks | map(.title) | join(",")' <<<"$output")" = "t first,t second" ]
}

@test "the quarterly self-check example runs once for the profile, not once per repo (T20261230-148815)" {
  run python3 - "$REPO_ROOT/agent-pairing/routines.examples.yml" <<'PY'
import sys, yaml
print(yaml.safe_load(open(sys.argv[1]))["routines"]["skills-quarterly"].get("scope"))
PY
  [ "$output" = any ]
}

@test "a vendored skill's code, which no reviewer gets, is named as left out (T20261230-148815)" {
  mkdir -p "$R/far/scripts"
  skill far 'x'
  echo 'echo far' >"$R/far/scripts/run.sh"
  echo '# more' >"$R/far/notes.md"
  printf 'far\tvendored\tupstream\n' >"$R/dev/quality/script-exemptions.txt"
  scan
  [ "$(q '.left_out | join(" ")')" = far/scripts/run.sh ]
}

@test "gate: a finding's file written absolute or with ./ is the repo's path, with its unit (T20261230-148815)" {
  scan
  printf '[{"id":"a","file":"%s","line":1,"what":"w","proof":"p","severity":"low","finder":"b1"},
    {"id":"b","file":"./good/scripts/good.sh","line":1,"what":"w","proof":"p","severity":"low","finder":"b1"}]' \
    "$(cd "$R" && pwd -P)/good/SKILL.md" >"$BATS_TEST_TMPDIR/f.json"
  echo '[]' >"$BATS_TEST_TMPDIR/v.json"
  run gate
  [ "$status" -eq 0 ]
  [ "$(jq -r '.low_not_grouped | map(.unit + ":" + .file) | join(" ")' <<<"$output")" = \
    "good:good/SKILL.md good:good/scripts/good.sh" ]
}
