#!/usr/bin/env bash
# single-skill-rules.sh [--repo-root DIR] [--limit N] [--json-count]
#
# Report-only audit (T20261211-215788): list imperative rules that live in
# exactly one SKILL.md yet bind other workflows. dev/guidelines.md says a rule
# that binds more than one skill lives in the conventions layer (guidelines,
# lifecycle.md) with skills linking to it; a rule found in only one SKILL.md
# is a gap. Used by /retro Phase 4g.
#
# A line is a CANDIDATE when, outside code fences and frontmatter, it
#   1. is imperative (never, always, must, do not, hard rule),
#   2. binds others: names two or more other skills (`/name` or
#      `name/SKILL.md`) or uses a scope phrase (every|all|any|other|each +
#      skill, session, workflow, repo, consumer, clone, task),
#   3. does not already link to the conventions layer, and
#   4. has no near-duplicate (>= 50% of its significant words, at least 5) on
#      any line of another SKILL.md or of a conventions doc.
# Output: one `<skill>/SKILL.md:<line>\t<text>` row per candidate, then a
# `candidates: N` summary on stderr. Heuristic: a hit is a question for the
# owner, never an auto-fix. Always exits 0 (2 on bad usage): findings do not
# fail CI.
set -euo pipefail

function single-skill-rules() {
  local repo="." limit=40
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo-root) repo="${2:?--repo-root needs a dir}"; shift 2 ;;
      --limit) limit="${2:?--limit needs a number}"; shift 2 ;;
      -h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//; /^set -/d'; return 0 ;;
      *) echo "single-skill-rules.sh: unknown argument '$1'" >&2; return 2 ;;
    esac
  done
  [ -d "$repo" ] || { echo "single-skill-rules.sh: no such dir '$repo'" >&2; return 2; }

  local skills=() docs=() f d
  for f in "$repo"/*/SKILL.md; do [ -f "$f" ] && skills+=("$f"); done
  for d in dev/guidelines.md lifecycle.md engineering-standards.md gotchas.md; do
    [ -f "$repo/$d" ] && docs+=("$repo/$d")
  done
  [ "${#skills[@]}" -gt 0 ] || { echo "candidates: 0" >&2; return 0; }

  awk -v repo="$repo" -v limit="$limit" -v ndocs="${#docs[@]}" '
    function sig(s,   n, i, w, t, out) {
      s = tolower(s); gsub(/[^a-z0-9 ]/, " ", s); n = split(s, t, /[ ]+/); out = ""
      for (i = 1; i <= n; i++) {
        w = t[i]
        if (length(w) >= 5 && !(w in stop) && !index(out, " " w " ")) out = out " " w " "
      }
      return out
    }
    BEGIN {
      split("never always should would could their there where which these those other about after before again being while without within every shall must", sw, " ")
      for (i in sw) stop[sw[i]] = 1
    }
    FNR == 1 { infm = 0; fence = 0; if ($0 == "---") infm = 1; kind = (FILENAME ~ /\/SKILL\.md$/) ? "S" : "D"
      name = FILENAME; sub(/\/SKILL\.md$/, "", name); sub(/.*\//, "", name)
      if (kind == "S") skillname[name] = 1; next_ok = 1; nf++; file[nf] = FILENAME; fkind[nf] = kind; fname[nf] = name; next }
    infm { if ($0 == "---") infm = 0; next }
    /^[ \t]*(```|~~~)/ { fence = !fence; next }
    fence { next }
    { n++; L[n] = $0; LF[n] = nf; LN[n] = FNR; LS[n] = sig($0) }
    END {
      for (i = 1; i <= n; i++) {
        t = tolower(L[i])
        if (fkind[LF[i]] != "S") continue
        if (t !~ /(^|[^a-z])(never|always|must|do not|hard rule)([^a-z]|$)/) continue
        binds = 0; named = 0
        for (s in skillname) if (s != fname[LF[i]] && (index(t, "/" s "`") || index(t, "/" s " ") || index(t, s "/skill.md"))) named++
        if (named >= 2) binds = 1
        if (t ~ /(every|all|any|other|each) (skill|session|workflow|repo|consumer|clone|task)/) binds = 1
        if (!binds) continue
        if (t ~ /(guidelines\.md|lifecycle\.md|engineering-standards|gotchas\.md|conventions layer)/) continue
        m = split(LS[i], mine, " "); if (m < 5) continue
        dup = 0
        for (j = 1; j <= n && !dup; j++) {
          if (j == i || LF[j] == LF[i]) continue
          if (LS[j] == "") continue
          c = 0; for (k = 1; k <= m; k++) if (index(LS[j], " " mine[k] " ")) c++
          if (c >= 5 && c * 2 >= m) dup = 1
        }
        if (dup) continue
        cnt++
        txt = L[i]; gsub(/^[ \t]+/, "", txt); if (length(txt) > 160) txt = substr(txt, 1, 157) "..."
        f = file[LF[i]]; sub("^" repo "/", "", f)
        if (cnt <= limit) printf "%s:%d\t%s\n", f, LN[i], txt
      }
      printf "candidates: %d%s\n", cnt, (cnt > limit ? " (first " limit " shown; --limit N for more)" : "") > "/dev/stderr"
    }' "${skills[@]}" ${docs[@]+"${docs[@]}"}
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  single-skill-rules "$@"
fi
