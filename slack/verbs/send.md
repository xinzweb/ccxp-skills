> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Send a Slack notification to a specified channel.

## Channels

`--channel <name>` must be on the owner's whitelist (see "Whitelist" below; decision d100, internal channels only). It maps to the env var
`SLACK_WEBHOOK_URL_<NAME>` (name uppercased, e.g. `--channel foo` → `SLACK_WEBHOOK_URL_FOO`).
No `--channel` at all (the default) uses the plain `SLACK_WEBHOOK_URL` var, unsuffixed, for
backward compatibility with the original single-channel skill.
Onboarding a new channel: export its webhook as `SLACK_WEBHOOK_URL_<NAME>` and add `<name>` to the whitelist.

## Whitelist

- `slack-send.sh --channel <name>` posts only to names listed in `<profile>/slack-channels.allow` (override the path with `SLACK_CHANNELS_FILE`); any other name is refused, exit 1, nothing sent.
- No `--channel` (the default webhook) is never gated, so existing default-channel callers are unaffected.
- File format: one name per line, `#` prefix optional, case-insensitive; `# text` lines and blank lines are comments.
- Missing file: the shipped default applies: `claude-notification`, `slack-automation-alerts`, `synxdb-cloud` (d100) plus `dev` (the alias `/autopilot` notices and the ritual fallback wrapper post through).
- Malformed file (any other line) or an empty one: fails closed, every named channel refused.
- Only the owner edits the file. To add a channel, append its name to `<profile>/slack-channels.allow` (copy the defaults first, since an existing file replaces them), then export `SLACK_WEBHOOK_URL_<NAME>`. An agent never edits it.
- Callers with a custom `--channel` (e.g. `$SUPPORT_SLACK_CHANNEL`) are refused until the owner lists it.

Example usage (illustrative, not the only options):

| Name | Channel | Env var | Purpose |
|------|---------|---------|---------|
| *(none — default)* | `#acme-automation-alerts` | `SLACK_WEBHOOK_URL` | Automation alerts, build notifications, testing |
| `cloud` | `#acme-cloud` | `SLACK_WEBHOOK_URL_CLOUD` | Release announcements only — use sparingly |
| `dev` | `#acme-dev-notifications` | `SLACK_WEBHOOK_URL_DEV` | Owner's internal dev channel. Routine posts: `/ipm` Weekly Focus (via `slack-fallback.sh`) and `/autopilot`'s notices (idle, stuck, cap, final report; `autopilot/SKILL.md` Phase 4-5), which fall back to the autopilot state file when the var is unset. Otherwise the webhook fallback when MCP `slack_send_message` is unavailable or fails (`/ccxp`, `/retro`; see `ccxp/SKILL.md` Phase 1.4, T20260717-433409) |

## Argument

`$ARGUMENTS` contains:

- Optional channel: `--channel <name>` — a whitelisted name, maps to `SLACK_WEBHOOK_URL_<NAME_UPPERCASED>` (default: absent, uses plain `SLACK_WEBHOOK_URL`)
- Then either a plain text message, `--message-file <file>` (`-`: stdin), or structured flags:
  - `/slack send hello world`
  - the bare 10.0.0 form, no verb word: `hello world` or `--channel cloud hello` (the router treats a first word that is not a verb as `send`)
  - `/slack send --channel cloud --product "AcmeDB Cloud" --version "0.5.0" --status success`

## Prerequisites

`SLACK_WEBHOOK_URL` must be available for the default (no `--channel`) case; each named channel
additionally needs its own `SLACK_WEBHOOK_URL_<NAME>`. The script searches in this order, first
hit wins:

1. Already-exported env var
2. `~/.claude/.env` (recommended — machine-global, works from any consumer repo)
3. `$(pwd)/.env` (consumer repo's env, back-compat)

```
SLACK_WEBHOOK_URL=https://hooks.slack.com/services/...        # default, e.g. #acme-automation-alerts
SLACK_WEBHOOK_URL_CLOUD=https://hooks.slack.com/services/...  # --channel cloud, e.g. #acme-cloud
SLACK_WEBHOOK_URL_DEV=https://hooks.slack.com/services/...    # --channel dev, e.g. #acme-dev-notifications
```

## Workflow

1. Pass `$ARGUMENTS` through unchanged. `slack-send.sh` parses `--channel <name>` itself and
   resolves `SLACK_WEBHOOK_URL_<NAME_UPPERCASED>` *after* loading `~/.claude/.env` — never prefix the
   call with `SLACK_WEBHOOK_URL="$SLACK_WEBHOOK_URL_FOO"` (the shell expands that before the script
   loads `.env`, so a webhook living only there silently falls back to the default channel).
2. Run the script:

```bash
bash <skills-root>/slack/scripts/slack-send.sh [--channel <name>] <remaining args>
```

**Text somebody else wrote** (a mail's sender or subject, a log line, a job's report, an issue title) never stands on the command line, in any kind of quotes: `$(..)` or backticks in it would run. Write the message to a file with the Write tool, or let the script that renders it redirect into the file, then send `--message-file <file>`.

3. A channel off the whitelist exits 1. A named channel whose var is unset exits 1 with an error — it never falls back to the default.
4. Report the result to the user.

## Fallback wrapper for rituals

- `/ccxp` standup, `/retro` and `/ipm` post via `<skills-root>/slack/scripts/slack-fallback.sh [--journal FILE] <message>` when the MCP tool is unavailable (headless cron) or errors.
- It sends via `--channel dev`, then prints and appends (to FILE) one line: `Slack post: Posted via webhook fallback — MCP unavailable` or `Slack post FAILED: <reason>` (exit 1, reason URL-scrubbed).
- Success is judged by `slack-send.sh`'s "sent successfully" line, since that script exits 0 on a webhook 404.

## When to notify proactively

Send a Slack notification whenever a long-running operation (CI run, build, pipeline dispatch) completes or needs attention — the user isn't always watching the terminal. Trigger this after dispatching workflow runs or waiting on background tasks, not only when explicitly asked.

## Examples

```
/slack send hello world                                          # → default (SLACK_WEBHOOK_URL), e.g. #acme-automation-alerts
/slack send --channel cloud --product "AcmeDB Cloud" --version "0.5.0" --status success  # → SLACK_WEBHOOK_URL_CLOUD, e.g. #acme-cloud
/slack send --channel dev MCP send failed, this is the webhook fallback  # → SLACK_WEBHOOK_URL_DEV, e.g. #acme-dev-notifications
/slack send --channel foo Deploy finished                        # → SLACK_WEBHOOK_URL_FOO (works once `foo` is on the whitelist)
/slack send --product "AcmeWidget4" --version "4.4.0" --status failure --details "Phase 3.3 timeout"
```
