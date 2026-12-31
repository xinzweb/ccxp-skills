#!/usr/bin/env bash
# artifact_evidence.sh — artifact-evidence helper for `/support run`
# (T20261211-136729; design: dev/docs/customer-support-run-design.md "Home and
# files"). Read-only by default: it verifies and resolves, it never uploads,
# posts, or labels. The one registry-mutating command (`cp`) prints the
# command (dry run) unless CS_EVIDENCE_EXECUTE=1.
#
# Usage:
#   artifact_evidence.sh verify-urls            URLs on stdin, one per line; HTTP-verify each
#                                               (200/301/302 pass). Exit 1 if any fails or none given.
#   artifact_evidence.sh check-repo <owner/repo>  exit 0 only if the repo is in CS_CUSTOMER_REPOS
#                                               (comma/newline list, never committed); else 1 (refuse)
#   artifact_evidence.sh bare-repo <repo>       print the bare repo name (strip any owner/)
#   artifact_evidence.sh cp <src> <dest-repo>   `cloudsmith cp <src> <dest-repo>`; dest must be a
#                                               bare repo name (exit 1 otherwise). Dry run unless
#                                               CS_EVIDENCE_EXECUTE=1.
#   artifact_evidence.sh platform-check <artifact-file> <issue-platform>
#                                               exit 0 match, 1 mismatch, 3 cannot determine
#   artifact_evidence.sh resolve <hub-clone-dir> <repo> <dest-slug>
#                                               fallback when the package has no SBOM: wrap the hub's
#                                               scripts/release/partner-download-url.sh <repo> <dest-slug>
#                                               (e.g. synx/synxdb), print the URL
#
# Token rule (same as links.sh): ENTITLEMENT_TOKEN comes from the environment
# only (bridged to SYNX_PARTNER_TOKEN for the wrapped script); any --token*
# argument is refused; URLs reach curl via `-K -` on stdin, never argv; output
# masks long path segments. partner-download-url.sh lives in the hub repo
# (synxdb-build-pipeline), not here: its call form `partner-download-url.sh
# <repo> <dest-slug>` (token from SYNX_PARTNER_TOKEN) was verified read-only
# against the hub's script header (T20261211-272094; an earlier assumed form
# `<artifact-file> <label>` was wrong) and tests mock it.
# Exit: 0 ok, 1 failed check, 2 usage, 3 undetermined, 4 missing credential.
set -euo pipefail

# ce-reject-token-arg <args...> — refuse any --token* flag.
ce-reject-token-arg() {
  local arg
  for arg in "$@"; do
    if [[ "$arg" == --token* ]]; then
      echo "error: the token is never a CLI argument — export ENTITLEMENT_TOKEN" >&2
      return 1
    fi
  done
}

# ce-mask <url> — the URL safe to print: no user, no query, and *** for any token-like path
# segment of 16+ characters (a Cloudsmith entitlement token has 16; a file name has a dot).
ce-mask() {
  printf '%s\n' "$1" | sed -E -e 's#://[^/?\#]*@#://***@#' -e 's#[?\#].*#?***#' \
    -e ':a' -e 's#/[A-Za-z0-9_=-]{16,}(/|[?]|$)#/***\1#' -e 'ta'
}

# ce-http-code <url> — prints the HTTP status of a HEAD request; URL via stdin config.
ce-http-code() {
  local url="$1"
  printf 'url = "%s"\n' "$url" | curl -sS -I -o /dev/null -w '%{http_code}' --max-time 30 -K - 2>/dev/null || true
}

ce-verify-urls() {
  local url code n=0 bad=0
  while IFS= read -r url; do
    [[ -z "${url//[[:space:]]/}" ]] && continue
    n=$((n + 1))
    if [[ ! "$url" =~ ^https:// ]]; then
      echo "FAIL (not https) $(ce-mask "$url")"
      bad=$((bad + 1))
      continue
    fi
    code="$(ce-http-code "$url")"
    case "$code" in
      200|301|302) echo "OK ${code} $(ce-mask "$url")" ;;
      *) echo "FAIL ${code:-none} $(ce-mask "$url")"; bad=$((bad + 1)) ;;
    esac
  done
  if [[ "$n" -eq 0 ]]; then
    echo "error: no URLs to verify" >&2
    return 1
  fi
  [[ "$bad" -eq 0 ]]
}

ce-check-repo() {
  local repo="${1:?owner/repo required}" allowed item
  allowed="${CS_CUSTOMER_REPOS:-}"
  if [[ -z "$allowed" ]]; then
    echo "error: CS_CUSTOMER_REPOS is not set — cannot tell which repo is customer-visible; refusing" >&2
    return 1
  fi
  while IFS= read -r item; do
    item="${item//[[:space:]]/}"
    [[ -n "$item" && "$item" == "$repo" ]] && return 0
  done < <(printf '%s\n' "$allowed" | tr ',' '\n')
  echo "error: ${repo} is not a customer-visible repo — refusing" >&2
  return 1
}

ce-bare-repo() {
  local repo="${1:?repo required}"
  printf '%s\n' "${repo##*/}"
}

ce-cp() {
  local src="${1:?source required}" dest="${2:?dest repo required}"
  if [[ "$src" == -* || "$dest" == -* ]]; then
    echo "error: cloudsmith cp arguments must not start with '-'" >&2
    return 1
  fi
  if [[ "$dest" == */* ]]; then
    echo "error: cloudsmith cp needs the bare repo name, not owner/repo (use: $(ce-bare-repo "$dest"))" >&2
    return 1
  fi
  if [[ "${CS_EVIDENCE_EXECUTE:-0}" != "1" ]]; then
    echo "DRY-RUN: cloudsmith cp ${src} ${dest}"
    return 0
  fi
  cloudsmith cp "$src" "$dest"
}

# ce-platform <text> — normalise to el<N>, ubuntu<N.NN>, debian<N>; empty if unknown.
ce-platform() {
  local t
  local re_el='(^|[^a-z])(el|rhel|centos|rocky|alma|almalinux)[-_. ]?([0-9]+)'
  local re_ub='ubuntu[-_. ]?([0-9]{2})[.]?([0-9]{2})'
  local re_deb='(debian|deb)[-_. ]?([0-9]+)'
  t="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  if [[ "$t" =~ $re_el ]]; then
    echo "el${BASH_REMATCH[3]}"
  elif [[ "$t" =~ $re_ub ]]; then
    echo "ubuntu${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
  elif [[ "$t" =~ $re_deb ]]; then
    echo "debian${BASH_REMATCH[2]}"
  fi
}

ce-platform-check() {
  local file="${1:?artifact file required}" want="${2:?issue platform required}" have need
  have="$(ce-platform "$file")"
  need="$(ce-platform "$want")"
  if [[ -z "$have" || -z "$need" ]]; then
    echo "UNKNOWN: artifact platform '${have:-?}' vs issue platform '${need:-?}'" >&2
    return 3
  fi
  if [[ "$have" != "$need" ]]; then
    echo "MISMATCH: artifact is ${have}, issue asks for ${need}" >&2
    return 1
  fi
  echo "MATCH ${have}"
}

ce-resolve() {
  local clone="${1:?hub clone dir required}" repo="${2:?repo required (e.g. synx/synxdb)}" slug="${3:?dest slug required}"
  local script="${clone}/scripts/release/partner-download-url.sh"
  if [[ ! -f "$script" ]]; then
    echo "error: ${script} not found — is ${clone} a synxdb-build-pipeline checkout?" >&2
    return 1
  fi
  if [[ -z "${ENTITLEMENT_TOKEN:-}" ]]; then
    echo "error: ENTITLEMENT_TOKEN is not set (missing credential; never prompt for it)" >&2
    return 4
  fi
  SYNX_PARTNER_TOKEN="$ENTITLEMENT_TOKEN" bash "$script" "$repo" "$slug"
}

ce-main() {
  ce-reject-token-arg "$@"
  local cmd="${1:-}"
  [[ $# -gt 0 ]] && shift
  case "$cmd" in
    verify-urls)    ce-verify-urls ;;
    check-repo)     ce-check-repo "$@" ;;
    bare-repo)      ce-bare-repo "$@" ;;
    cp)             ce-cp "$@" ;;
    platform-check) ce-platform-check "$@" ;;
    resolve)        ce-resolve "$@" ;;
    *) echo "usage: artifact_evidence.sh verify-urls|check-repo|bare-repo|cp|platform-check|resolve ..." >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ce-main "$@"
fi
