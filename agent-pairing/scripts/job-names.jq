# Detached job name -> job number, scoped to one slot (T20261212-295745, design T20261212-144625 section 4).
# Included by job-status.sh, job-resume.sh and hud/scripts/ledger.sh (jq -L agent-pairing/scripts).
#   $slot == ""  legacy (isolation off): only plain `j<N>-<slug>` names count
#   $slot != ""  only `<slot>.j<N>-<slug>` names count; plain `j<N>-` names (launched before labels) are read as the
#                migrated slot's: the slot named by CCXP_LEGACY_JOB_SLOT (default ccxp-skills)
# Yields the number as a string, or nothing when the name is not this slot's job. Input: one `claude agents --json` row.
def jobnum($slot):
  ($ENV.CCXP_LEGACY_JOB_SLOT // "ccxp-skills") as $legacy
  | (.name // "") as $n
  | (if $slot == "" then $n
     elif ($n | startswith($slot + ".")) then $n[($slot | length) + 1:]
     elif $slot == $legacy then $n
     else "" end)
  | capture("^j(?<n>[0-9]+)-")?
  | .n;
