#!/usr/bin/env bash
# run-routine.sh [--repo DIR] <verb> ...   (T20261114-400715, part 2 of the routines epic T20261114-267875)
#
# Record file and exit-code arithmetic for /routine. The runner (the model, following routine/SKILL.md) calls the
# steps' skills itself; this script keeps the facts: which steps ran, how the run rolled up, which claim action follows.
#
#   plan <routine>                           the steps a run would call (TSV: index, skill, args); touches nothing
#   begin <routine> [--key K]                start a record; K is the key `routine-due.sh claim` printed (absent: manual run)
#   step <routine> <key> <idx> <outcome> [note]   outcome: ok | nothing-to-do | failed | needs-human; prints continue|stop
#   finish <routine> <key> [summary]         roll up (ok | partial | failed | needs-human) and call routine-due.sh done|release
#   attempts <routine> <key>                 attempt count; exit 1 once the retry cap (1 run + 3 retries) is reached
#   last <routine>                           newest record, JSON
#   list                                     name, enabled, schedule, last status and time, per routine
#   enable|disable <routine>                 write the machine-local profile file only
#   allowed <routine> <capability>           exit 0 only when the profile file grants it (`send` is never grantable)
#
# Records: ${CCXP_ROUTINES_RUN_DIR:-<profile dir>/ccxp-routines}/<repo-key>/<routine>-<key>.json
# (<repo-key> as the ritual markers use; `_any` outside a repo). A manual run (no key) touches no claim.
set -euo pipefail

_RR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../agent-pairing/scripts/routine-due.sh
# shellcheck source-path=SCRIPTDIR
. "$_RR_DIR/../../agent-pairing/scripts/routine-due.sh"

function rr-die() { echo "run-routine: $*" >&2; return "${RR_RC:-2}"; }

function rr-profile-file() { echo "${CCXP_ROUTINES_PROFILE_FILE:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/ccxp-routines.yml}}"; }

# record dir for the repo at $1 ("" = no repo)
function rr-dir() {
  local top=$1 base key
  base="${CCXP_ROUTINES_RUN_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/ccxp-routines}}"
  [ -n "$base" ] || { echo "run-routine: no profile dir (set CCXP_ROUTINES_RUN_DIR)" >&2; return 1; }
  if [ -n "$top" ]; then
    key="$(CCXP_RITUAL_DIR="${CCXP_RITUAL_DIR:-/x}" rd-marker-dir "$top")"
    echo "$base/$(basename "$key")"
  else
    echo "$base/_any"
  fi
}

# run the python helper with the routine's merged definition
function rr-py() {
  local top=$1 name=$2 show dir
  shift 2
  [[ "$name" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || { rr-die "bad routine name '$name'"; return; }
  show="$(rt-config show "$top" "$name")" || { RR_RC=3 rr-die "unknown routine '$name'"; return; }
  dir="$(rr-dir "$top")" || return
  RR_NAME="$name" RR_SHOW="$show" RR_DIR="$dir" python3 -I "$_RR_DIR/run-routine.py" "$@"
}

function rr-set-enabled() {
  local top=$1 name=$2 val=$3 file
  [[ "$name" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || { rr-die "bad routine name '$name'"; return; }
  rt-config show "$top" "$name" >/dev/null 2>&1 || { RR_RC=3 rr-die "unknown routine '$name'"; return; }
  file="$(rr-profile-file)"
  [ -n "$file" ] || { rr-die "no profile file (set CCXP_ROUTINES_PROFILE_FILE or run under a profile)"; return; }
  python3 -I -c 'import yaml' 2>/dev/null || { RR_RC=3 rr-die "enable/disable needs PyYAML (the profile file is rewritten)"; return; }
  mkdir -p "$(dirname "$file")"
  python3 -I - "$file" "$name" "$val" <<'PY'
import os, re, shutil, sys, time, yaml
path, name, val = sys.argv[1:4]
try:
    with open(path, newline="") as f:
        text = f.read()
    doc = yaml.safe_load(text) or {}
except FileNotFoundError:
    text, doc = None, {}
if not isinstance(doc, dict) or not isinstance(doc.get("routines") or {}, dict):
    sys.exit("run-routine: %s is not a routine config; fix it by hand first" % path)
if doc.get("routines") is None:
    doc["routines"] = {}
r = doc["routines"]
r[name] = dict(r[name]) if isinstance(r.get(name), dict) else {}  # an alias of it keeps its own value
r[name]["enabled"] = val == "true"


def indent(line):
    return len(line) - len(line.lstrip())


def content(line):
    return line.strip() != "" and not line.strip().startswith("#")


def block_end(lines, start, depth):
    """The index behind the last content line indented deeper than depth, from start on."""
    end = start
    for i in range(start, len(lines)):
        if content(lines[i]):
            if indent(lines[i]) <= depth:
                break
            end = i + 1
    return end


def edited(text):
    """The file with that one value changed and every other character kept."""
    eol = "\r\n" if "\r\n" in text else "\n"
    lines = text.split(eol)
    top = next((i for i, l in enumerate(lines) if re.match(r"routines\s*:\s*(#.*)?$", l)), None)
    if top is None:
        tail = [] if lines[-1] == "" else [""]
        return eol.join(lines + tail + ["routines:", "  %s:" % name, "    enabled: %s" % val, ""])
    end = block_end(lines, top + 1, 0)
    inner = [indent(l) for l in lines[top + 1:end] if content(l)]
    depth = inner[0] if inner else 2
    entry = re.compile(r"^ {%d}([\"']?)%s\1\s*:(.*)$" % (depth, re.escape(name)))
    at = next((i for i in range(top + 1, end) if entry.match(lines[i])), None)
    if at is None:
        lines[end:end] = [" " * depth + name + ":", " " * (depth + 2) + "enabled: " + val]
        return eol.join(lines)
    rest = entry.match(lines[at]).group(2).strip()
    if rest.startswith("{"):
        if re.search(r"\benabled\s*:", lines[at]):
            lines[at] = re.sub(r"(\benabled\s*:\s*)[^,}\s]+", r"\g<1>" + val, lines[at], count=1)
        else:
            lines[at] = re.sub(r"\{\s*(\}?)", lambda m: "{enabled: %s%s" % (val, "}" if m.group(1) else ", "),
                               lines[at], count=1)
        return eol.join(lines)
    lines[at] = re.sub(r":\s*(null|~)(?=\s*(#|$))", ":", lines[at])
    stop = block_end(lines, at + 1, depth)
    inner = [indent(l) for l in lines[at + 1:stop] if content(l)]
    child = inner[0] if inner else depth + 2
    for i in range(at + 1, stop):
        if indent(lines[i]) == child and re.match(r"\s*enabled\s*:", lines[i]):
            lines[i] = re.sub(r"(enabled\s*:\s*)[^#\s]+", r"\g<1>" + val, lines[i], count=1)
            return eol.join(lines)
    lines.insert(at + 1, " " * child + "enabled: " + val)
    return eol.join(lines)


def twice(node, seen):
    """A key written twice in one mapping: the reader takes the last one and says nothing."""
    if id(node) in seen or not isinstance(node, (yaml.MappingNode, yaml.SequenceNode)):
        return False
    seen.add(id(node))
    if isinstance(node, yaml.SequenceNode):
        return any(twice(n, seen) for n in node.value)
    keys = [k.value for k, _ in node.value if isinstance(k, yaml.ScalarNode)]
    return len(keys) != len(set(keys)) or any(twice(v, seen) for _, v in node.value)


def holds(new):
    try:
        return yaml.safe_load(new) == doc and not twice(yaml.compose(new, Loader=yaml.SafeLoader), set())
    except yaml.YAMLError:
        return False


if text is None:
    new = yaml.safe_dump(doc, sort_keys=False)
else:
    new, kept = edited(text), path + ".bak"
    if not holds(new):
        new = yaml.safe_dump(doc, sort_keys=False)
        if "#" in text:
            kept = "%s.%s.bak" % (path, time.strftime("%Y%m%d-%H%M%S"))  # no later change replaces it
            sys.stderr.write("run-routine: %s could not be changed in place and was rewritten without its comments; "
                             "the file as it was: %s\n" % (path, kept))
    shutil.copy2(path, kept)
tmp = path + ".tmp"
with open(tmp, "w", newline="") as f:
    f.write(new)
os.replace(tmp, path)
PY
}

function rr-list() {
  local top=$1 name enabled sch last dir
  dir="$(rr-dir "$top")"
  while IFS=$'\t' read -r name enabled sch; do
    [ -n "$name" ] || continue
    last="-"
    if [ -d "$dir" ]; then last="$(RR_NAME="$name" RR_DIR="$dir" RR_SHOW="" python3 -I "$_RR_DIR/run-routine.py" last 2>/dev/null | python3 -I -c 'import json,sys; r=json.load(sys.stdin); print(r["status"], r.get("finished") or r["started"])' 2>/dev/null || echo "-")"; fi
    printf '%s\t%s\t%s\t%s\n' "$name" "$enabled" "$sch" "$last"
  done < <(rt-config all "$top")
  return 0
}

function run-routine() {
  local repo="" verb top="" name key out claim status
  if [ "${1:-}" = --repo ]; then repo="${2:?--repo needs a directory}"; shift 2; fi
  verb="${1:-}"
  [ $# -eq 0 ] || shift
  top="$(rd-repo-root "${repo:-.}")" || top=""
  case "$verb" in
    plan) rr-py "$top" "${1:?plan needs a routine}" plan ;;
    begin)
      name="${1:?begin needs a routine}"; shift
      key=""
      if [ "${1:-}" = --key ]; then key="${2:?--key needs the claim key}"; shift 2; fi
      [ -n "$key" ] || key="manual-$(date +%s)"
      rr-py "$top" "$name" begin "$key" >/dev/null || return
      echo "$key" ;;
    step) rr-py "$top" "${1:?step needs a routine}" step "${@:2}" ;;
    attempts) rr-py "$top" "${1:?attempts needs a routine}" attempts "${2:?attempts needs a key}" ;;
    last) rr-py "$top" "${1:?last needs a routine}" last ;;
    finish)
      name="${1:?finish needs a routine}"; key="${2:?finish needs a key}"
      out="$(rr-py "$top" "$name" finish "$key" "${3:-}")" || return
      echo "$out"
      claim="$(sed -n 's/.*claim=\([a-z]*\).*/\1/p' <<<"$out")"
      case "$claim" in
        done) routine-due --repo "${top:-.}" "done" "$name" "$key" || echo "::warning::run-routine: could not mark $name $key done (routine disabled or unknown?); the record is written" >&2 ;;
        release | capped) routine-due --repo "${top:-.}" release "$name" "$key" || echo "::warning::run-routine: could not release $name $key (routine disabled or unknown?); the record is written" >&2 ;;
      esac
      status="${out#status=}"; status="${status%% *}"
      [ -n "$status" ] ;;
    list) rr-list "$top" ;;
    enable) rr-set-enabled "$top" "${1:?enable needs a routine}" true ;;
    disable) rr-set-enabled "$top" "${1:?disable needs a routine}" false ;;
    allowed)
      name="${1:?allowed needs a routine}"; key="${2:?allowed needs a capability}"
      [[ "$(tr '[:upper:]' '[:lower:]' <<<"$key")" =~ ^(gmail\.)?(send|reply|forward|trash|untrash|spam|delete)([_.-].*)?$ ]] && { echo "run-routine: '$key' is never grantable" >&2; return 1; }
      rt-config show "$top" "$name" | python3 -I -c '
import json, sys
cap = sys.argv[1]
for line in sys.stdin:
    k, _, v = line.partition(": ")
    if k == "allow":
        a = json.loads(v)
        sys.exit(0 if isinstance(a, list) and cap in a else 1)
sys.exit(1)' "$key" ;;
    *) echo "usage: run-routine.sh [--repo DIR] plan|begin|step|finish|attempts|last|list|enable|disable|allowed ..." >&2; return 2 ;;
  esac
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  run-routine "$@"
fi
