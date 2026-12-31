#!/usr/bin/env bash
# hold-gate.sh <pr-number> — refuse a PR that is on hold (T20261225-386541, owner rule d268:
# never merge a draft, nor a PR whose text says hold or not for merge).
#
# A PR is held when ANY of:
#   - it is a draft;
#   - it carries the label `hold` (case-insensitive, whole name);
#   - its title or body has an explicit hold statement: "Not for merge", "Do not merge",
#     "Don't merge" or "Hold" (see below) at the START of a line, of a table cell (not the
#     bare word "Hold" there), of a sentence after . ! ? or of what follows a leading [tag];
#     in the title also after [ or ( (the scope of fix(x): is not one), and, for the merge
#     phrases that end the title, after ": " or a dash. Bold and italic stars are ignored.
#     Before the words may stand markdown dressing (list marker, heading #, [ or ( ), a
#     warning sign, "please"/"pls", "WIP"/"Draft", "Note:", "Important:", "Status:".
#     Ignored, so that prose about the feature never trips it: fenced code blocks,
#     inline code, `>` quoted lines, HTML comments that close (on their line, or later when
#     the `<!--` starts its line; an opener that nothing closes hides nothing). "on hold" in
#     passing, "Hold on, ..." and "Do not merge conflicts by hand" are not statements.
#       not-for-merge(ing) / do-not-merge / don't-merge: followed by end of line, punctuation
#         (: . , ; ! - – — … ( ] )), or until|before|pending|yet|now|this|it|them|without|into|to|if|after|while|unless|because|for
#       hold / on hold: followed by end of line, : . ! – — … ( ] ), a spaced -, or until|off|pending|merging
#       both, and after them: this|the PR|pull request|merge, when the sentence ends there or says until when
#     ("hold-gate.sh" and "Hold-out set" at a line start are file or word names, not statements)
#
# There is no bypass: the owner lifts a hold by removing the label, marking the PR ready,
# or deleting the line. merge.sh and auto-pick.sh call this script; nothing skips it.
#
# Exit: 0 no hold | 31 held (reason on stderr) | 32 the PR cannot be read (fail closed) | 2 usage.
# Env (tests): GH_SH overrides gh.
set -uo pipefail
GH_SH="${GH_SH:-gh}"

# hold-gate-text [1 for the title]: stdin markdown -> lowercased, every piece of a line where a
# statement may begin.
function hold-gate-text() {
  # a non-breaking space reads as a space (done here: only gawk takes the octal escape in a regex)
  # awk in the C locale too: gawk 5.4 with no locale set matches no plain word at all
  LC_ALL=C sed "s/$(printf '\302\240')/ /g" | LC_ALL=C awk -v title="${1:-0}" '
    # where a run of exactly n backticks closes an inline code span in s, 0 when nowhere
    function closes(s, n,    at) {
      for (at = 1; match(substr(s, at), /`+/); at += RSTART + RLENGTH - 1)
        if (RLENGTH == n) return at + RSTART - 1
      return 0
    }
    # a lone carriage return ends a line too
    { sub(/\r$/, ""); k = split($0, part, "\r"); if (!k) line[++total] = ""; for (j = 1; j <= k; j++) line[++total] = part[j] }
    END {
      for (at = 1; at <= total; at++) {
        s = line[at]
        if (match(s, /^[[:space:]]*(```+|~~~+)/)) {
          m = substr(s, RSTART, RLENGTH); gsub(/[[:space:]]/, "", m)
          c = substr(m, 1, 1); n = length(m)
          if (infence) { if (c == fc && n >= fn) infence = 0; continue }
          # a backtick fence has no backtick in its info string: ```x``` is inline code
          if (!(c == "`" && index(substr(s, RSTART + RLENGTH), "`") > 0)) { infence = 1; fc = c; fn = n; continue }
        }
        if (infence) continue
        out = ""
        while (1) {   # inline code and comments: whichever opens first wins
          p = index(s, "<!--"); q = index(s, "`")
          if (q && (!p || q < p)) {
            match(substr(s, q), /^`+/); n = RLENGTH
            tail = substr(s, q + n); e = closes(tail, n)
            if (e) { out = out substr(s, 1, q - 1); s = substr(tail, e + n) }
            else { out = out substr(s, 1, q + n - 1); s = tail }
            continue
          }
          if (!p) break
          e = index(substr(s, p + 2), "-->")   # <!--> is a whole comment
          if (e) { out = out substr(s, 1, p - 1); s = substr(s, p + e + 4); continue }
          if (s == line[at] && s ~ /^ ? ? ?<!--/) {
            for (end = at + 1; end <= total && !index(line[end], "-->"); end++) ;
            if (end <= total) { at = end; s = substr(line[end], index(line[end], "-->") + 3); continue }
          }
          # an opener that nothing closes is text: it hides nothing
          out = out substr(s, 1, p - 1); s = substr(s, p + 4)
        }
        out = out s
        if (out ~ /^[[:space:]]*>/) continue
        gsub(/[ \t]+/, " ", out); low = tolower(out)
        if (low !~ /hold|merg/) continue
        gsub(/\*+|__/, "", low)   # emphasis inside the words: do **not** merge
        # a statement may begin at a table cell, after a sentence end or a leading [tag],
        # and in a title after a bracket or, at its very end, after a colon or a dash
        t = " " low; gsub(/[ (](e\.g|i\.e|vs)\./, " eg", t)   # their full stops end no sentence
        k = split(t, cell, "|")
        for (j = 1; j <= k; j++) {
          if (j > 1 && cell[j] ~ /^ *(on )?hold *$/) continue   # a column header or a verdict
          m = split(cell[j], sentence, /[.!?]([")_]|\])* +/)
          for (i = 1; i <= m; i++) print sentence[i]
        }
        # five tags at most: a line of thousands of them must not print each of its tails
        for (j = 0; j < 5 && sub(/^ *\[[^]]*\] */, "", t); j++) print t
        if (title) {
          t = low; gsub(/[a-z]+ ?\([^) ]*\)!?:/, "", t)   # fix(hold): names a part, it holds nothing
          while (match(t, /[\[(]/)) { t = substr(t, RSTART + 1); print t }
          if (match(low, /(: |, | - | -- | — | – )(please )?(do not merge|don[^a-z ]*t merge|not for merge)( yet)?[.! ]*$/)) {
            t = substr(low, RSTART); sub(/^(: |, | - | -- | — | – )/, "", t); print t
          }
        }
      }
    }
  '
}

# hold-gate-statement: stdin text -> prints the first hold statement line, exit 0 if any.
function hold-gate-statement() {
  local line rest
  local tail='([^[:alnum:]_]|$)'
  local punct='[]):.,;!–—(…]|-'
  # "the PR" or "the merge" counts only when the sentence ends there or says until when
  local object="(this|the) (pr|pull request|merge)_*([[:space:]]*\$|[[:space:]]*([].,:;!)(]|—|–)|[[:space:]]+(until|yet|before|after|pending|while|without|for now|-)(\$|[^[:alnum:]_]))"
  local nfm="^(not for merg(e|ing)|do not merge|don[^a-z]{0,3}t merge)_*([[:space:]]*\$|[[:space:]]*(${punct})|[[:space:]]+(until|before|pending|yet|now|this|it|them|without|into|to|if|after|while|unless|because|for)${tail}|[[:space:]]+${object})"
  local hold="^(on )?hold_*([[:space:]]*\$|[[:space:]]*([]):!–—(…]|\\.(\$|[^a-z0-9]))|[[:space:]]+-|[[:space:]]+(until|off|pending|merging)${tail}|[[:space:]]+${object})"
  # what may stand before the words: markdown dressing, a warning sign, a please, a wip,
  # draft, note or status mark
  local sign=$'\xe2\x9a\xa0|\xef\xb8\x8f|\xf0\x9f\x9a\xa7|\xf0\x9f\x9b\x91|\xe2\x9b\x94|\xe2\x9d\x8c|\xf0\x9f\x94\xb4|\xf0\x9f\x9a\xab|\xe2\x9d\x97'
  sign="$sign|:(warning|construction|stop_sign|no_entry|no_entry_sign|x|rotating_light):"
  local please='(please|pls),?_*[[:space:]]'
  local wip='(wip|draft)_*([[:space:]]*([]):,/]|—|–)|[[:space:]]+-|[[:space:]])'
  local note='(note|important|warning|status)_*([[:space:]]*(:|—|–)|[[:space:]]+-)'
  local dress="^([[:space:]]|\\[[ xX]\\]|[-*+]|[0-9]+[.)]|#+|_|\\[|\\(|—|–|${sign}|${please}|${wip}|${note})"
  while IFS= read -r line; do
    rest="$line"
    while [[ "$rest" =~ $dress ]]; do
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
  # title and body one by one: nothing opened in the title reaches into the body
  text="$(jq -r '.title // ""' <<<"$view" | hold-gate-text 1 && jq -r '.body // ""' <<<"$view" | hold-gate-text)" || return 32
  if hit="$(hold-gate-statement <<<"$text")"; then
    echo "hold-gate: PR #$pr is held: its title or body says \"$hit\". The owner deletes that line to lift the hold." >&2; return 31
  fi
  return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  hold-gate-main "$@"
fi
