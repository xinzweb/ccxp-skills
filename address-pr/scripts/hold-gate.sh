#!/usr/bin/env bash
# hold-gate.sh <pr-number> — refuse a PR that is on hold (T20261225-386541, owner rule d268:
# never merge a draft, nor a PR whose text says hold or not for merge).
#
# A PR is held when ANY of:
#   - it is a draft;
#   - it carries the label `hold` (case-insensitive, whole name);
#   - its title or body has an explicit hold statement: a LINE that STARTS with
#     "Not for merge", "Do not merge", "Don't merge" or "Hold" (see below), after the
#     markdown dressing a line may carry (list marker, heading #, bold/italic, [ or ( ).
#     Ignored, so that prose about the feature never trips it: fenced code blocks,
#     inline code, `>` quoted lines, HTML comments. "on hold" in passing, "Hold on, ..."
#     and "Do not merge conflicts by hand" are not statements.
#       not-for-merge(ing) / do-not-merge / don't-merge: followed by end of line, punctuation
#         (: . , ; ! - – — … ( ] )), or until|before|pending|yet|now|this|it|them|without|into|to|if|after|while|unless|because|for
#       hold: followed by end of line, : . ! – — … ( ] ), a spaced -, or until|off|pending
#     ("hold-gate.sh" and "Hold-out set" at a line start are file or word names, not statements)
#
# There is no bypass: the owner lifts a hold by removing the label, marking the PR ready,
# or deleting the line. merge.sh and auto-pick.sh call this script; nothing skips it.
#
# Exit: 0 no hold | 31 held (reason on stderr) | 32 the PR cannot be read (fail closed) | 2 usage.
# Env (tests): GH_SH overrides gh.
set -uo pipefail
GH_SH="${GH_SH:-gh}"

# hold-gate-text: stdin markdown -> the lowercased lines that can carry a statement.
function hold-gate-text() {
  # a non-breaking space reads as a space (done here: only gawk takes the octal escape in a regex)
  LC_ALL=C sed "s/$(printf '\302\240')/ /g" | awk '
    { sub(/\r$/, "") }
    incom { i = index($0, "-->"); if (i == 0) next; $0 = substr($0, i + 3); incom = 0 }
    match($0, /^[[:space:]]*(```+|~~~+)/) {
      m = substr($0, RSTART, RLENGTH); gsub(/[[:space:]]/, "", m)
      c = substr(m, 1, 1); n = length(m)
      if (infence) { if (c == fc && n >= fn) infence = 0; next }
      # a backtick fence has no backtick in its info string: ```x``` is inline code
      if (!(c == "`" && index(substr($0, RSTART + RLENGTH), "`") > 0)) { infence = 1; fc = c; fn = n; next }
    }
    infence { next }
    {
      while ((i = index($0, "<!--")) > 0) {
        j = index(substr($0, i + 4), "-->")
        if (j == 0) { $0 = substr($0, 1, i - 1); incom = 1; break }
        $0 = substr($0, 1, i - 1) substr($0, i + 4 + j + 2)
      }
    }
    /^[[:space:]]*>/ { next }
    { gsub(/`[^`]*`/, ""); gsub(/[ \t]+/, " "); print tolower($0) }
  '
}

# hold-gate-statement: stdin text -> prints the first hold statement line, exit 0 if any.
function hold-gate-statement() {
  local line rest
  local tail='([^[:alnum:]_]|$)'
  local punct='[]):.,;!–—(…]|-'
  local nfm="^(not for merg(e|ing)|do not merge|don.{1,3}t merge)(\\*|_)*([[:space:]]*\$|[[:space:]]*(${punct})|[[:space:]]+(until|before|pending|yet|now|this|it|them|without|into|to|if|after|while|unless|because|for)${tail})"
  local hold="^hold(\\*|_)*([[:space:]]*\$|[[:space:]]*[]):.!–—(…]|[[:space:]]+-|[[:space:]]+(until|off|pending)${tail})"
  while IFS= read -r line; do
    rest="$line"
    # strip markdown dressing: list markers, heading #, emphasis, opening [ or (
    while [[ "$rest" =~ ^([[:space:]]|\[[\ xX]\]|[-*+]|[0-9]+[.\)]|#+|_|\[|\() ]]; do
      rest="${rest#"${BASH_REMATCH[0]}"}"
    done
    if [[ "$rest" =~ $nfm ]] || [[ "$rest" =~ $hold ]]; then
      printf '%s\n' "$line"; return 0
    fi
  done
  return 1
}

function hold-gate-main() {
  local pr="${1:-}" view draft label text hit
  [[ "$pr" =~ ^[0-9]+$ ]] || { echo "usage: hold-gate.sh <pr-number>" >&2; return 2; }
  view="$("$GH_SH" pr view "$pr" --json isDraft,labels,title,body 2>/dev/null)" \
    && jq -e 'type == "object" and has("isDraft") and has("labels") and has("title") and has("body")' >/dev/null 2>&1 <<<"$view" \
    || { echo "hold-gate: PR #$pr cannot be read (draft, label, title and body unknown): NOT merging." >&2; return 32; }
  draft="$(jq -r '.isDraft == true' <<<"$view")" || return 32
  label="$(jq -r '[(.labels // [])[] | (.name // "") | ascii_downcase] | index("hold") != null' <<<"$view")" || return 32
  if [ "$draft" = true ]; then
    echo "hold-gate: PR #$pr is held: it is a draft. The owner marks it ready to lift the hold." >&2; return 31
  fi
  if [ "$label" = true ]; then
    echo "hold-gate: PR #$pr is held: it carries the \`hold\` label. The owner removes the label to lift the hold." >&2; return 31
  fi
  text="$(jq -r '(.title // ""), (.body // "")' <<<"$view" | hold-gate-text)" || return 32
  if hit="$(hold-gate-statement <<<"$text")"; then
    echo "hold-gate: PR #$pr is held: its title or body says \"$hit\". The owner deletes that line to lift the hold." >&2; return 31
  fi
  return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  hold-gate-main "$@"
fi
