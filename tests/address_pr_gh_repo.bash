#!/usr/bin/env bash
# A fake `gh` that serves one repo from a fixtures directory, for the address-pr
# trusted-author, keep-branch and claim takeover tests. Offline: nothing here can
# reach GitHub. `load address_pr_gh_repo` after `load test_helper`.
#
# fake_repo_gh  installs `gh` on PATH, exports GH_SH (a wrapper around it), RFX
# (the fixtures dir) and RGH_LOG (one line per call, the argv space-joined).
#   $RFX/repo.json            `repo view`
#   $RFX/user                 `api user` login
#   $RFX/pr.json              `pr view`
#   $RFX/files.json           `api repos/acme/repo/pulls/<n>/files`
#   $RFX/compare.json         `api repos/acme/repo/compare/<base>...<head>` (default: a merge base whose files are those of `main`)
#   $RFX/commits.json         `api repos/acme/repo/commits`
#   $RFX/trees/<sha>.json     `api repos/acme/repo/git/trees/<sha>`
#   $RFX/comments.json        `api repos/{owner}/{repo}/issues/<n>/comments`
#   $RFX/prs.json             `pr list`
#   $RFX/runs.json            `run list`
#   $RFX/branches/<name>.json `api repos/acme/repo/branches/<name>` (`/` written %2F)
#   $RFX/contents/<ref>/<path> `api repos/acme/repo/contents/<path>?ref=<ref>`
#                              (a directory answers with its listing)
# A missing fixture fails like a 404. RGH_FAIL (extended regex on the argv) forces
# a failure. --jq is applied with the real jq, like gh does.
fake_repo_gh() {
  export RFX="$BATS_TEST_TMPDIR/rfx" RGH_LOG="$BATS_TEST_TMPDIR/rgh.log"
  mkdir -p "$RFX/branches" "$RFX/contents/main"
  : > "$RGH_LOG"
  _fakebin_dir
  cat > "$FAKEBIN/gh" <<'SHIM'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$RGH_LOG"
if [ -n "${RGH_FAIL:-}" ] && printf '%s' "$*" | grep -Eq -- "$RGH_FAIL"; then
  echo "fake gh: forced failure: $*" >&2; exit 1
fi
jqf=""; args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --jq) jqf="$2"; shift 2 ;;
    -H|--repo) shift 2 ;;
    --paginate) shift ;;
    *) args+=("$1"); shift ;;
  esac
done
out() { # <file>
  [ -f "$1" ] || { echo "fake gh: 404: ${args[*]}" >&2; exit 1; }
  if [ -n "$jqf" ]; then jq -r "$jqf" "$1"; else cat "$1"; fi
}
case "${args[0]} ${args[1]:-}" in
  "repo view") out "$RFX/repo.json" ;;
  "pr view") out "$RFX/pr.json" ;;
  "pr list") out "$RFX/prs.json" ;;
  "pr merge") exit "${RGH_MERGE_RC:-0}" ;;
  "run list") out "$RFX/runs.json" ;;
  "api user")
    [ -f "$RFX/user" ] || exit 1
    if [ -n "$jqf" ]; then cat "$RFX/user"; else printf '{"login":"%s"}\n' "$(cat "$RFX/user")"; fi ;;
  api\ *)
    path="${args[1]#/}"
    case "$path" in
      repos/acme/repo/pulls/*/files*) out "$RFX/files.json" ;;
      repos/acme/repo/git/trees/*) out "$RFX/trees/${path##*/}.json" ;;
      "repos/{owner}/{repo}/issues/"*/comments*) out "$RFX/comments.json" ;;
      repos/acme/repo/compare/*) [ -f "$RFX/compare.json" ] && out "$RFX/compare.json" || { [ -n "$jqf" ] && echo 4444444444444444444444444444444444444444 || echo '{"merge_base_commit":{"sha":"4444444444444444444444444444444444444444"}}'; } ;;
      repos/acme/repo/commits\?*) out "$RFX/commits.json" ;;
      repos/acme/repo/branches/*) out "$RFX/branches/${path##*/branches/}.json" ;;
      repos/acme/repo/contents/*)
        rest="${path#repos/acme/repo/contents/}"
        ref="${rest##*\?ref=}"; [ "$ref" = 4444444444444444444444444444444444444444 ] && ref=main; file="$RFX/contents/$ref/${rest%%\?*}"
        if [ -d "$file" ]; then
          listing="$(ls "$file" | jq -R '{name: .}' | jq -s .)"
          if [ -n "$jqf" ]; then jq -r "$jqf" <<<"$listing"; else printf '%s\n' "$listing"; fi
        else
          out "$file"
        fi ;;
      *) echo "fake gh: unmapped api path: $path" >&2; exit 97 ;;
    esac ;;
  *) echo "fake gh: unmapped: ${args[*]}" >&2; exit 97 ;;
esac
SHIM
  chmod +x "$FAKEBIN/gh"
  printf '#!/usr/bin/env bash\nexec gh "$@"\n' > "$BATS_TEST_TMPDIR/gh-sh.sh"
  export GH_SH="$BATS_TEST_TMPDIR/gh-sh.sh"
  touch "$BATS_TEST_TMPDIR/gh-sh.sh"; chmod +x "$BATS_TEST_TMPDIR/gh-sh.sh"
  echo '{"nameWithOwner":"acme/repo","defaultBranchRef":{"name":"main"},"deleteBranchOnMerge":false}' > "$RFX/repo.json"
  echo 'me' > "$RFX/user"
}

# trusted_list <line>...  writes the default branch's trusted-author list
trusted_list() {
  mkdir -p "$RFX/contents/main/dev"
  printf '%s\n' "$@" > "$RFX/contents/main/dev/address-pr-trusted-authors.txt"
}
