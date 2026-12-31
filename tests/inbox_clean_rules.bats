#!/usr/bin/env bats
# Tests for the owner inbox rules of inbox-clean (T20261211-188420). Addresses are example.com only.

bats_require_minimum_version 1.5.0
load test_helper
IC="$REPO_ROOT/inbox-clean/scripts/inbox-clean.sh"

setup() {
  python3 -I -c 'import yaml' 2>/dev/null || skip "PyYAML missing"
  export CCXP_INBOX_CLEAN_DIR="$BATS_TEST_TMPDIR/undo"
  export CCXP_ROUTINES_PROFILE_FILE="$BATS_TEST_TMPDIR/profile.yml"
  export CCXP_INBOX_RULES_FILE="$BATS_TEST_TMPDIR/priv/ccxp-inbox-rules.yml"
  unset CCXP_CRON_MODE
  export CCXP_RITUAL_DIR="$BATS_TEST_TMPDIR/markers"
  REPO="$BATS_TEST_TMPDIR/repo"; mkdir -p "$REPO/dev/TODO"; git -C "$REPO" init -q
  git -C "$REPO" remote add origin git@example.com:acme/widgets.git
  printf 'routines:\n  inbox:\n    steps: [{skill: "/mail", args: "clean"}]\n' >"$REPO/dev/.routines.yml"
}

mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

seed() {
  mkdir -p "$(dirname "$CCXP_INBOX_RULES_FILE")"
  cat >"$CCXP_INBOX_RULES_FILE" <<'Y'
- name: resumes
  match: {to: Careers@Example.com}
  action: label
  label: Resumes
  origin: owner
  added: 2026-12-11
- name: vendor-news
  match: {from_domain: vendor.example.com, subject_contains: Newsletter}
  action: label+archive
  label: Vendors/Acme
  origin: proposed
  added: 2026-12-11
- name: list-noise
  match: {list_id: announce.example.com}
  action: archive
  origin: owner
  added: 2026-12-11
Y
  chmod 600 "$CCXP_INBOX_RULES_FILE"
}

@test "validate warns on stderr when the rules file is readable by others" {
  seed; chmod 644 "$CCXP_INBOX_RULES_FILE"
  run bash "$IC" rules validate; [ "$status" -eq 0 ]
  [[ "$output" == *"chmod 600"* ]]
}

@test "validate: a good file passes, a missing file is zero rules" {
  run bash "$IC" rules validate; [ "$status" -eq 0 ]; [ "$output" = "ok rules=0" ]
  seed
  run bash "$IC" rules validate; [ "$status" -eq 0 ]; [ "$output" = "ok rules=3" ]
}

@test "validate: system labels are refused in any case, CATEGORY_* too, and the message never shows a match value" {
  for l in INBOX inbox TRASH Spam STARRED important CATEGORY_PROMOTIONS category_social; do
    mkdir -p "$(dirname "$CCXP_INBOX_RULES_FILE")"
    printf -- '- name: r\n  match: {to: secret-person@example.com}\n  action: label\n  label: %s\n  origin: owner\n  added: 2026-12-11\n' "$l" >"$CCXP_INBOX_RULES_FILE"
    run bash "$IC" rules validate
    [ "$status" -eq 4 ]
    [[ "$output" != *secret-person* ]]
  done
}

@test "validate: bad shapes are refused (unknown key, empty match, duplicate, label on archive, bad origin, missing label)" {
  mkdir -p "$(dirname "$CCXP_INBOX_RULES_FILE")"
  base='  action: label
  label: X
  origin: owner
  added: 2026-12-11'
  printf -- '- name: r\n  match: {cc: a@example.com}\n%s\n' "$base" >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {}\n%s\n' "$base" >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {to: a@example.com}\n%s\n- name: r\n  match: {to: b@example.com}\n%s\n' "$base" "$base" >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {to: a@example.com}\n  action: archive\n  label: X\n  origin: owner\n  added: 2026-12-11\n' >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {to: a@example.com}\n  action: label\n  origin: owner\n  added: 2026-12-11\n' >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {to: a@example.com}\n  action: label\n  label: X\n  origin: robot\n  added: 2026-12-11\n' >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf -- '- name: r\n  match: {to: a@example.com}\n  action: delete\n  origin: owner\n  added: 2026-12-11\n' >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
  printf 'not: a list\n' >"$CCXP_INBOX_RULES_FILE"; run bash "$IC" rules validate; [ "$status" -eq 4 ]
}

@test "add: writes mode 600, keeps a .bak, refuses a duplicate and an unattended run" {
  run bash "$IC" rules add --name resumes --to careers@example.com --action label --label Resumes
  [ "$status" -eq 0 ]
  [ "$(mode "$CCXP_INBOX_RULES_FILE")" = 600 ]
  [ ! -e "$CCXP_INBOX_RULES_FILE.bak" ]
  run bash "$IC" rules add --name second --from-domain vendor.example.com --action archive --origin proposed --added 2026-01-02
  [ "$status" -eq 0 ]
  [ -f "$CCXP_INBOX_RULES_FILE.bak" ]
  [ "$(mode "$CCXP_INBOX_RULES_FILE.bak")" = 600 ]
  run bash "$IC" rules validate; [ "$output" = "ok rules=2" ]
  run bash "$IC" rules add --name resumes --to x@example.com --action label --label Y; [ "$status" -eq 4 ]
  CCXP_CRON_MODE=1 run bash "$IC" rules add --name third --to c@example.com --action label --label Z; [ "$status" -eq 5 ]
  CCXP_CRON_MODE=1 run bash "$IC" rules remove --name resumes; [ "$status" -eq 5 ]
  run bash "$IC" rules validate; [ "$output" = "ok rules=2" ]
}

@test "add: a system label or an empty match is refused and the file is untouched" {
  run bash "$IC" rules add --name bad --to a@example.com --action label --label SPAM; [ "$status" -eq 4 ]
  run bash "$IC" rules add --name bad --action label --label Fine; [ "$status" -eq 4 ]
  [ ! -e "$CCXP_INBOX_RULES_FILE" ]
}

@test "--file overrides the env path; the default is <profile>/ccxp-inbox-rules.yml" {
  unset CCXP_INBOX_RULES_FILE
  P="$BATS_TEST_TMPDIR/profile"
  CCXP_PROFILE_DIR="$P" run bash "$IC" rules add --name a --to a@example.com --action label --label A; [ "$status" -eq 0 ]
  [ -f "$P/ccxp-inbox-rules.yml" ]
  run bash "$IC" rules --file "$BATS_TEST_TMPDIR/other.yml" add --name b --to b@example.com --action label --label B; [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/other.yml" ]
}

@test "remove and list" {
  seed
  run bash "$IC" rules list; [ "$status" -eq 0 ]
  [[ "$output" == *$'resumes\tlabel\tResumes\towner\t2026-12-11\tto'* ]]
  [[ "$output" != *example.com* ]]
  run bash "$IC" rules remove --name resumes; [ "$status" -eq 0 ]
  run bash "$IC" rules remove --name resumes; [ "$status" -eq 4 ]
  run bash "$IC" rules validate; [ "$output" = "ok rules=2" ]
}

@test "match: to, from_domain AND subject, list_id; case-insensitive; first rule wins; hits name the rule only" {
  seed
  run bash "$IC" rules match <<<$'aaa111\tAnn <ann@x.example.org>\tOther <other@example.com>, CAREERS@example.com\tHello\t\nbbb222\tNews <n@mail.vendor.example.com>\tme@example.com\tMonthly NEWSLETTER\t\nccc333\tNews <n@vendor.example.com>\tme@example.com\tInvoice\t\nddd444\tx@example.org\tme@example.com\tHi\tAnnounce <ANNOUNCE.example.com>\neee555\tx@example.org\tme@example.com\tHi\t'
  [ "$status" -eq 0 ]
  [[ "$output" == *$'aaa111\trule\tresumes'* ]]
  [[ "$output" == *$'bbb222\trule\tvendor-news'* ]]
  [[ "$output" != *ccc333* ]]
  [[ "$output" == *$'ddd444\trule\tlist-noise'* ]]
  [[ "$output" != *eee555* ]]
  [[ "$output" != *example* ]]
}

@test "match: a bad thread id is refused" {
  seed
  run bash "$IC" rules match <<<$'NOT-AN-ID\ta@example.com\tb@example.com\ts\t'; [ "$status" -eq 4 ]
}

@test "export-gmail: well-formed filter XML with label, archive and escaping" {
  seed
  printf -- '- name: amp\n  match: {subject_contains: "Q&A <1>"}\n  action: label+archive\n  label: Vendors/A B\n  origin: owner\n  added: 2026-12-11\n' >>"$CCXP_INBOX_RULES_FILE"
  run bash "$IC" rules export-gmail; [ "$status" -eq 0 ]
  printf '%s\n' "$output" >"$BATS_TEST_TMPDIR/mailFilters.xml"
  run python3 -I -c '
import sys, xml.etree.ElementTree as ET
ns={"a":"http://www.w3.org/2005/Atom","p":"http://schemas.google.com/apps/2006"}
t=ET.parse(sys.argv[1]).getroot(); es=t.findall("a:entry",ns); assert len(es)==4, len(es)
d=[{p.get("name"):p.get("value") for p in e.findall("p:property",ns)} for e in es]
assert d[0]=={"to":"Careers@Example.com","label":"Resumes"}, d[0]
assert d[1]["from"]=="@vendor.example.com" and d[1]["subject"]=="Newsletter" and d[1]["shouldArchive"]=="true" and d[1]["label"]=="Vendors/Acme", d[1]
assert d[2]["hasTheWord"]=="list:\"announce.example.com\"" and d[2]["label"]=="ccxp/archived" and d[2]["shouldArchive"]=="true", d[2]
assert d[3]["subject"]=="Q&A <1>" and d[3]["label"]=="Vendors/A B", d[3]
' "$BATS_TEST_TMPDIR/mailFilters.xml"
  [ "$status" -eq 0 ]
}

@test "plan: rule hits expand to create_label, label_thread and unlabel_thread, with counts by rule name" {
  seed
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tresumes\nbbb222\trule\tvendor-news\nddd444\trule\tlist-noise\neee555\tarchive'
  [ "$status" -eq 0 ]
  [[ "$output" == *$'DRY-RUN create_label\t-\tResumes'* ]]
  [[ "$output" == *$'DRY-RUN label_thread\taaa111\tResumes'* ]]
  [[ "$output" == *$'DRY-RUN label_thread\tbbb222\tVendors/Acme'* ]]
  [[ "$output" == *$'DRY-RUN unlabel_thread\tbbb222\tINBOX'* ]]
  [[ "$output" == *$'DRY-RUN label_thread\tddd444\tccxp/archived'* ]]
  [[ "$output" == *$'DRY-RUN unlabel_thread\tddd444\tINBOX'* ]]
  [[ "$output" == *"rules=list-noise:1,resumes:1,vendor-news:1"* ]]
  [[ "$output" != *example.com* ]]
  [[ "$output" != *$'label_thread\tbbb222\tccxp/archived'* ]]
}

@test "plan: a rule hit listed before the model's line wins (first line per thread)" {
  seed
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tresumes\naaa111\tarchive'
  [ "$status" -eq 0 ]
  [[ "$output" != *unlabel_thread* ]]
}

@test "plan: an unknown rule, a bad name or an invalid rules file stops the plan" {
  seed
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tnope'; [ "$status" -eq 4 ]
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tBad Name'; [ "$status" -eq 4 ]
  printf 'garbage: [' >"$CCXP_INBOX_RULES_FILE"
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tresumes'; [ "$status" -eq 4 ]
}

@test "plan: the model cannot smuggle an owner label or a system label through a label line" {
  seed
  run bash "$IC" plan --dry-run <<<$'aaa111\tlabel\tResumes'; [ "$status" -eq 4 ]
  run bash "$IC" plan --dry-run <<<$'aaa111\tlabel\tINBOX'; [ "$status" -eq 4 ]
}

@test "plan: rule hits need the capabilities of their actions under --routine" {
  seed
  REPO_R="$REPO"
  printf 'routines:\n  inbox:\n    allow: [gmail.label]\n' >"$CCXP_ROUTINES_PROFILE_FILE"
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO_R" <<<$'aaa111\trule\tresumes'; [ "$status" -eq 0 ]
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO_R" <<<$'bbb222\trule\tvendor-news'; [ "$status" -eq 5 ]
  printf 'routines:\n  inbox:\n    allow: [gmail.label, gmail.archive]\n' >"$CCXP_ROUTINES_PROFILE_FILE"
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO_R" <<<$'bbb222\trule\tvendor-news'; [ "$status" -eq 0 ]
}

@test "undo: the note records rule labels and the reverse calls remove them; no draft, send or delete path" {
  seed
  run bash "$IC" plan <<<$'aaa111\trule\tresumes\nbbb222\trule\tvendor-news'
  [ "$status" -eq 0 ]
  note="$(sed -n 's/^undo=//p' <<<"$output")"
  grep -q $'^label\taaa111\tResumes$' "$note"
  grep -q $'^label\tbbb222\tVendors/Acme$' "$note"
  grep -q $'^archive\tbbb222\tINBOX$' "$note"
  run bash "$IC" undo "$note"; [ "$status" -eq 0 ]
  [[ "$output" == *$'unlabel_thread\taaa111\tResumes'* ]]
  [[ "$output" == *$'label_thread\tbbb222\tINBOX'* ]]
  [[ "$output" != *example.com* ]]
  run grep -E 'send_message|forward|trash|delete|create_draft' <<<"$(bash "$IC" plan --dry-run <<<$'aaa111\trule\tresumes')"
  [ "$status" -ne 0 ]
}

@test "undo: a tampered note with a system label is refused" {
  printf 'label\taaa111\tTRASH\n' >"$BATS_TEST_TMPDIR/n.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/n.tsv"; [ "$status" -eq 4 ]
  printf 'archive\taaa111\tResumes\n' >"$BATS_TEST_TMPDIR/n.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/n.tsv"; [ "$status" -eq 4 ]
}

@test "privacy: no real address in the skill, the script or the tests" {
  run grep -rIn -E '@(synxdata|hashdata)\.' "$REPO_ROOT/inbox-clean" "$REPO_ROOT/tests/inbox_clean_rules.bats"
  [ "$status" -ne 0 ]
}

@test "the shipped example rules file validates and matches only example.com" {
  run bash "$IC" rules --file "$REPO_ROOT/inbox-clean/rules.example.yml" validate
  [ "$status" -eq 0 ]; [[ "$output" == *"ok rules=3"* ]]
  run bash -c "grep -oE '[A-Za-z0-9._-]+@[A-Za-z0-9.-]+' '$REPO_ROOT/inbox-clean/rules.example.yml' | grep -vE '@example\.com$'"
  [ "$status" -ne 0 ]
}

@test "match: a display name never counts, only the address (spoofed From and To)" {
  seed
  run bash "$IC" rules match <<<$'aaa111\t"x@vendor.example.com" <evil@example.org>\t"careers@example.com" <someone@example.org>\tHi\t'
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$IC" rules match <<<$'bbb222\tn@vendor.example.com\tMe <me@example.org>, "Careers, Team" <careers@example.com>\tHi\t'
  [[ "$output" == *$'bbb222\trule\tresumes'* ]]
}

@test "plan: create_label is emitted once per distinct label, also when one label name is a word of another" {
  mkdir -p "$(dirname "$CCXP_INBOX_RULES_FILE")"
  printf -- '- {name: one, match: {to: a@example.com}, action: label, label: Work Stuff, origin: owner, added: 2026-12-11}\n- {name: two, match: {to: b@example.com}, action: label, label: Stuff, origin: owner, added: 2026-12-11}\n' >"$CCXP_INBOX_RULES_FILE"
  run bash "$IC" plan --dry-run <<<$'aaa111\trule\tone\nbbb222\trule\ttwo\nccc333\trule\ttwo'
  [ "$status" -eq 0 ]
  [ "$(grep -c 'create_label' <<<"$output")" -eq 2 ]
  [[ "$output" == *$'create_label\t-\tStuff'* && "$output" == *$'create_label\t-\tWork Stuff'* ]]
}

@test "validate: a trailing newline in a label or name is refused; a missing explicit --file is an error" {
  mkdir -p "$(dirname "$CCXP_INBOX_RULES_FILE")"
  printf -- '- name: r\n  match: {to: a@example.com}\n  action: label\n  label: "Stuff\\n"\n  origin: owner\n  added: 2026-12-11\n' >"$CCXP_INBOX_RULES_FILE"
  run bash "$IC" rules validate; [ "$status" -eq 4 ]
  run bash "$IC" rules --file "$BATS_TEST_TMPDIR/typo.yml" validate; [ "$status" -eq 3 ]
  printf '\xff\xfe' >"$CCXP_INBOX_RULES_FILE"
  run bash "$IC" rules validate; [ "$status" -eq 3 ]
}

@test "undo: a ccxp/ label with odd characters is refused; star labels are system labels" {
  printf 'label\taaa111\tccxp/a b"; x\n' >"$BATS_TEST_TMPDIR/n.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/n.tsv"; [ "$status" -eq 4 ]
  printf 'label\taaa111\tYELLOW_STAR\n' >"$BATS_TEST_TMPDIR/n.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/n.tsv"; [ "$status" -eq 4 ]
}

@test "undecodable stdin is refused cleanly (no traceback)" {
  printf 'label\taaa111\t\xff\n' >"$BATS_TEST_TMPDIR/n.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/n.tsv"; [ "$status" -eq 4 ]
  [[ "$output" != *Traceback* ]]
  seed
  run bash -c "printf '\\xff\\n' | bash '$IC' rules match"; [ "$status" -eq 4 ]
  [[ "$output" != *Traceback* ]]
}

@test "a linked rules file stays a link, and its comments are kept in a named copy (T20261230-172672)" {
  seed
  mv "$CCXP_INBOX_RULES_FILE" "$BATS_TEST_TMPDIR/rules.yml"
  { echo "# why these rules"; cat "$BATS_TEST_TMPDIR/rules.yml"; } >"$BATS_TEST_TMPDIR/rules.tmp"
  mv "$BATS_TEST_TMPDIR/rules.tmp" "$BATS_TEST_TMPDIR/rules.yml"
  ln -s "$BATS_TEST_TMPDIR/rules.yml" "$CCXP_INBOX_RULES_FILE"
  chmod 640 "$BATS_TEST_TMPDIR/rules.yml"
  run bash "$IC" rules add --name one --to a@example.com --action label --label One
  [ "$status" -eq 0 ]
  [ -L "$CCXP_INBOX_RULES_FILE" ]
  [ "$(mode "$BATS_TEST_TMPDIR/rules.yml")" = "640" ]
  grep -q "name: one" "$BATS_TEST_TMPDIR/rules.yml"
  local copy
  copy="$(ls "$CCXP_INBOX_RULES_FILE".bak-*)"   # beside the profile's file, not in the linked folder
  [[ "$output" == *"$copy"* ]]
  grep -q "# why these rules" "$copy"
  [ "$(mode "$copy")" = "600" ]
  run bash "$IC" rules add --name two --to b@example.com --action label --label Two
  grep -q "# why these rules" "$copy"
  [ "$(ls "$CCXP_INBOX_RULES_FILE".bak-* | wc -l | tr -d ' ')" = 1 ]
}

@test "a # inside a value is no comment: no copy (T20261230-172672)" {
  seed
  run bash "$IC" rules add --name inv --from-domain vendor.example.com --subject-contains 'Invoice #4' --action archive
  [ "$status" -eq 0 ]
  run bash "$IC" rules add --name two --to b@example.com --action label --label Two
  [ "$status" -eq 0 ]
  [ -z "$(find "$(dirname "$CCXP_INBOX_RULES_FILE")" -name '*.bak-*')" ]
}
