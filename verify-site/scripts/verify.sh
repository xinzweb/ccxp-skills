#!/usr/bin/env bash
#
# verify.sh — orchestrator for the verify-site skill.
#
# Usage: verify.sh <pr-number>   from the site's directory, checked out at the PR's head
#
# What could not be read, run or looked at is never a pass: the run refuses, or records a failure.
# It reads .verify-site.json, builds and serves the site, discovers the routes, runs the checks,
# ticks the test-plan items they prove and prints a report.
#
# Each run has its own folder (printed), under VERIFY_SITE_TMP or TMPDIR, with the results, the
# report and the preview log.
#
# Exit: 0 every check ran to its end (some may have failed: see the report) | 1 a check did not run
# to its end | 2 usage, repo or settings | 5 the checkout or the PR is not at the head | 6 the routes
# cannot be read | other: preview-up.sh's or a tool's own.
set -euo pipefail
VS_TMP="${VERIFY_SITE_TMP:-${TMPDIR:-/tmp}}"

PR="${1:?Usage: $0 <pr-number>}"
if ! [[ "$PR" =~ ^[0-9]+$ ]]; then
  echo "Error: PR number must be numeric, got: $PR" >&2
  exit 1
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || true)"
if [ -z "$REPO" ]; then
  echo "Error: could not determine repo from cwd." >&2
  exit 2
fi
echo "Repo: $REPO"
echo "PR:   #$PR"

refuse() { echo "verify-site: $2: nothing ticked." >&2; exit "$1"; }

# ── settings: every key of .verify-site.json is known and of its type, or the run stops ──
SETTINGS=.verify-site.json
check-settings() {
  [ -f "$SETTINGS" ] || return 0
  local wrong
  jq -e 'type == "object"' "$SETTINGS" >/dev/null 2>&1 || refuse 2 "$SETTINGS is not a JSON object"
  wrong="$(jq -r '
    def unknown(names): if type == "object" then keys[] | select(IN(names[]) or startswith("_") or startswith("$") | not) else empty end;
    def is(f): . == null or f;
    def whole: type == "number" and . == floor and . >= 0;
    def paths: type == "array" and length > 0 and all(.[]; type == "string" and startswith("/"));
    (unknown(["preview","routes","lighthouse","a11y","responsive"]) | "unknown setting " + .),
    (.preview // {} | unknown(["build","start","url","ready_path"]) | "unknown setting preview." + .),
    (.lighthouse // {} | unknown(["enabled","thresholds","sample_routes"]) | "unknown setting lighthouse." + .),
    (.lighthouse.thresholds // {} | unknown(["performance","accessibility","best-practices","seo"]) | "unknown setting lighthouse.thresholds." + .),
    (.a11y // {} | unknown(["enabled"]) | "unknown setting a11y." + .),
    (.responsive // {} | unknown(["enabled","widths"]) | "unknown setting responsive." + .),
    (if (.routes | is(paths)) then empty else "routes must be a list of paths" end),
    (if (.lighthouse.sample_routes | is(paths)) then empty else "lighthouse.sample_routes must be a list of paths" end),
    (if ([.lighthouse.enabled, .a11y.enabled, .responsive.enabled] | all(is(type == "boolean"))) then empty else "enabled must be true or false" end),
    (if ([.lighthouse.thresholds // {} | .[]] | all(whole)) then empty else "a threshold must be a whole number" end),
    (if (.responsive.widths | is(type == "array" and length > 0 and all(.[]; whole and . > 0))) then empty else "responsive.widths must be a list of pixel widths" end),
    (if (.preview.ready_path | is(type == "string" and startswith("/"))) then empty else "preview.ready_path must be a path" end)
  ' "$SETTINGS")" || refuse 2 "cannot read $SETTINGS"
  [ -z "$wrong" ] || refuse 2 "$SETTINGS: $(tr '\n' ';' <<<"$wrong")"
}
cfg() { [ ! -f "$SETTINGS" ] || jq -r "$1" "$SETTINGS"; }
turned-off() { [ "$(cfg ".$1.enabled == false")" = true ]; }
check-settings

# ── the checkout is the PR's head, with nothing on top ──
pr-head() { gh pr view "$PR" --repo "$REPO" --json headRefOid --jq .headRefOid; }
SHA="$(pr-head)" && [[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || refuse 5 "cannot read the head of PR #$PR"
HERE_SHA="$(git rev-parse HEAD)" || refuse 5 "not a git checkout"
[ "$HERE_SHA" = "$SHA" ] || refuse 5 "this checkout ($HERE_SHA) is not at the head of PR #$PR ($SHA); run gh pr checkout $PR in a clean worktree"
DIRTY="$(git status --porcelain --untracked-files=normal)" || refuse 5 "cannot read the state of the checkout"
[ -z "$DIRTY" ] || refuse 5 "the checkout holds what PR #$PR does not: $(head -n 5 <<<"$DIRTY" | tr '\n' ';') use a clean worktree"

# ── this run's own folder ──
RUN="$(mktemp -d "${VS_TMP%/}/site-verify.XXXXXX")"
export VERIFY_SITE_TMP="$RUN"
VS_TMP="$RUN"
echo "Commit: $SHA"
echo "Run folder: $RUN"

cleanup() {
  bash "$HERE/preview-down.sh" || true
}
trap cleanup EXIT

RESULTS="$RUN/verify-site-results.ndjson"
ROUTES_FILE="$RUN/verify-site-routes.txt"
: > "$RESULTS"
INCOMPLETE=()
record() { # <check> <status> <detail>
  jq -cn --arg c "$1" --arg s "$2" --arg d "$3" '{check: $c, status: $s, detail: $d}' | tee -a "$RESULTS"
}

# 0. Ensure skill-local deps (playwright, lighthouse, axe) are installed once
bash "$HERE/ensure-deps.sh"

# 1. Build + start preview (does build step internally)
bash "$HERE/preview-up.sh"
# shellcheck disable=SC1091
source "$RUN/verify-site.env"
record build pass "built $SHA" >/dev/null

# 2. Discover routes: the sitemap and the routes of the settings; without either, the home page's links.
# Sitemap loc URLs use the production origin (site: config in the framework), not our preview
# origin: every loc is rewritten to its path.
extract-locs() { tr -d '\n' < "$1" | sed -E 's#<!\[CDATA\[##g; s#\]\]>##g' | sed 's#<loc>#\n<loc>#g' | grep -oE '<loc>[^<]+' | sed 's#<loc>##' || true; }
fetch() { curl -s -o "$2" -w '%{http_code}' "$URL$1" || true; } # <path> <file> -> HTTP code
no-routes() { refuse 6 "$1, so the routes are not known"; }

# locs <path> <file>: the addresses of a sitemap; an address it cannot read stops the run.
locs() {
  local all got
  all="$(extract-locs "$2" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | { grep -v '^$' || true; })"
  got="$(grep -c . <<<"$all" || true)"
  [ "$got" = "$(grep -o '<loc>' "$2" | grep -c . || true)" ] || no-routes "the sitemap $1 holds an address that cannot be read"
  [ -z "$all" ] || printf '%s\n' "$all"   # an empty sitemap adds no line, so the crawl still runs
}

# sitemap <path>: the sitemap there goes to $found. NO_SITEMAP=1 when there is none: a 404, or a page
# served in its place (a single-page app answers every path with its home page). It is called as a
# plain command, never in a condition, so that set -e stays on inside it.
sitemap() {
  local file="$RUN/sitemap.xml" code part path list
  NO_SITEMAP=0
  code="$(fetch "$1" "$file")"
  if [ "$code" = 404 ]; then NO_SITEMAP=1; return 0; fi
  [ "$code" = 200 ] || no-routes "$1 answered $code"
  if grep -q '<urlset' "$file"; then
    locs "$1" "$file" >> "$found"
  elif grep -q '<sitemapindex' "$file"; then
    list="$(locs "$1" "$file")" || exit $?   # a refusal in $( ) leaves only the subshell
    while IFS= read -r part; do
      [ -n "$part" ] || continue
      path="$(sed -E 's#^https?://[^/]+##' <<<"$part")"
      code="$(fetch "$path" "$RUN/sitemap-part.xml")"
      [ "$code" = 200 ] || no-routes "the sitemap part $path answered $code"
      grep -q '<urlset' "$RUN/sitemap-part.xml" || no-routes "the sitemap part $path is not a sitemap"
      locs "$path" "$RUN/sitemap-part.xml" >> "$found"
    done <<<"$list"
  elif grep -qiE '<!doctype html|<html' "$file"; then
    NO_SITEMAP=1
  else
    no-routes "$1 is not a sitemap"
  fi
}

# links <page>: the paths of its <a href> links that are pages of this site.
links() {
  # a quoted value may hold ">", so the tag does not end at the first one
  { tr '\n' ' ' < "$1" | grep -oE "<a[[:space:]]([^>\"']|\"[^\"]*\"|'[^']*')*>" || true; } \
    | { grep -oE "[[:space:]]href=[\"']/[^\"']*" || true; } \
    | sed -E "s/^[[:space:]]href=[\"']//; s/[?#].*$//" \
    | { grep -v '^//' || true; } \
    | { grep -viE '\.(css|js|mjs|json|xml|txt|pdf|png|jpe?g|gif|svg|webp|avif|ico|woff2?|webmanifest|mp4|zip)$' || true; }
}

discover-routes() {
  local found="$RUN/found.txt" code
  : > "$found"
  SOURCE=""
  sitemap /sitemap-index.xml
  [ "$NO_SITEMAP" = 0 ] || sitemap /sitemap.xml
  [ ! -s "$found" ] || SOURCE=sitemap
  if [ -n "$(cfg '.routes // empty')" ]; then
    cfg '.routes[]' >> "$found"
    SOURCE="${SOURCE:-the settings}"
  fi
  if [ -z "$SOURCE" ]; then
    SOURCE=crawl
    code="$(fetch / "$RUN/home.html")"
    [ "$code" = 200 ] || no-routes "there is no sitemap or route list and / answered $code"
    links "$RUN/home.html" >> "$found"
  fi
  { sed -E 's#^https?://[^/]+##' "$found"; echo /; } | { grep -v '^$' || true; } | sed -E 's#^([^/])#/\1#' | sort -u > "$ROUTES_FILE"
}
discover-routes
ROUTE_COUNT=$(wc -l < "$ROUTES_FILE" | tr -d ' ')
echo "Discovered $ROUTE_COUNT routes from $SOURCE."
jq -cRn --arg s "$SOURCE" '{check: "discovery", source: $s, routes: [inputs]}' < "$ROUTES_FILE" >> "$RESULTS"

# run-check <family> <script> <routes file> <records due per route>: a route with fewer pass or fail
# records than that was not checked (the check stopped or could not run), and is recorded as failed.
run-check() {
  local fam="$1" script="$2" list="$3" due="$4" out="$RUN/$1.ndjson" rc=0 missing route whole=1
  bash "$HERE/$script" < "$list" > "$out" || rc=$?
  cat "$out"
  jq -Rc 'fromjson? | objects' "$out" >> "$RESULTS"
  jq -e . "$out" >/dev/null 2>&1 || [ ! -s "$out" ] || whole=0
  missing="$(jq -Rrn --arg f "$fam" --argjson due "$due" --rawfile list "$list" '
      [inputs | fromjson? | objects | select(.check == $f and (.status == "pass" or .status == "fail"))] as $done
      | $list | split("\n")[] | select(. != "") | . as $route
      | select([$done[] | select(.route == $route) | .width // 0] | unique | length < $due)' "$out")" \
    || missing="$(cat "$list")"
  # exit 1 with no failure to show for it is a crash, as is any other exit but 0
  if [ "$rc" -gt 1 ] || { [ "$rc" = 1 ] && ! grep -q '"status":"fail"' "$out"; }; then whole=0; fi
  [ "$whole" = 1 ] && [ -z "$missing" ] && return 0
  INCOMPLETE+=("$fam")
  if [ -z "$missing" ]; then record "$fam" fail "not checked: the check did not end cleanly (exit $rc)"; return 0; fi
  while IFS= read -r route; do
    jq -cn --arg c "$fam" --arg r "$route" \
      '{check: $c, route: $r, status: "fail", detail: "not checked: the check stopped before its end"}' | tee -a "$RESULTS"
  done <<<"$missing"
}

# 3. Routes check (all)
echo ""
echo "== routes =="
run-check routes check-routes.sh "$ROUTES_FILE" 1

# 4. Lighthouse (lighthouse.sample_routes, else up to 3: /, the blog index, one product page)
echo ""
echo "== lighthouse (sample) =="
if turned-off lighthouse; then
  record lighthouse skip "turned off in $SETTINGS"
else
  for pair in performance:PERF accessibility:A11Y best-practices:BP seo:SEO; do
    value="$(cfg ".lighthouse.thresholds[\"${pair%:*}\"] // empty")"
    [ -z "$value" ] || export "THRESHOLD_${pair#*:}=$value"
  done
  SAMPLE="$RUN/sample.txt"
  if [ -n "$(cfg '.lighthouse.sample_routes // empty')" ]; then
    cfg '.lighthouse.sample_routes[]' | sort -u > "$SAMPLE"
  else
    {
      grep -E '^/$' "$ROUTES_FILE" || true
      grep -E '^/blog/$|^/blog$' "$ROUTES_FILE" | head -1 || true
      grep -E '^/product/[^/]+/$|^/product/[^/]+$' "$ROUTES_FILE" | head -1 || true
    } | sort -u > "$SAMPLE"
  fi
  run-check lighthouse check-lighthouse.sh "$SAMPLE" 1
fi

# 5. Responsive (all routes)
echo ""
echo "== responsive =="
if turned-off responsive; then
  record responsive skip "turned off in $SETTINGS"
else
  widths="$(cfg '.responsive.widths // empty | join(",")')"
  export WIDTHS="${widths:-${WIDTHS:-375,768,1280}}"
  run-check responsive check-responsive.sh "$ROUTES_FILE" "$(tr ',' '\n' <<<"$WIDTHS" | sort -u | grep -c .)"
fi

# 6. A11y (all routes)
echo ""
echo "== a11y =="
if turned-off a11y; then
  record a11y skip "turned off in $SETTINGS"
else
  run-check a11y check-a11y.sh "$ROUTES_FILE" 1
fi

# 7. Match + auto-tick, only while the checkout and the PR still are what was checked
echo ""
echo "== matching test plan =="
NOW_SHA="$(pr-head)" || NOW_SHA=""
[ "$NOW_SHA" = "$SHA" ] && [ "$(git rev-parse HEAD)" = "$SHA" ] \
  || refuse 5 "the head of PR #$PR or of this checkout moved during the run"
# the description as it is now: it may have gained lines while the checks ran
BODY_FILE="$RUN/body.md"
UPDATED_BODY="$RUN/body-updated.md"
gh pr view "$PR" --repo "$REPO" --json body --jq '.body' > "$BODY_FILE"
TICKED=$(bash "$HERE/match-testplan.sh" "$BODY_FILE" "$RESULTS" "$UPDATED_BODY")
echo "Ticked $TICKED item(s)."

if [ "$TICKED" -gt 0 ]; then
  gh pr edit "$PR" --repo "$REPO" --body-file "$UPDATED_BODY" >/dev/null
  echo "PR body updated."
fi

# 8. Summary report
{
  bash "$HERE/report.sh" "$RESULTS" "$BODY_FILE" "$UPDATED_BODY" "$TICKED"
  printf 'Commit checked: %s\n' "$SHA"
  [ "${#INCOMPLETE[@]}" -eq 0 ] || printf '\nNOT A PASS: %s did not run to the end.\n' "${INCOMPLETE[*]}"
} > "$RUN/verify-site-report.md"
cat "$RUN/verify-site-report.md"
[ "${#INCOMPLETE[@]}" -eq 0 ] || exit 1
