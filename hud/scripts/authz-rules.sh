#!/usr/bin/env bash
# authz-rules.sh — generator behind `ledger.sh authz rules` (spike T20261207-304946, T20261212-318412). Prints a settings.json fragment
# {"permissions":{"ask":[...],"deny":[...]}} derived from the authorization list.
# Input: the effective list as JSON on stdin (`ledger.sh authz show`, array of {key,value,...}).
# It NEVER writes a settings file and NEVER emits an allow rule: a native rule may only be
# stricter than the list, never broader (consent stays with the owner).
#   key = no or unlisted -> `ask` rules for the outward action (prompt in every mode that prompts;
#                           in auto mode ask is evaluated before the classifier, which cannot auto-approve it)
#   key = yes            -> nothing (the list's yes carries a quote and a per-job limit; a native allow could not)
#   always               -> `deny` for admin_or_bypass patterns (standing rule: never --admin or bypass)
# Bash patterns match the command text only: `git -C . push` or `sh -c '...'` bypass them (docs: not a boundary).
set -euo pipefail

# key<TAB>kind<TAB>rule  (kind: ask|deny). A key may have several lines.
AUTHZ_RULE_MAP='tagging	ask	Bash(git tag *)
tagging	ask	Bash(git push *--tags*)
tagging	ask	Bash(gh release create *)
pushing_artifacts	ask	Bash(docker push *)
pushing_artifacts	ask	Bash(npm publish*)
pushing_artifacts	ask	Bash(twine upload *)
pushing_artifacts	ask	Bash(cargo publish*)
customer_visible_posts	ask	Bash(gh issue comment *)
customer_visible_posts	ask	Bash(gh pr comment *)
customer_visible_posts	ask	mcp__claude_ai_Slack__slack_send_message
customer_visible_posts	ask	mcp__claude_ai_Slack__slack_schedule_message
third_party_messages	ask	mcp__claude_ai_Gmail__send_message
third_party_messages	ask	mcp__claude_ai_Gmail__reply
third_party_messages	ask	mcp__claude_ai_Gmail__forward
third_party_messages	ask	mcp__claude_ai_Slack__slack_send_message
github_issues_update_close	ask	Bash(gh issue close *)
github_issues_update_close	ask	Bash(gh issue edit *)
gitlab_issues_update_close	ask	Bash(glab issue close *)
gitlab_issues_update_close	ask	Bash(glab issue update *)
install_software_outside_repo	ask	Bash(brew install *)
install_software_outside_repo	ask	Bash(npm install -g *)
install_software_outside_repo	ask	Bash(pip install *)
delete_data	ask	Bash(rm -rf *)
admin_or_bypass	deny	Bash(gh pr merge *--admin*)
admin_or_bypass	deny	Bash(gh api *--admin*)'

function authz-rules() {
  local list; list=$(cat)
  # Only a JSON array of objects (the `ledger.sh authz show` shape) is accepted; anything else is a caller bug.
  printf '%s' "$list" | jq -e 'type == "array" and all(.[]; type == "object")' >/dev/null 2>&1 \
    || { echo "authz-rules: stdin must be the authorization list as a JSON array of objects (ledger.sh authz show)" >&2; return 2; }
  local map; map=$(printf '%s\n' "$AUTHZ_RULE_MAP" | jq -Rn '[inputs | split("\t") | {key: .[0], kind: .[1], rule: .[2]}]')
  jq -n --argjson l "$list" --argjson m "$map" '
    ([$l[] | select(.value == "yes") | .key]) as $yes
    | { permissions: {
        ask:  ([$m[] | select(.kind == "ask"  and (.key as $k | $yes | index($k) | not)) | .rule] | unique),
        deny: ([$m[] | select(.kind == "deny") | .rule] | unique) } }'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then authz-rules "$@"; fi
