#!/usr/bin/env bats
# verify-site/scripts: match-testplan.sh, report.sh, check-routes.sh,
# check-lighthouse.sh (skip + threshold paths), preview-up.sh / preview-down.sh,
# ensure-deps.sh and the verify.sh orchestrator. Offline: a fake `curl` serves
# fixture pages, a fake `npm` stands in for the build and the preview server,
# a fake `node` stands in for the Playwright check scripts, a fake `gh` records
# the PR edit. No real site, no network, no browser is ever launched. Scratch
# files go to VERIFY_SITE_TMP under the test's own tmp dir, never /tmp.

load test_helper

SCR="$REPO_ROOT/verify-site/scripts"

setup() {
  export VERIFY_SITE_TMP="$BATS_TEST_TMPDIR/vs"
  export FAKE_CURL_DIR="$BATS_TEST_TMPDIR/site"
  export FAKE_CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  mkdir -p "$VERIFY_SITE_TMP" "$FAKE_CURL_DIR"
  : > "$FAKE_CURL_LOG"
  export VERIFY_SITE_PROBE=false   # the ports of this machine do not decide a test
  export VERIFY_SITE_LOCKS="$BATS_TEST_TMPDIR"
  OTHER_PID=""
  BODY="$BATS_TEST_TMPDIR/body.md"
  RES="$BATS_TEST_TMPDIR/results.ndjson"
  OUT="$BATS_TEST_TMPDIR/updated.md"
}

teardown() {
  # never leak a preview process, whatever the test did
  local env_file
  for env_file in "$VERIFY_SITE_TMP/verify-site.env" "$VERIFY_SITE_TMP"/*/verify-site.env; do
    [ -f "$env_file" ] || continue
    # shellcheck disable=SC1090
    pid="$(. "$env_file" 2>/dev/null; echo "${PREVIEW_PID:-}")"
    [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  done
  [ -z "$OTHER_PID" ] || kill "$OTHER_PID" 2>/dev/null || true
  return 0
}

# ---- fakes -----------------------------------------------------------------

# fake_curl: serves $FAKE_CURL_DIR. URL path "/" -> ROOT, "/a/b/" -> a__b__ .
# A page exists when its file does; <key>.code overrides the status. Honors
# -o FILE, -w '%{http_code}', -f. FAKE_CURL_DOWN=1 simulates a refused connect.
fake_curl() {
  _fakebin_dir
  cat > "$FAKEBIN/curl" <<'SHIM'
#!/usr/bin/env bash
out="" fmt="" fail=0 url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;;
    -w) fmt="$2"; shift ;;
    -*f*) fail=1 ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
echo "$url" >> "$FAKE_CURL_LOG"
if [ -n "${FAKE_CURL_DOWN:-}" ]; then
  [ -n "$fmt" ] && printf '000'
  exit 7
fi
path="/${url#*://*/}"; path="${path%%\?*}"
key="${path#/}"; key="${key//\//__}"; [ -z "$key" ] && key=ROOT
code=404; [ -f "$FAKE_CURL_DIR/$key" ] && code=200
[ -f "$FAKE_CURL_DIR/$key.code" ] && code="$(cat "$FAKE_CURL_DIR/$key.code")"
if [ -n "$out" ] && [ "$code" = 200 ]; then
  if [ "$out" = /dev/null ]; then :; else cat "$FAKE_CURL_DIR/$key" > "$out"; fi
fi
[ -n "$fmt" ] && printf '%s' "$code"
if [ "$fail" = 1 ] && [ "$code" -ge 400 ]; then exit 22; fi
exit 0
SHIM
  chmod +x "$FAKEBIN/curl"
}

# fake_npm: logs argv to $FAKE_NPM_LOG; `run build` exits $FAKE_NPM_BUILD_RC
# (default 0); `run preview`/`run start` become a 30 s sleep (the "server").
fake_npm() {
  _fakebin_dir
  export FAKE_NPM_LOG="$BATS_TEST_TMPDIR/npm.log"
  cat > "$FAKEBIN/npm" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_NPM_LOG"
case "$*" in
  "run build"*) exit "${FAKE_NPM_BUILD_RC:-0}" ;;
  "run preview"*|"run start"*) exec sleep 30 ;;
  install*) exit "${FAKE_NPM_INSTALL_RC:-0}" ;;
esac
exit 0
SHIM
  chmod +x "$FAKEBIN/npm"
}

# fake_node: stands in for the Playwright scripts. One passing record per route (and width) it is
# given; FAKE_NODE_STOP_AFTER=<n> stops after n routes, as a crash does.
fake_node() {
  _fakebin_dir
  export FAKE_NODE_LOG="$BATS_TEST_TMPDIR/node.log"
  : > "$FAKE_NODE_LOG"
  cat > "$FAKEBIN/node" <<'SHIM'
#!/usr/bin/env bash
echo "$1 WIDTHS=${WIDTHS:-}" >> "$FAKE_NODE_LOG"
n=0
for r in $(jq -r '.[]' <<<"$ROUTES_JSON"); do
  if [ -n "${FAKE_NODE_STOP_AFTER:-}" ] && [ "$n" -ge "$FAKE_NODE_STOP_AFTER" ]; then exit 1; fi
  n=$((n+1))
  case "$1" in
    *a11y*) printf '{"check":"a11y","route":"%s","status":"pass","detail":"no violations"}\n' "$r" ;;
    *responsive*) for w in ${WIDTHS//,/ }; do
        printf '{"check":"responsive","route":"%s","width":%s,"status":"pass","detail":"ok"}\n' "$r" "$w"
      done ;;
  esac
done
exit 0
SHIM
  chmod +x "$FAKEBIN/node"
}

# fake_lighthouse <skills-root>: performance 82, the other three 95 and up.
fake_lighthouse() {
  export FAKE_LH_LOG="$BATS_TEST_TMPDIR/lh.log"
  : > "$FAKE_LH_LOG"
  mkdir -p "$1/verify-site/node_modules/.bin"
  cat > "$1/verify-site/node_modules/.bin/lighthouse" <<'SHIM'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in --output-path=*) o="${a#--output-path=}";; esac; done
echo "$1" >> "$FAKE_LH_LOG"
echo '{"categories":{"performance":{"score":0.82},"accessibility":{"score":0.95},"best-practices":{"score":1},"seo":{"score":1}}}' > "$o"
SHIM
  chmod +x "$1/verify-site/node_modules/.bin/lighthouse"
}

# serve: a real server on a free port, standing for somebody else's preview. Sets OTHER_PORT.
serve() {
  python3 -c 'import http.server as h
s = h.HTTPServer(("127.0.0.1", 0), h.SimpleHTTPRequestHandler)
print(s.server_port, flush=True)
s.serve_forever()' > "$BATS_TEST_TMPDIR/port" 2>/dev/null 3>&- &
  OTHER_PID=$!
  local i
  for i in $(seq 1 200); do [ -s "$BATS_TEST_TMPDIR/port" ] && break; sleep 0.05; done
  OTHER_PORT="$(cat "$BATS_TEST_TMPDIR/port")"
}

# site_project: a project dir that looks like an Astro site; prints its path.
site_project() {
  local d="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$d"; : > "$d/astro.config.mjs"
  printf '%s\n' "$d"
}

# env_file [url]: the env file preview-up.sh would have written.
env_file() {
  printf 'PREVIEW_PID=1\nURL=%s\nLOG_FILE=/dev/null\n' "${1:-http://127.0.0.1:4321}" \
    > "$VERIFY_SITE_TMP/verify-site.env"
}

res() {  # res <check> <status> [route]
  printf '{"check":"%s","route":"%s","status":"%s","detail":"d"}\n' "$1" "${3:-/}" "$2" >> "$RES"
}
seen() { # seen <source> <route>...
  jq -cn --arg s "$1" '{check: "discovery", source: $s, routes: $ARGS.positional}' --args "${@:2}" >> "$RES"
}
scores() { # scores <performance> <accessibility> <best-practices> <seo> [route]
  printf '{"check":"lighthouse","route":"%s","status":"pass","detail":"d","scores":{"performance":%s,"accessibility":%s,"best-practices":%s,"seo":%s}}\n' \
    "${5:-/}" "$1" "$2" "$3" "$4" >> "$RES"
}
width() { printf '{"check":"responsive","route":"%s","width":%s,"status":"pass","detail":"d"}\n' "$2" "$1" >> "$RES"; }
# checked_site: two routes from a sitemap, everything passed; Lighthouse sampled "/" only.
checked_site() {
  local r w
  : > "$RES"
  seen sitemap / /blog/
  res build pass
  for r in / /blog/; do
    res routes pass "$r"; res a11y pass "$r"
    for w in 375 768 1280; do width "$w" "$r"; done
  done
  scores 82 95 100 100
}

match() { run bash "$SCR/match-testplan.sh" "$BODY" "$RES" "$OUT"; }
# ticks <item>: the matcher ticks a body holding this one item.
ticks() { printf -- '- [ ] %s\n' "$1" > "$BODY"; match; [ "$status" -eq 0 ] && [ "$output" = 1 ]; }
none_ticks() {
  local item bad=0
  for item in "$@"; do
    if ticks "$item"; then echo "ticked: $item"; bad=1; fi
  done
  return "$bad"
}

# ---- match-testplan.sh, which runs match_testplan.py ------------------------

@test "match: ticks the claims a run measured" {
  checked_site
  local item
  for item in 'Every route returns 200' 'All routes load, no 500s' 'No 404s or 500s' '`/blog/` returns 200' \
    '`npm run build` exits 0' 'Build green.' 'The site builds without errors' \
    'Lighthouse perf >= 80, a11y >= 90' 'Lighthouse Performance ≥ 80 on the home page' \
    'Lighthouse scores meet thresholds' 'Lighthouse: performance 80+, accessibility 90+, SEO 100' \
    'LIGHTHOUSE scores at least 80' 'No horizontal overflow at 375px, 768px and 1280px' \
    'No horizontal scroll on mobile' 'Mobile 375px has no horizontal overflow' 'axe reports no violations' \
    'a11y: axe reports nothing' 'No a11y violations on any page' 'Accessibility audit passes (axe, WCAG 2 AA)' \
    'axe-core reports no violations' 'Verify `npm run build` passes locally' 'Confirm that all pages return 200' \
    'The build completes without errors' 'Build has no errors' 'No 500 errors' '`/` returns 200' \
    'Lighthouse: all scores >= 80' 'Lighthouse scores 80 or higher' 'Lighthouse passes on all sampled pages' \
    'No horizontal overflow down to 375px' 'Lighthouse >= 80 in all 4 categories' \
    'All 4 Lighthouse scores are at least 80'; do
    ticks "$item" || { echo "not ticked: $item"; echo "$output"; false; }
  done
}

@test "match: an item that says more than was measured is left for a person" {
  checked_site
  none_ticks 'The new menu loads' 'Mobile menu opens on tap' 'Keyboard navigation works' 'Focus ring is visible' \
    'axe reports no violations and the modal traps focus' 'Performance of the importer is unchanged' \
    'The pricing table stacks on mobile' 'README renders the route table' 'Copy reads well on every page' \
    'Home page renders' 'Page loads in under 2s' 'Responsive at 375px' 'No broken links' 'No console errors' \
    'Build does not warn' '`/missing` returns 404' 'No route returns 200' 'axe reports violations' \
    'Lighthouse report attached to the PR' 'SEO-friendly titles' 'WCAG 2.1 AA audit passes' \
    'Overflow menu has no errors' 'Lighthouse performance below 80' 'Check subroutes copy' 'See rack 2000'
}

@test "match: a comparison needs a number, and a word must mean what was measured" {
  checked_site
  none_ticks 'Performance is better' 'Lighthouse scores are higher' 'SEO is better' 'Lighthouse scores remain' \
    'Lighthouse scores are green' 'Performance is ok' 'Scores pass' 'No horizontal overflow at 375px and down' \
    'No horizontal overflow at 375px or down' 'No errors on the 404 page' 'No scrolling on mobile' \
    'No scrollbars on desktop' 'All pages load without errors'
}

@test "match: the whole item is read, its indented and wrapped lines too" {
  checked_site
  local body
  for body in $'- [ ] Every route returns 200\n  for logged-in users' $'- [ ] Every route returns 200\nfor logged-in users' \
    $'- [ ] No horizontal overflow at 375px\n\n  - with the cart drawer open' \
    $'- [ ] After deploy, on production:\n  - [ ] Every route returns 200'; do
    printf '%s\n' "$body" > "$BODY"
    match
    [ "$output" = 0 ] || { echo "ticked: $body"; false; }
  done
  printf '%s\n' '- [ ] Every route returns 200' '- [ ] Build green' '' 'Notes follow.' '## Next' > "$BODY"
  match
  [ "$output" = 2 ]
}

@test "match: an example in code or in a comment is not an item" {
  checked_site
  printf '%s\n' '```md' '- [ ] Build green' '```' '<!--' '- [ ] Every route returns 200' '-->' '- [ ] Build green' > "$BODY"
  match
  [ "$output" = 1 ]
  grep -qF -- '- [ ] Every route returns 200' "$OUT"
  [ "$(grep -cF -- '- [ ] Build green' "$OUT")" = 1 ]
}

@test "match: the after-merge part is left alone, however it is headed" {
  checked_site
  local head
  for head in $'### Post-merge\n#### Production' $'### Post-merge\n```\n# deploy first\n```' '### **Post-merge**' \
    '### Post merge' '## After merge' '**Post-merge**' 'After deploy:' '### After merging' '**After merging**' \
    '### Once merged' '### After the PR merges' '### Post-release'; do
    printf '%s\n- [ ] Every route returns 200\n' "$head" > "$BODY"
    match
    [ "$output" = 0 ] || { echo "ticked under: $head"; false; }
  done
  printf '%s\n' '### Post-merge' '- [ ] tag it' '### Pre-merge' '- [ ] Build green' > "$BODY"
  match
  [ "$output" = 1 ]
}

@test "match: 'every page' is seen however it is worded, and '/' between two words is no path" {
  : > "$RES"; seen crawl / /blog/; res routes pass /; res routes pass /blog/; scores 82 95 100 100
  none_ticks 'All of the pages return 200' 'All the site pages return 200' 'Pages all return 200' \
    'Routes all load' 'No 404s / 500s' 'No 404 / 500 errors'
  : > "$RES"; seen sitemap / /blog/; res routes pass /; res routes pass /blog/; scores 82 95 100 100
  none_ticks 'Lighthouse passes on all of the pages' 'Pages all pass Lighthouse' 'Lighthouse passes on the pages'
}

@test "match: a path keeps its case" {
  : > "$RES"; seen sitemap /About/; res routes pass /About/
  ticks '`/About/` returns 200'
  none_ticks '`/about/` returns 200'
}

@test "match: a path, a width and a score must have been measured" {
  checked_site
  none_ticks '`/pricing` returns 200' 'No horizontal overflow at 320px' 'Lighthouse perf >= 90' \
    'Lighthouse 90+ in every category' 'Lighthouse perf >= 80, a11y >= 96' 'Lighthouse on `/blog/` passes' \
    'Lighthouse perf 80, 90 seo best practices'
}

@test "match: 'every page' needs every route known and checked" {
  checked_site
  none_ticks 'Lighthouse passes on every route' 'Lighthouse perf >= 80 on all pages'
  : > "$RES"; seen crawl / ; res routes pass; res a11y pass
  none_ticks 'Every route returns 200' 'No 404s' 'No a11y violations on any page'
  ticks 'axe reports no violations'
  : > "$RES"; seen sitemap / /blog/; res routes pass
  none_ticks 'Every route returns 200'
  : > "$RES"; res routes pass
  none_ticks 'All routes return 200'
}

@test "match: one failing route fails the whole family" {
  checked_site; res routes fail /blog/
  none_ticks 'All routes return 200' '`/` returns 200'
}

@test "match: a family with no results, or only skips, never ticks" {
  res lighthouse skip; res a11y skip
  none_ticks 'Lighthouse scores pass' 'axe reports no violations' 'Every route returns 200' 'Build green'
}

@test "match: an unknown status counts as a failure, not a pass" {
  checked_site; res routes error
  none_ticks 'Every route returns 200'
}

@test "match: an unparseable results line fails closed, ticking nothing" {
  checked_site
  echo 'this is not json' >> "$RES"
  printf '%s\n' '- [ ] Every route returns 200' > "$BODY"
  match
  [ "${lines[-1]}" = 0 ]
  if grep -q '\[x\]' "$OUT"; then return 1; fi
}

@test "match: a final fail record without a trailing newline is not dropped" {
  checked_site
  printf '%s' '{"check":"routes","status":"fail"}' >> "$RES"
  none_ticks 'Every route returns 200'
}

@test "match: the build item needs a build the run made" {
  : > "$RES"
  none_ticks '`npm run build` exits 0' 'Build green'
}

@test "match: already-ticked items stay ticked, never unticked, never counted" {
  checked_site; res routes fail
  printf '%s\n' '- [x] Every route returns 200' '- [X] Lighthouse ok' '- [ ] axe reports no violations' > "$BODY"
  match
  [ "$output" = 1 ]
  grep -qF -- '- [x] Every route returns 200' "$OUT"
  grep -qF -- '- [X] Lighthouse ok' "$OUT"
  grep -qF -- '- [x] axe reports no violations' "$OUT"
}

@test "match: a step for after the merge is left alone" {
  checked_site
  printf '%s\n' '### Pre-merge' '- [ ] Build green' '### Post-merge' '- [ ] Every route returns 200' > "$BODY"
  match
  [ "$output" = 1 ]
  grep -qF -- '- [ ] Every route returns 200' "$OUT"
}

@test "match: text other than the checkbox is preserved byte for byte" {
  checked_site
  printf '# Title\r\n\r\nSome prose with [ ] brackets.\r\n  - [ ] Every route returns 200\r\n```\r\ncode\r\n```' > "$BODY"
  match
  [ "$output" = 1 ]
  cmp <(sed 's/\[x\]/[ ]/' "$OUT") <(sed '' "$BODY")
}

@test "match: writes only to the output file and VERIFY_SITE_TMP stays untouched" {
  checked_site
  ticks 'Every route returns 200'
  [ -z "$(ls -A "$VERIFY_SITE_TMP")" ]
}

@test "match: missing arguments or results file exit non-zero" {
  run bash "$SCR/match-testplan.sh"
  [ "$status" -ne 0 ]
  printf '%s\n' '- [ ] Every route returns 200' > "$BODY"
  run bash "$SCR/match-testplan.sh" "$BODY" "$BATS_TEST_TMPDIR/nope" "$OUT"
  [ "$status" -ne 0 ]
}

# ---- report.sh -------------------------------------------------------------

@test "report: per-family counts, failing routes, and the human-only items" {
  res routes pass /; res routes fail /blog/; res routes skip /x/
  res a11y pass
  printf '{"check":"responsive","route":"/m","status":"fail","detail":"overflow at 375"}\n' >> "$RES"
  printf '%s\n' '- [ ] Copy reads well' '- [x] Routes load' > "$OUT"
  run bash "$SCR/report.sh" "$RES" "$BODY" "$OUT" 3
  [ "$status" -eq 0 ]
  [[ "$output" == *"# verify-site report"* ]]
  [[ "$output" == *"**Items auto-ticked**: 3"* ]]
  [[ "$output" == *"### routes — 1 pass, 1 fail, 1 skip"* ]]
  [[ "$output" == *'`/blog/`: d'* ]]
  [[ "$output" == *"### a11y — 1 pass, 0 fail, 0 skip"* ]]
  [[ "$output" == *"### lighthouse — 0 pass, 0 fail, 0 skip"* ]]
  [[ "$output" == *'`/m`: overflow at 375'* ]]
  [[ "$output" == *"  - [ ] Copy reads well"* ]]
  [[ "$output" != *"Routes load"* ]]
}

@test "report: says none when nothing is left for a human" {
  : > "$RES"; printf '%s\n' '- [x] done' > "$OUT"
  run bash "$SCR/report.sh" "$RES" "$BODY" "$OUT" 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"_(none)_"* ]]
}

@test "report: a missing results file exits non-zero" {
  run bash "$SCR/report.sh" "$BATS_TEST_TMPDIR/nope" "$BODY" "$OUT" 0
  [ "$status" -ne 0 ]
}

# ---- check-routes.sh -------------------------------------------------------

routes() { run bash -c "printf '%s\n' \"\$@\" | bash '$SCR/check-routes.sh'" _ "$@"; }

@test "routes: 200 passes, anything else fails with the code; exit 1 on any failure" {
  fake_curl; env_file http://127.0.0.1:4321
  : > "$FAKE_CURL_DIR/ROOT"; : > "$FAKE_CURL_DIR/blog__"; : > "$FAKE_CURL_DIR/moved"
  echo 301 > "$FAKE_CURL_DIR/moved.code"
  routes / /blog/ /moved /missing/
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | jq -rs 'map(.status) | join(",")')" = "pass,pass,fail,fail" ]
  [ "$(printf '%s\n' "$output" | jq -rs '.[2].detail')" = 'HTTP 301' ]
  [ "$(printf '%s\n' "$output" | jq -rs '.[3].detail')" = 'HTTP 404' ]
  [ "$(printf '%s\n' "$output" | jq -rs 'map(.check) | unique | join(",")')" = routes ]
}

@test "routes: all passing exits 0; leading slash added; blank lines skipped" {
  fake_curl; env_file http://127.0.0.1:4321
  : > "$FAKE_CURL_DIR/ROOT"; : > "$FAKE_CURL_DIR/blog__"
  routes "" / blog/ ""
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 2 ]
  [ "$(printf '%s\n' "$output" | jq -rs '.[1].route')" = "/blog/" ]
  grep -qx 'http://127.0.0.1:4321/blog/' "$FAKE_CURL_LOG"
}

@test "routes: an unreachable server is a failure, never a pass" {
  fake_curl; env_file; export FAKE_CURL_DOWN=1
  routes /
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | jq -r '.status')" = fail ]
}

@test "routes: only ever requests the preview URL from the env file" {
  fake_curl; env_file http://127.0.0.1:4321
  : > "$FAKE_CURL_DIR/ROOT"
  routes / /a/
  run grep -vE '^http://127\.0\.0\.1:4321/' "$FAKE_CURL_LOG"
  [ "$status" -eq 1 ]
}

@test "routes: no env file means no run (cannot guess a URL)" {
  fake_curl
  routes /
  [ "$status" -ne 0 ]
  [ ! -s "$FAKE_CURL_LOG" ]
}

# ---- check-lighthouse.sh / check-a11y.sh / check-responsive.sh -------------

@test "lighthouse: not installed is a skip record (and match then never ticks it)" {
  local root; root="$(space_skills_root)"
  env_file
  run bash -c "echo / | bash '$root/verify-site/scripts/check-lighthouse.sh'"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.status')" = skip ]
}

@test "lighthouse: scores are compared with the thresholds (fake lighthouse binary)" {
  local root; root="$(space_skills_root)"
  mkdir -p "$root/verify-site/node_modules/.bin"
  cat > "$root/verify-site/node_modules/.bin/lighthouse" <<'SHIM'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in --output-path=*) o="${a#--output-path=}";; esac; done
echo "$1" >> "$FAKE_LH_LOG"
case "$1" in
  *bad*) echo "boom" >&2; exit 1 ;;
  *slow*) echo '{"categories":{"performance":{"score":0.5},"accessibility":{"score":1},"best-practices":{"score":1},"seo":{"score":1}}}' > "$o" ;;
  *) echo '{"categories":{"performance":{"score":0.95},"accessibility":{"score":0.96},"best-practices":{"score":1},"seo":{"score":0.9}}}' > "$o" ;;
esac
SHIM
  chmod +x "$root/verify-site/node_modules/.bin/lighthouse"
  export FAKE_LH_LOG="$BATS_TEST_TMPDIR/lh.log"
  env_file http://127.0.0.1:4321
  run bash -c "printf '%s\n' / slow/ bad/ | bash '$root/verify-site/scripts/check-lighthouse.sh'"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | jq -rs 'map(.status) | join(",")')" = "pass,fail,fail" ]
  [[ "$output" == *"perf 50<80"* ]]
  [[ "$output" == *"lighthouse failed: boom"* ]]
  [ "$(printf '%s\n' "$output" | jq -rs '.[0].scores.performance')" = 95 ]
  [ -z "$(ls "$VERIFY_SITE_TMP" | grep -E '^lh-' || true)" ]
  if grep -vE '^http://127\.0\.0\.1:4321/' "$FAKE_LH_LOG"; then return 1; fi
}

@test "a11y and responsive: empty stdin is a skip record, no browser started" {
  env_file
  for c in a11y responsive; do
    run bash -c "bash '$SCR/check-$c.sh' < /dev/null"
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.status')" = skip ]
    [ "$(printf '%s' "$output" | jq -r '.check')" = "$c" ]
  done
}

# ---- preview-up.sh / preview-down.sh ---------------------------------------

@test "preview-up: no framework and no config exits 2 and writes no env file" {
  fake_curl; fake_npm
  local d="$BATS_TEST_TMPDIR/empty"; mkdir -p "$d"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 2 ]
  [[ "$output" == *"could not auto-detect framework"* ]]
  [ ! -f "$VERIFY_SITE_TMP/verify-site.env" ]
  [ ! -s "$FAKE_NPM_LOG" ]
}

@test "preview-up/down: detects Astro, builds, serves, records pid and url, then stops" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d; d="$(site_project)"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Preview up"* ]]
  assert_calls "$FAKE_NPM_LOG" '^run build$'
  assert_calls "$FAKE_NPM_LOG" '^run preview -- --host 127\.0\.0\.1 --port 4321$'
  grep -qx 'URL=http://127.0.0.1:4321' "$VERIFY_SITE_TMP/verify-site.env"
  pid="$(sed -n 's/^PREVIEW_PID=//p' "$VERIFY_SITE_TMP/verify-site.env")"
  kill -0 "$pid"
  run bash "$SCR/preview-down.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"stopped"* ]]
  if kill -0 "$pid" 2>/dev/null; then return 1; fi
  [ ! -f "$VERIFY_SITE_TMP/verify-site.env" ]
}

@test "preview-up: Next and Vite defaults use their own ports" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d="$BATS_TEST_TMPDIR/next"; mkdir -p "$d"; : > "$d/next.config.js"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  grep -qx 'URL=http://127.0.0.1:3000' "$VERIFY_SITE_TMP/verify-site.env"
  assert_calls "$FAKE_NPM_LOG" '^run start -- -p 3000$'
  bash "$SCR/preview-down.sh"
  d="$BATS_TEST_TMPDIR/vite"; mkdir -p "$d"; : > "$d/vite.config.ts"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  grep -qx 'URL=http://127.0.0.1:4173' "$VERIFY_SITE_TMP/verify-site.env"
  bash "$SCR/preview-down.sh"
}

@test "preview-up: .verify-site.json overrides the detected commands and url" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d; d="$(site_project)"
  printf '{"preview":{"build":"echo custom-build","start":"exec sleep 30","url":"http://127.0.0.1:5999"}}\n' > "$d/.verify-site.json"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"custom-build"* ]]
  grep -qx 'URL=http://127.0.0.1:5999' "$VERIFY_SITE_TMP/verify-site.env"
  [ ! -s "$FAKE_NPM_LOG" ]
  bash "$SCR/preview-down.sh"
}

@test "preview-up: a server process that dies exits 3, cleans the env file, prints the log" {
  fake_curl
  local d; d="$(site_project)"
  printf '{"preview":{"build":"true","start":"echo boom-from-server; exit 1","url":"http://127.0.0.1:5999"}}\n' > "$d/.verify-site.json"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 3 ]
  [[ "$output" == *"preview process died"* ]]
  [[ "$output" == *"boom-from-server"* ]]
  [ ! -f "$VERIFY_SITE_TMP/verify-site.env" ]
}

@test "preview-up: a live preview of the same folder is left alone, not stopped" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d; d="$(site_project)"
  bash -c "cd '$d' && bash '$SCR/preview-up.sh'" >/dev/null
  first="$(sed -n 's/^PREVIEW_PID=//p' "$VERIFY_SITE_TMP/verify-site.env")"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 3 ]
  [[ "$output" == *"of another run is up"* ]]
  kill -0 "$first"
  bash "$SCR/preview-down.sh"
}

@test "preview-up: a server already on the port is not our preview" {
  unset VERIFY_SITE_PROBE
  serve
  local d; d="$(site_project)"
  printf '{"preview":{"build":"true","start":"false","url":"http://127.0.0.1:%s"}}\n' "$OTHER_PORT" > "$d/.verify-site.json"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -ne 0 ]
  [[ "$output" != *"Preview up"* ]]
  [[ "$output" == *"already listens"* ]]
}

@test "preview-up: waits for preview.ready_path" {
  fake_curl
  : > "$FAKE_CURL_DIR/health"
  local d; d="$(site_project)"
  printf '{"preview":{"build":"true","start":"exec sleep 5","url":"http://127.0.0.1:5999","ready_path":"/health"}}\n' > "$d/.verify-site.json"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  bash "$SCR/preview-down.sh"
}

@test "preview-down: nothing to stop exits 0; a stale env file is removed" {
  run bash "$SCR/preview-down.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to stop"* ]]
  printf 'PREVIEW_PID=999999\nURL=http://127.0.0.1:1\n' > "$VERIFY_SITE_TMP/verify-site.env"
  run bash "$SCR/preview-down.sh"
  [ "$status" -eq 0 ]
  [ ! -f "$VERIFY_SITE_TMP/verify-site.env" ]
}

# ---- ensure-deps.sh --------------------------------------------------------

@test "ensure-deps: skips when playwright and lighthouse are already installed" {
  fake_npm
  local root; root="$(space_skills_root)"
  mkdir -p "$root/verify-site/node_modules/playwright" "$root/verify-site/node_modules/lighthouse"
  run bash "$root/verify-site/scripts/ensure-deps.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$FAKE_NPM_LOG" ]
}

@test "ensure-deps: installs into the skill dir, honoring NPM_REGISTRY, then fetches chromium" {
  fake_npm
  local root; root="$(space_skills_root)"
  mkdir -p "$root/verify-site/node_modules/.bin"
  printf '#!/usr/bin/env bash\necho "pw $*" >> "$FAKE_NPM_LOG"\n' > "$root/verify-site/node_modules/.bin/playwright"
  chmod +x "$root/verify-site/node_modules/.bin/playwright"
  NPM_REGISTRY=https://registry.example.invalid run bash "$root/verify-site/scripts/ensure-deps.sh"
  [ "$status" -eq 0 ]
  assert_calls "$FAKE_NPM_LOG" '^install --no-audit --no-fund --registry https://registry\.example\.invalid$'
  assert_calls "$FAKE_NPM_LOG" '^pw install chromium$'
  [[ "$output" == *"deps ready"* ]]
}

@test "ensure-deps: a failed npm install exits non-zero without claiming success" {
  fake_npm; export FAKE_NPM_INSTALL_RC=1
  local root; root="$(space_skills_root)"
  run bash "$root/verify-site/scripts/ensure-deps.sh"
  [ "$status" -ne 0 ]
  [[ "$output" != *"deps ready"* ]]
}

# ---- verify.sh -------------------------------------------------------------

@test "verify.sh: PR number is required and must be numeric" {
  run bash "$SCR/verify.sh"
  [ "$status" -ne 0 ]
  run bash "$SCR/verify.sh" 12abc
  [ "$status" -eq 1 ]
  [[ "$output" == *"must be numeric"* ]]
}

@test "verify.sh: an unresolvable repo exits 2 before building anything" {
  fake_npm
  local root; root="$(space_skills_root)"
  mkdir -p "$BATS_TEST_TMPDIR/gh"; fake_gh "$BATS_TEST_TMPDIR/gh"
  run bash "$root/verify-site/scripts/verify.sh" 7
  [ "$status" -eq 2 ]
  [ ! -s "$FAKE_NPM_LOG" ]
}

# e2e_setup: fake gh/curl/npm/node/lighthouse, a skills root with a space, a site project checked out
# at the PR head.
e2e_setup() {
  fake_curl; fake_npm; fake_node
  ROOT="$(space_skills_root)"
  mkdir -p "$ROOT/verify-site/node_modules/playwright" "$ROOT/verify-site/node_modules/lighthouse"
  fake_lighthouse "$ROOT"
  GHFX="$BATS_TEST_TMPDIR/ghfx"; mkdir -p "$GHFX"
  fake_gh "$GHFX"
  echo example-org/example-repo > "$GHFX/repo_view_json_nameWithOwner_jq_nameWithOwner.txt"
  BODY_FX="$GHFX/pr_view_7_repo_example_org_example_repo_json_body_jq_body.txt"
  HEAD_FX="$GHFX/pr_view_7_repo_example_org_example_repo_json_headRefOid_jq_headRefOid.txt"
  printf '%s\n' '## Test plan' '- [ ] Every route returns 200' '- [ ] npm run build is green' \
    '- [ ] Lighthouse perf >= 80' '- [ ] No horizontal overflow at 375px' '- [ ] axe reports no violations' \
    '- [ ] Copy review' > "$BODY_FX"
  : > "$GHFX/pr_edit_7_repo_example_org_example_repo_body_file.txt"
  : > "$FAKE_CURL_DIR/ROOT"; : > "$FAKE_CURL_DIR/blog__"
  printf '<urlset><loc>https://prod.example/</loc>\n<loc>https://prod.example/blog/</loc></urlset>' > "$FAKE_CURL_DIR/sitemap.xml"
  PROJ="$(site_project)"
  git -C "$PROJ" init -q -b main; git_identity "$PROJ"
  commit_site
}

# commit_site: commit what is in the project and make it the PR head.
commit_site() {
  git -C "$PROJ" add -A
  git -C "$PROJ" commit -q --allow-empty -m site
  git -C "$PROJ" rev-parse HEAD > "$HEAD_FX"
}
config() { printf '%s\n' "$1" > "$PROJ/.verify-site.json"; commit_site; }
run_verify() { run bash -c "cd '$PROJ' && bash '$ROOT/verify-site/scripts/verify.sh' 7"; }
# The folder of the one run, and the body it sent to GitHub.
run_folder() { echo "$VERIFY_SITE_TMP"/site-verify.*; }
sent_body() { cat "$(sed -n 's/^pr edit 7 .* --body-file //p' "$FAKE_GH_LOG")"; }
results() { cat "$(run_folder)/verify-site-results.ndjson"; }

@test "verify.sh end to end (all fakes): ticks what passed, edits the PR once, tears down" {
  e2e_setup
  run_verify
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"Discovered 2 routes"* ]]
  [[ "$output" == *"Ticked 5 item(s)."* ]]
  assert_calls "$FAKE_GH_LOG" '^pr edit 7 --repo example-org/example-repo --body-file '
  [ "$(grep -c '^pr edit' "$FAKE_GH_LOG")" = 1 ]
  [[ "$output" == *"- [ ] Copy review"* ]]
  [ "$(results | wc -l | tr -d ' ')" -ge 4 ]
  # torn down unconditionally
  [ ! -f "$(run_folder)/verify-site.env" ]
  # nothing was posted anywhere but the one PR edit
  refute_calls "$FAKE_GH_LOG" '^(pr (comment|review|merge)|api|issue)'
}

@test "verify.sh end to end: a failing route leaves its item unticked, still tears down" {
  e2e_setup
  rm "$FAKE_CURL_DIR/blog__"
  run_verify
  [ "$status" -eq 0 ]
  [[ "$output" == *'`/blog/`: HTTP 404'* ]]
  [[ "$output" == *"- [ ] Every route returns 200"* ]]
  [ ! -f "$(run_folder)/verify-site.env" ]
}

@test "verify.sh end to end: a build failure stops before any check and tears down" {
  e2e_setup
  export FAKE_NPM_BUILD_RC=1
  run_verify
  [ "$status" -ne 0 ]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
  [ ! -f "$(run_folder)/verify-site.env" ]
}

# ---- what was not looked at is not a pass (T20261230-204727) ---------------

@test "verify.sh: a checkout that is not the PR head is refused before anything is built" {
  e2e_setup
  echo change > "$PROJ/page.txt"; git -C "$PROJ" add -A; git -C "$PROJ" commit -qm local
  run_verify
  [ "$status" -eq 5 ]
  [[ "$output" == *"not at the head of PR #7"* ]]
  [ ! -s "$FAKE_NPM_LOG" ]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
}

@test "verify.sh: a change that is not committed is refused" {
  e2e_setup
  echo change > "$PROJ/page.txt"
  run_verify
  [ "$status" -eq 5 ]
  [[ "$output" == *"page.txt"* ]]
  [ ! -s "$FAKE_NPM_LOG" ]
}

@test "verify.sh: a PR head that moves during the run ticks nothing" {
  e2e_setup
  config "{\"preview\":{\"build\":\"echo 1111111111111111111111111111111111111111 > '$HEAD_FX'\",\"start\":\"exec sleep 30\",\"url\":\"http://127.0.0.1:4321\"}}"
  run_verify
  [ "$status" -eq 5 ]
  [[ "$output" == *"moved during the run"* ]]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
}

@test "verify.sh: each run has its own folder" {
  e2e_setup
  run_verify; run_verify
  [ "$status" -eq 0 ]
  [ "$(ls -d "$VERIFY_SITE_TMP"/site-verify.*/ | wc -l | tr -d ' ')" = 2 ]
  [ ! -e "$VERIFY_SITE_TMP/verify-site.env" ]
  [ ! -e "$VERIFY_SITE_TMP/verify-site-results.ndjson" ]
}

@test "verify.sh: a description changed during the run is not written over" {
  e2e_setup
  config "{\"preview\":{\"build\":\"echo '- [ ] added meanwhile' >> '$BODY_FX'\",\"start\":\"exec sleep 30\",\"url\":\"http://127.0.0.1:4321\"}}"
  run_verify
  [ "$status" -eq 0 ]
  sent_body | grep -qF -- '- [ ] added meanwhile'
}

@test "verify.sh: the routes, thresholds, switches and widths of .verify-site.json are used" {
  e2e_setup
  config '{"routes":["/","/docs/"],"lighthouse":{"thresholds":{"performance":85},"sample_routes":["/blog/"]},"a11y":{"enabled":false},"responsive":{"widths":[375,320]}}'
  run_verify
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *'`/docs/`: HTTP 404'* ]]
  [[ "$output" == *"perf 82<85"* ]]
  [ "$(cat "$FAKE_LH_LOG")" = "http://127.0.0.1:4321/blog/" ]
  refute_calls "$FAKE_NODE_LOG" 'a11y'
  assert_calls "$FAKE_NODE_LOG" 'responsive.*WIDTHS=375,320$'
  sent_body | grep -qF -- '- [ ] Lighthouse perf >= 80'
  sent_body | grep -qF -- '- [ ] axe reports no violations'
}

@test "verify.sh: a setting it does not know is refused, not ignored" {
  local bad
  e2e_setup
  for bad in '{"lighthouse":{"treshholds":{"performance":85}}}' '{"route":["/"]}' \
    '{"responsive":{"widths":[]}}' '{"a11y":{"enabled":"no"}}' ''; do
    config "$bad"
    run_verify
    [ "$status" -eq 2 ] || { echo "accepted: $bad"; false; }
    [ ! -s "$FAKE_NPM_LOG" ]
  done
}

@test "verify.sh: a check that stops half way is no pass" {
  e2e_setup
  export FAKE_NODE_STOP_AFTER=1
  run_verify
  [ "$status" -eq 1 ]
  [[ "$output" == *"NOT A PASS"* ]]
  [[ "$output" == *'`/blog/`: not checked'* ]]
  sent_body | grep -qF -- '- [ ] No horizontal overflow at 375px'
  sent_body | grep -qF -- '- [ ] axe reports no violations'
}

@test "verify.sh: a check that cannot run at all says so and fails the run" {
  e2e_setup
  rm "$ROOT/verify-site/node_modules/.bin/lighthouse"
  run_verify
  [ "$status" -eq 1 ]
  [[ "$output" == *"NOT A PASS: lighthouse"* ]]
}

@test "verify.sh: a sitemap part that cannot be read stops the run" {
  e2e_setup
  rm "$FAKE_CURL_DIR/sitemap.xml"
  printf '<sitemapindex><loc>https://prod.example/sitemap-0.xml</loc></sitemapindex>' > "$FAKE_CURL_DIR/sitemap-index.xml"
  run_verify
  [ "$status" -eq 6 ]
  [[ "$output" == *"sitemap-0.xml"* ]]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
}

@test "verify.sh: without a sitemap or a route list the home page's links are followed" {
  e2e_setup
  rm "$FAKE_CURL_DIR/sitemap.xml"
  printf '<a\n class="x" href="/blog/#top">b</a><a href="//cdn.example/x">c</a><link rel="icon" href="/icon?5f1a"><div data-href="/nope"></div>' > "$FAKE_CURL_DIR/ROOT"
  run_verify
  [[ "$output" == *"Discovered 2 routes from crawl"* ]]
}

@test "verify.sh: without a sitemap, a home page that cannot be read stops the run" {
  e2e_setup
  rm "$FAKE_CURL_DIR/sitemap.xml" "$FAKE_CURL_DIR/ROOT"
  : > "$FAKE_CURL_DIR/health"
  config '{"preview":{"ready_path":"/health"}}'
  run_verify
  [ "$status" -eq 6 ]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
}

# A single-page app answers a path it does not have with its home page and 200.
@test "verify.sh: a page served where the sitemap index would be does not hide the sitemap" {
  e2e_setup
  printf '<!doctype html><html></html>' > "$FAKE_CURL_DIR/sitemap-index.xml"
  run_verify
  [[ "$output" == *"Discovered 2 routes from sitemap"* ]]
}

@test "verify.sh: a sitemap index at /sitemap.xml is followed" {
  e2e_setup
  printf '<sitemapindex><sitemap><loc>https://prod.example/sitemap-0.xml</loc></sitemap></sitemapindex>' > "$FAKE_CURL_DIR/sitemap.xml"
  printf '<urlset><loc> https://prod.example/blog/ </loc></urlset>' > "$FAKE_CURL_DIR/sitemap-0.xml"
  run_verify
  [[ "$output" == *"Discovered 2 routes from sitemap"* ]]
  [ "$(results | jq -r 'select(.check == "discovery") | .routes | join(" ")')" = "/ /blog/" ]
}

@test "verify.sh: a sitemap that is not one, or holds an address it cannot read, stops the run" {
  local bad
  e2e_setup
  printf '<sitemapindex><loc>https://prod.example/sitemap-0.xml</loc></sitemapindex>' > "$FAKE_CURL_DIR/sitemap-index.xml"
  for bad in '<!doctype html><html></html>' '<urlset><loc></loc></urlset>' \
    '<sitemapindex><loc>https://prod.example/sitemap-1.xml</loc></sitemapindex>'; do
    printf '%s' "$bad" > "$FAKE_CURL_DIR/sitemap-0.xml"
    run_verify
    [ "$status" -eq 6 ] || { echo "accepted: $bad"; echo "$output"; false; }
  done
}

@test "verify.sh: an index that holds an address it cannot read stops the run" {
  e2e_setup
  printf '<sitemapindex><loc><b>x</b></loc></sitemapindex>' > "$FAKE_CURL_DIR/sitemap-index.xml"
  run_verify
  [ "$status" -eq 6 ]
  refute_calls "$FAKE_GH_LOG" '^pr edit'
}

@test "verify.sh: addresses in CDATA are read" {
  e2e_setup
  printf '<urlset><loc><![CDATA[https://prod.example/blog/]]></loc></urlset>' > "$FAKE_CURL_DIR/sitemap.xml"
  run_verify
  [ "$(results | jq -r 'select(.check == "discovery") | .routes | join(" ")')" = "/ /blog/" ]
}

@test "verify.sh: an empty sitemap does not switch the crawl off" {
  e2e_setup
  printf '<urlset></urlset>' > "$FAKE_CURL_DIR/sitemap.xml"
  printf '<a href="/blog/">b</a>' > "$FAKE_CURL_DIR/ROOT"
  run_verify
  [[ "$output" == *"Discovered 2 routes from crawl"* ]]
}

@test "verify.sh: a link is found behind a '>' inside an attribute" {
  e2e_setup
  rm "$FAKE_CURL_DIR/sitemap.xml"
  printf '%s' '<a class="[&>svg]:w-4" x-on:click='\''() => go()'\'' href="/blog/">b</a>' > "$FAKE_CURL_DIR/ROOT"
  run_verify
  [[ "$output" == *"Discovered 2 routes from crawl"* ]]
}

@test "preview-up: a dead run's port lock is taken over by one run at a time" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d lock="$BATS_TEST_TMPDIR/verify-site-port-4321.lock"; d="$(site_project)"
  ln -s 999999999 "$lock"
  mkdir "$lock.reclaim"    # another run is in the middle of taking it over
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 3 ]
  rmdir "$lock.reclaim"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  [ ! -e "$lock.reclaim" ]
  bash "$SCR/preview-down.sh"
  [ ! -L "$lock" ]
}

@test "preview-down: a port lock that another run holds by now is left alone" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d lock="$BATS_TEST_TMPDIR/verify-site-port-4321.lock"; d="$(site_project)"
  bash -c "cd '$d' && bash '$SCR/preview-up.sh'" >/dev/null
  rm "$lock"; ln -s "$$" "$lock"
  bash "$SCR/preview-down.sh"
  [ "$(readlink "$lock")" = "$$" ]
}

@test "verify.sh: a git setting does not hide a file that is not committed" {
  e2e_setup
  git -C "$PROJ" config status.showUntrackedFiles no
  echo change > "$PROJ/page.txt"
  run_verify
  [ "$status" -eq 5 ]
}

@test "preview-up: a port another run holds is not shared" {
  fake_curl; fake_npm
  : > "$FAKE_CURL_DIR/ROOT"
  local d; d="$(site_project)"
  mkdir "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b"
  bash -c "cd '$d' && VERIFY_SITE_TMP='$BATS_TEST_TMPDIR/a' bash '$SCR/preview-up.sh'" >/dev/null
  run bash -c "cd '$d' && VERIFY_SITE_TMP='$BATS_TEST_TMPDIR/b' bash '$SCR/preview-up.sh'"
  [ "$status" -eq 3 ]
  [[ "$output" == *"another verify-site run"* ]]
  VERIFY_SITE_TMP="$BATS_TEST_TMPDIR/a" bash "$SCR/preview-down.sh"
  run bash -c "cd '$d' && VERIFY_SITE_TMP='$BATS_TEST_TMPDIR/b' bash '$SCR/preview-up.sh'"
  [ "$status" -eq 0 ]
  VERIFY_SITE_TMP="$BATS_TEST_TMPDIR/b" bash "$SCR/preview-down.sh"
}

@test "preview-up: an answer after our server is gone is not our preview" {
  _fakebin_dir
  printf '#!/usr/bin/env bash\nsleep 1\n' > "$FAKEBIN/curl"; chmod +x "$FAKEBIN/curl"
  local d; d="$(site_project)"
  printf '{"preview":{"build":"true","start":"true","url":"http://127.0.0.1:5998"}}\n' > "$d/.verify-site.json"
  run bash -c "cd '$d' && bash '$SCR/preview-up.sh'"
  [ "$status" -eq 3 ]
  [[ "$output" != *"Preview up"* ]]
}

@test "a11y: a page that cannot be checked fails alone, and an error page is not clean" {
  local root; root="$(space_skills_root)"
  local mods="$root/verify-site/node_modules"
  mkdir -p "$mods/playwright" "$mods/@axe-core/playwright/dist"
  cat > "$mods/playwright/index.mjs" <<'JS'
export const chromium = { launch: async () => ({ close: async () => {}, newContext: async () => ({ newPage: async () => {
  const page = { url: '', setViewportSize: async () => {}, evaluate: async () => { if (page.url.endsWith('/b/')) throw new Error('boom'); return 0; },
    goto: async (u) => { page.url = u; const bad = u.endsWith('/gone/'); return { ok: () => !bad, status: () => (bad ? 404 : 200) }; } };
  return page;
} }) }) };
JS
  cat > "$mods/@axe-core/playwright/dist/index.js" <<'JS'
module.exports = { default: class { constructor({ page }) { this.page = page; } withTags() { return this; }
  async analyze() { if (this.page.url.endsWith('/b/')) throw new Error('boom'); return { violations: [] }; } } };
JS
  env_file http://127.0.0.1:4321
  local c
  for c in a11y responsive; do
    run bash -c "printf '%s\n' / /b/ /gone/ /c/ | WIDTHS=375 bash '$root/verify-site/scripts/check-$c.sh'"
    [ "$status" -eq 1 ]
    [ "$(printf '%s\n' "$output" | jq -rs 'map(.status) | join(",")')" = "pass,fail,fail,pass" ] || { echo "$c: $output"; false; }
  done
}

# ---- contract --------------------------------------------------------------

@test "no verify-site script posts, pushes or calls gh/git directly outside verify.sh" {
  run grep -nE '(^|[;&|(]) *(gh|git|ssh) |git push|slack' <(cat "$SCR"/check-*.sh "$SCR"/match-testplan.sh "$SCR"/report.sh "$SCR"/preview-*.sh | grep -vE '^[[:space:]]*#')
  [ "$status" -eq 1 ]
}

@test "scripts keep scratch files under VERIFY_SITE_TMP: no bare /tmp in code lines" {
  run grep -nE '(^|[^{}_A-Za-z"])/tmp/' <(cat "$SCR"/*.sh | grep -vE '^[[:space:]]*#')
  [ "$status" -eq 1 ]
}

@test "SKILL.md names only scripts that exist, and does not name check-links.sh" {
  local s
  for s in $(grep -oE '[a-z0-9-]+\.sh' "$REPO_ROOT/site/verbs/verify.md" | sort -u); do
    [ -f "$SCR/$s" ] || [ -f "$REPO_ROOT/_gh/$s" ] || { echo "SKILL.md names missing script: $s" >&2; return 1; }
  done
  if grep -q 'check-links' "$REPO_ROOT/site/verbs/verify.md"; then return 1; fi
}
