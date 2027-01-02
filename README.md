# ccxp-skills

Shared Claude Code skills for the ccxp-family workflow suite (task
lifecycle, PR automation, CI/RCA, retros) plus general-purpose dev-tool
skills — maintained in one place and used across every repo on a given
machine. Split out of a private company repo so any team can adopt it with
no company-specific dependency: every skill here is either fully generic
or config-driven via environment variables with no baked-in default.

## Install

This repo is a Claude Code plugin *and* its own single-plugin marketplace,
so `/plugin` can install all 69 skills in one step:

```
/plugin marketplace add xinzweb/ccxp-skills
/plugin install ccxp-skills@ccxp-skills
```

Update later with `/plugin update ccxp-skills` (the persona refreshes automatically; auto-update: `/plugin` marketplace toggle or `extraKnownMarketplaces.ccxp-skills.autoUpdate`), and remove with
`/plugin uninstall ccxp-skills`. `/plugin` manages the clone for you.

The skills live at the repo root rather than under `skills/`, which the
manifest declares via `"skills": "."`. That keeps each skill a sibling of
the shared libs (`_gh/`, `_session/`, `_taskid/`, `_ipm/`, `_docs/`,
`_repos/`, `_journal/`), so the `../_gh/...`-style references inside the skills
resolve correctly under a plugin install.

Account selection for `gh` and `git` is done by the `ccxp-gh` binary, linked as
`gh` and `git` in `~/workspace/.bin` (see [Shared helpers](#shared-helpers-_name) below).
The `ccxp-hud` mod (`hud/README.md`) replaces the retired `statusline-setup`
skill, so there is no `statusLine.command` to wire. The one optional manual
step is registering the timestamp-only `UserPromptSubmit` hook behind the
HUD's `lastat` field; see "Last-input hook" in `hud/README.md`.

## Prerequisites

A one-time, machine-global setup that every consumer repo on the machine
shares:

- **Skills installed** — this repo cloned (see [Install](#install)).
- **`~/.claude/.env`** — shared config, loaded by skill scripts before any
  repo-local `.env`. `chmod 600` it and keep it out of every repo (it's
  machine-global). Every variable below is **optional** with a documented
  graceful-degrade — nothing here is required just to use the suite. Write
  plain `KEY=value` lines: the Slack senders read them as data and run nothing
  (only `$HOME` and a leading `~/` are filled in):
  - `SLACK_WEBHOOK_URL` / `SLACK_WEBHOOK_URL_<NAME>` — incoming webhooks for
    the `slack` skill's channels; `<NAME>` maps to `--channel <name>`
    (uppercased). See `slack/verbs/send.md`. `SLACK_WEBHOOK_URL_DEV` is also what
    `/ccxp`, `/retro` and `/ipm` post through when the Slack MCP tool is
    unavailable (headless cron); a failed post is logged, never silent.
  - `CCXP_SLACK_CHANNEL` — the one channel every daily-ccxp Slack use
    targets (e.g. `#claude-notification`): `/slack replies` standup
    polling, the `ccxp` standup, and `retro` Phase 6. Unset degrades to a
    one-line skip note (or an interactive prompt for `retro`). Optional
    per-use overrides, which win when set: `SLACK_STANDUP_CHANNEL`
    (standup / `/slack replies`) and `RETRO_SLACK_CHANNEL` (`retro`).
    `SLACK_STANDUP_CHANNEL_ID` is the standup channel's raw ID for the cron
    read-back (`webapi.sh thread-replies`); unset makes that read-back
    `UNVERIFIED`. `ccxp` posts to no channel it is not configured for
    (`ccxp/scripts/ritual-job.sh channel`, exit 3): the post stops with
    `not configured` rather than using a default.
    The webhook fallback (`slack-fallback.sh`) still routes through
    `SLACK_WEBHOOK_URL_DEV`, which is bound to its own channel.
  - `SLACK_OWNER_USER_ID` — your own Slack member ID (profile `.env` or
    exported; a repo's `.env` is not read for it). `/slack replies`, `/drive` and
    `/ccxp` obey a Slack reply only when this user wrote it, and each reply once;
    every other reply is shown, not obeyed. Unset: no reply is obeyed.
  - `SLACK_BOT_TOKEN` / `SLACK_AUTOMATION_ALERTS_CHANNEL_ID` — bot-token
    Slack Web API access (`_slack/webapi.sh`, no MCP), used in cron and
    headless sessions by `ccxp` (1.1, 1.2.2a, 1.4 read-back, Phase 0.5
    summaries), `/ci alert`, `/slack replies` and `/drive`'s escalation
    send (MCP stays the path when its tools are present; T20261001-319589); `_CHANNEL_ID` is
    the raw channel ID (e.g. `C0ALGAPRCA3`), not a
    name — a bot token can't resolve names the way the retired MCP search
    could. Unset degrades to a one-line skip note in `ccxp` (`/drive` records the escalation in the task file instead; see `ccxp/SKILL.md`
    1.2.2a, `_slack/README.md`). See T20261001-319589.
  - `PROJECT_OWNER` / `PROJECT_NUMBER` — the org login + Project V2 number
    that `_session/_lib.sh` mirrors task status onto. Unset means the
    Project-board mirror is a silent no-op — the task file's own `status:`
    frontmatter stays the source of truth regardless.
  - `SESSION_TOKEN` / `PROJECT_PAT` / `GH_TOKEN` — one of these must carry a
    token with org-level `Projects: Read and write` for the Project-board
    mirror above to work. A call that token is refused
    (reading a pull request, writing an issue title) is made again with `gh`'s own account.
  - `ATTRIBUTION_CRONTAB_CCXP_PATHS` — colon-separated clone path(s) treated as
    the automation/cron (ccxp) clones (vs. interactive) for the daily
    standup's attribution table. Unset means every location classifies as
    interactive — cosmetic only, never a functional failure. Deprecated:
    the old name `ATTRIBUTION_CCXP_PATHS` is still read as a fallback (the
    new name wins).
  - `METRICS_OWNER` / `METRICS_REPOS` — the org + space-separated repo list
    `retro` Phase 4d reads `dev/quality/metrics.jsonl` scoreboards from.
    Unset/empty means Phase 4d reports "no scoreboard reachable" and skips.
  - `KNOWN_SIBLING_REPOS` — comma-separated sibling repo names
    `repo-conventions/scripts/lint_refs.py` treats as "foreign" for bare
    reference qualification. Unset/empty is a no-op.
- **`gh` CLI authenticated** — `gh auth login`. Skills call bare `gh` and
  `git`; on a multi-account machine link `ccxp-gh` as `gh`/`git` (see
  `_gh/go/install.sh`) so the account with access to the current repo is picked.
- **Python 3 + PyYAML** — `pip install pyyaml`. Used by `repo-conventions`'
  task-frontmatter lint and the `sync-tasks` / `lint-tasks` actions.

Per-repo CI secret (set in each repo's GitHub settings, not locally):

- A PAT with repo access + org `Projects: Read and Write`, for the
  `sync-tasks` action's `project-pat` input (name it whatever your org's
  secret-naming convention prefers — see `actions/sync-tasks/README.md`).

## Renamed

Skills are named in two tiers: a plain verb (`/drive`, `/task`) or a domain with an action (`/pr address`). The old names keep working as deprecated aliases that print a one-line notice and forward to the new one; they are removed in 12.0.0 (T20261220-170310; [`dev/DEPRECATIONS.md`](dev/DEPRECATIONS.md)). Recipe: [`skill-conventions/router-recipe.md`](skill-conventions/router-recipe.md).

| Old | New |
|-----|-----|
| `/address-pr` | `/pr address` |
| `/gcpr` | `/pr land` |
| `/land` | `/pr land` |
| `/cleanup-branch` | `/pr cleanup` |
| `/labrun-rca` | `/ci alert` |
| `/nightly-rca` | `/ci nightly` |
| `/nightly-check` | `/ci check` |
| `/email-triage` | `/mail triage` |
| `/inbox-clean` | `/mail clean` |
| `/slack` | `/slack send` |
| `/slack-check-reply` | `/slack replies` |
| `/design-score` | `/check design` |
| `/quality-probe` | `/check probe` |
| `/secrets-check` | `/check secrets` |
| `/proof-read` | `/check docs` |
| `/verification-before-completion` | `/check done` |
| `/customer-support` | `/support <verb>` |
| `/verify-site` | `/site verify` |
| `/memory-to-skill` | `/memory distill` |
| `/translate-patent` | `/translate patent` |
| `/1password-env-setup` | `/env setup` |
| `/help-net` | `/net help` |
| `/biz-review` | `/biz review` |
| `/diagnosing-bugs` | `/diagnose` |

## Skills included

### Task lifecycle & PR automation (ccxp-family core)

| Skill | Purpose |
|-------|---------|
| `ccxp` | Day-or-week orchestrator — daily standup, Monday IPM, focused work, Friday retro |
| `support` | `/support triage\|start\|deliver\|...`: move a synxdb-support GitHub issue through its label-driven lifecycle (triage, start, deliver, request-confirm, accept, reject, block, unblock, needs-upstream, links, sweep, autoclose, audit, run) |
| `autopilot` | `/autopilot on\|off\|pause\|resume\|status\|config` — keep running `/drive` in the background until switched off; Slack once when nothing is drivable, retry later; `config` shows or sets the daily caps, idle retry and `max_dop` (how many `/drive` cycles run at once, 3-16, default 3, each in its own clone on a different task, behind a free-memory and load guard) and `reserved_slots` (0-8, default 2: slots kept for urgent work, so routine picks fill `max_dop` minus `reserved_slots`) |
| `drive` | Pick ONE task, drive it to done — recurse into blockers, never switch laterally |
| `epic` | `status`/`refresh`/`drive` a standing epic in `dev/EPICS/` — `drive` runs its member tasks one at a time via `/drive` (user-invoked; merges PRs) |
| `migrate` | After a manual plugin update, run the one-time data migrations the release needs (`/migrate`, `status`, `--rollback <id>`); detect-based, dry run, backup, verify, rollback; units: session isolation, autopilot data by repo, optional `ccxp-gh` install; SessionStart prints `N upgrade steps due (titles): run /migrate` and never applies; `/migrate status` ends with the owner checklist for after an update |
| `session` | Show or rename this session's anchor (`/session anchor [<name>]`): the chosen name that keys the session folder, ledger and bus address |
| `pin` | Pin, unpin or re-rank a task in a hub repo's `dev/HUB.md` by PR (also `/task queue <repo>:T<id> top --hub`) |
| `eta` | Projected finish time for the current (or an explicit) task — elapsed vs. remaining estimation |
| `bus` | Send, read and handle notes between Claude Code sessions on different accounts (profiles) on one machine, through `_bus/bus.sh` |
| `task` | Router for the task family, nine verbs: `/task new` (also from a link), `queue` (`top`, `bottom`, `before T<id>`), `claim` (`release`, `status`), `send`, `list` (`--hub`), `next`, `one`, `hands`, `sweep`. The older verb words `stage`, `top`, `bottom`, `track`, `release`, `hub` and `migrate` work as aliases until the next major release (the old skills `new-task`, `migrate-task`, `to-task`, `todo`, `top`, `bottom`, `stage` and `claim` were removed in 8.0.0) |
| `tdd` | Test-first loop reference (seams, anti-patterns, red before green) ported from `mattpocock/skills`; the `/drive` Phase 3.0 code-class gate |
| `diagnose` | Feedback-loop-first debugging discipline (redaction, minimise, ranked hypotheses) ported from `mattpocock/skills`; the `/drive` Phase 3.5 stuck gate |
| `check` | `/check design\|probe\|secrets\|docs\|done\|skills`: score a design doc (`design`), probe code quality of the touched files (`probe`), check a diff for secret-handling problems (`secrets`), proof-read a markdown doc (`docs`), verify with fresh evidence before saying done (`done`), or review the whole plugin and file the proven findings as tasks (`skills`) |
| `iterate` | Adversarial frontier-round interview of a task/plan before implementation; the `/ipm` step 3 pre-IPM design pass |
| `pr` | `/pr address\|land\|cleanup`: address a PR (CI, review, test plan, tiered merge, never of a draft, a `hold`-labelled PR or one whose text says not for merge; a repo's `dev/address-pr-trusted-authors.txt` lists extra PR authors it may merge; a PR that only claims or releases one task is proven from its diff and merges without a review agent, checks still green, `CCXP_CLAIM_PROOF=0` turns that off), commit and push changes and open a PR, or clean up branches after merged PRs |
| `retro` | Weekly retrospective — metrics, analysis, action items |
| `distill` | Review the agent's decisions against persona, skills and tools: `review` (dry-run), `d<n>`, `apply` (file conversion tasks, retire enforced decisions); `/retro` Phase 4f calls it |
| `memory` | `/memory distill`: review the current clone's auto-memory, prune stale entries, turn recurring memories into a durable skill, doc or hook change |
| `rca` | Diagnose/classify/track root cause for a failed GitHub Actions run |
| `ci` | `/ci alert\|nightly\|check`: RCA a Slack failure notification (`alert`), investigate a red nightly whose cause may be an upstream input (`nightly`), or check the last day of nightly runs (`check`) |
| `refresh` | Report what changed since a task/PR/issue was last touched, which citations in it went stale, and which skills now fit it (report-only) |
| `journal-compact` | Compact a month of `dev/JOURNAL/` into a digest |
| `repo` | List or scan for the repos on this machine (git repos with a `dev/TODO/`), or `switch <name>` to point ccxp's backlog and queue lookups at another clone (no `cd`; `switch -` or `--reset` resets; an unregistered name triggers one scan first); `sync [<name> \| --all]` fast-forwards your clones of the registered repos of this profile and GitHub account (default branch, no modified tracked files, `--ff-only`, never prunes or touches anything else; an automatic sync of the session's own clone and active repo, at session start and during the session (after a background job reports back, at a prompt, after `/pr address` merges), is on by default, `CCXP_AUTO_SYNC=0` turns it off); `conventions` (`check`, `sync`, `show`, `setup`) checks or sets up a repo against the CLAUDE.md/guidelines.md structure, `dev/` TODO lifecycle and conventions lint, and switches the branch policy (was the skill `repo-conventions`) |
| `skill-conventions` | Conventions for authoring a SKILL.md in this suite |

### Notification & integration

| Skill | Purpose |
|-------|---------|
| `slack` | `/slack send\|replies`: send a Slack notification to a configured channel (`send`), or check for replies on the escalation threads `/drive` opened and the daily standup thread (`replies`) |
| `routine` | List, run, enable and report configured routines |
| `mail` | `/mail triage\|clean`: triage the Gmail inbox (summary, top action item, Slack the result) or clean it (archive, label, draft replies for review, never send; `rules` manages the clean rules) |
| `biz` | `/biz review`: the read-only business review report from the sections named in the profile config |
| `env` | `/env setup`: bootstrap or refresh a repo's 1Password-backed `.env` (refresh-env helper, hash-checking `.envrc`, `op inject`) |

### General-purpose utility

| Skill | Purpose |
|-------|---------|
| `site` | `/site verify`: verify a site PR: local preview, run the test plan's automated checks, tick boxes |
| `net` | `/net help`: diagnose a degraded network on the road (GFW, throttle, MTU, DNS, VPN), live or as a pre or post-trip checklist |
| `md-to-pdf` | Convert markdown to PDF with scaled images, CJK support |
| `translate` | `/translate patent`: translate a patent DOCX from Chinese to English (extract, translate, ASCII-diagram the images) |

### Cloudflare developer platform

| Skill | Purpose |
|-------|---------|
| `cloudflare` | Fallback router: Workers, Pages, storage, AI, networking, security, IaC references when no more specific Cloudflare skill applies |
| `cloudflare-email-service` | Transactional email sending + routing on Cloudflare |
| `cloudflare-one` | Zero Trust / SASE — Access, Gateway, WARP, Tunnel, DLP, CASB |
| `cloudflare-one-migrations` | Migration assessments from other VPN/SASE stacks to Cloudflare One |
| `agents-sdk` | Build stateful AI agents on Workers (Agents SDK) |
| `durable-objects` | Stateful coordination, RPC, SQLite storage, alarms on Durable Objects |
| `sandbox-sdk` | Sandboxed code execution (interpreters, CI/CD, untrusted code) |
| `workers-best-practices` | Review/author Workers code against production best practices |
| `wrangler` | Cloudflare Workers CLI reference for deploy/dev/manage across all bindings |
| `web-perf` | Core Web Vitals / performance audit via Chrome DevTools MCP |

Turnstile setup: use `cloudflare:turnstile-spin` from Cloudflare's official plugin ([`cloudflare/skills`](https://github.com/cloudflare/skills)); this plugin does not ship it. If that skill is not in your list yet, install the plugin in Claude Code, one command at a time, then reload or restart the session:

```
/plugin marketplace add cloudflare/skills
/plugin install cloudflare@cloudflare
```

### Ask-first skills (model-invoked, user-approved)

`autopilot`, `memory-to-skill`, `agent-pairing`, `cleanup-branch`, `epic`, `/pr cleanup` (only that verb of the `pr` router), `/memory distill` and `/task new <link>` (only filing from a link; `/task new` with a description, `list`, `next`, `queue`, `sweep` and the rest stay unprompted) are model-visible, but the plugin's `hooks/skill-ask.sh` PreToolUse hook (matcher `Skill`) makes Claude Code prompt you before the model may run them. Typed `/skill` is unaffected. Edit `hooks/ask-skills.txt` to change the list (a `name:verb` line asks only when the first word of the call's args is `verb`). Headless `-p`, `dontAsk` and dispatched sub-agents cannot answer the prompt, so the call is denied there. Every other skill is model-invocable with no prompt.

### Plugin tools

The plugin gives the agent a few tools of its own, registered by its hooks module (no MCP server, nothing to install). They are thin wrappers over tested scripts, so the answer is structured and no shell command has to be composed. `distill/SKILL.md` ("The last stage: tools") says when an operation earns one.

| Tool (`mcp__ccxp-skills__...`) | Same as |
|---|---|
| `job_next` | `ledger.sh job next` |
| `job_start` | `ledger.sh start <job> <title> ...` (`prompt` on stdin) |
| `job_finish` | `ledger.sh finish <job>` |
| `reserve_lines` | `line-counter.sh reserve <count>` |

- They load on demand (ToolSearch) and follow your permission rules. A rule that allows the scripts in Bash does not cover them: add `mcp__ccxp-skills` to `permissions.allow` to run them without a prompt (needed where nobody can answer one).
- To keep the scripts only, add `mcp__ccxp-skills` to `permissions.deny`: the tools are then not listed.
- Hooks that watch Bash commands do not see tool calls; the tools check their own input, and `job_start` asks `secret-guard` about the command Bash would have run.
- Where Claude Code mods are off (older versions, `disableAllHooks`, `--safe-mode`, a managed policy), the tools are absent and the scripts work as before.
- Add one: the engine is a tested script, the spec and input checks go in `tools/`, tests beside it (`claude plugin test .`). Owner-only actions get no tool.

### Terminal bell (`bell` hook)

`hooks/bell.sh` rings the terminal bell: once when a turn of 60 s or more or a finished background job is answered, twice when you must decide something (also at the end of a quick answer that asks), not for a quick answer or a quick wake that asks nothing; at most one signal a minute (a permission prompt or dialog always rings), and none from 23:00 to 07:00 local time. On by default; `CCXP_BELL=0` turns it off. What rings when, and tmux and iTerm2 settings: [`hooks/bell.md`](hooks/bell.md).

### Delete guard (`rm-guard` hook)

The plugin's `hooks/rm-guard.sh` PreToolUse hook (matcher `Bash`) backs the "nothing is deleted outright" rule: it denies a Bash call that deletes files and tells the agent to run `agent-pairing/scripts/trash.sh <paths>` instead (items go to `~/.Trash`, with a `MANIFEST.tsv`) and to list what it moved. The command is tokenized by a small shell lexer (`hooks/rm-guard.py`), not grepped.

- **Blocked:** `rm`, `unlink`, `find ... -delete`, `find ... -exec rm`, `xargs rm`, also as `/bin/rm`, `command rm`, `sudo rm`, `\rm`, and inside `&&`, `;`, `|`, `$( )`, backticks, `( )`, `bash -c '...'`, `eval`, `trap`, and a heredoc or pipe fed to a shell.
- **Not blocked:** `git rm`, `docker rm`, `npm rm`, `kubectl delete`, `rmdir`, and the word `rm` as data (quoted strings, `echo`, `grep`, commit messages).
- **Allowed without trashing:** every target resolves strictly under `/tmp`, `/private/tmp` or `$TMPDIR` (simple `VAR=/tmp/x`, `cd`, `~`, `$TMPDIR` and `$(mktemp -d)` are followed; `..` and symlinks are resolved). A target the hook cannot resolve (`$(...)`, unknown `$VAR`, braces, `xargs` stdin) counts as outside temp.
- **A variable counts with every value it may have:** the command is read twice, in order as written and again along every way (the refusals add up), so after an `if`, `case`, loop, function or `&&`, each command is read once per value, so a temp path counts only if every way through leaves a temp path, and a command held in a variable (`$SUDO rm`) is still seen. If one way leaves the variable unset, a delete of exactly `"$d"` passes and `"$d/sub"` does not. A `cd` or assignment in a function counts where the function is called (as one way when the definition may not have happened), and `$(mktemp -d ...)` under a folder that is not there may leave the variable empty.
- **A `cd` counts only when it is sure to have happened:** joined to the delete by `&&`, followed by `|| exit` or `|| return`, under `set -e`, or into a folder that exists now (or that a `mkdir` of the same command makes). Otherwise the folder before it counts too: `cd /tmp/x; rm -rf data` is refused while `/tmp/x` is absent, and so is a delete after `if ...; then cd /tmp/x; fi` or `false && cd /tmp/x`. Write `cd <dir> && rm ...`, or name the absolute path.
- **Fails open:** an unparsable command, a missing `python3` or an analyzer error allows the call and prints one `rm-guard:` line on stderr.
- **Override:** set `CCXP_ALLOW_RM=1` in the environment of the Claude Code process (for example the `env` block of `settings.json`, or the shell that starts `claude`). An inline `CCXP_ALLOW_RM=1 rm ...` in the command does not count.
- **Scope:** a backstop for the common paths, not a sandbox. `bash script.sh`, `python -c 'shutil.rmtree(...)'`, `git clean` and similar still delete. Hooks load at session start: after `/plugin update`, start a new session.

### Unreadable commands answered No (`unreadable-command` hook)

The plugin's `hooks/unreadable-command.sh` PermissionRequest hook (matcher `Bash`) spares you reading code at a permission prompt: when Claude Code is about to ask you to approve a command that nobody can judge at a glance, it answers No and tells the agent to write it again. It runs for the prompts of background agents too, and for safety-check prompts in bypass-permissions mode. A command that never prompts is never touched.

- **Refused:** code on the command line (`python3 -c`, `node -e`, `bash -c`, ...) of several lines, over 100 characters or with quotes of both kinds; a heredoc, here-string or pipe of text that feeds an interpreter, a remote shell or a database; a heredoc or multi-line text that writes a code file; `eval`; a `$( )` that names what is written or deleted, or that sits inside another one; more than 6 commands in one call; a command of over 400 characters outside quotes.
- **Left to you:** a short, plain command that needs your consent (a push, an install, a delete you can read), quoted messages, a commit message or a PR body by heredoc, a heredoc that only writes prose.
- **Never approves:** its only answer is No; anything else is silence.
- **Fails quiet:** missing `python3`, unreadable input or an analyzer error leaves the prompt as it was.
- **Off switch:** `CCXP_UNREADABLE_DENY=0` in the environment of the Claude Code process (on by default). Tests: `tests/unreadable_command_hook.bats`.
- **Scope:** the hook gets no warning text, so it judges the command itself: a prompt for a command these rules call readable still reaches you, and a script file is not opened.

### Secret guard (`secret-guard` hook)

The plugin's `hooks/secret-guard.sh` PreToolUse hook (matcher `Bash`, next to `rm-guard`) denies a Bash call whose command line carries a secret and tells the agent the safe form (stdin, `--token-file`, `op run`, `op inject`). The analysis is in `hooks/secret-guard.py`; the deny message masks any matched value to a few characters plus `...` and never echoes it.

- **Blocked rules:** `token-literal` (ghp_/github_pat_/xox*-/AKIA/private key/Slack webhook, `SECRET_NAME=<long literal>`), `cmdline-secret` (`--token <v>`, `--password <v>` outside quoted text, `mysql -pVALUE`, `password=<v>`, `curl -u user:pass`, `docker login -p`, `user:pass@` URL, `gh secret set --body`), `echo-secret` (echo/printf of a secret variable with no pipe or redirect), `env-dump` (bare `env`/`printenv`, `printenv SECRET_NAME`, `env | grep token`, `cat .env`), `set-x-secret` (`set -x`/`bash -x` and a secret variable in the same command line; narrower than the repo lint, which looks at a whole script).
- **Allowed:** `op run -- cmd`, `cmd <<< "$VAR"`, `echo "$VAR" | cmd`, `--token-file <path>`, `cat .env.tpl`, bare `-p` flags such as `mkdir -p`.
- **Rule ids** mirror the header of the hub repo's `scripts/lint-secret-handling.sh`; `tests/secret_guard_rules.bats` checks them against the vendored `tests/fixtures/lint-secret-handling.header` (refresh it by hand when the hub script's rule ids change).
- **Allow-list:** `.secret-guard-allow` at the git toplevel, honoured only when tracked and unmodified (the agent cannot write itself a pass), one `rule-id:command-glob:reason` per line (rule id up to the first colon, reason after the last, so the glob may contain colons; reason mandatory; glob matched against the whole command, `*` crosses spaces). Each hit is logged like an override.
- **Fails open:** missing `python3`, an analyzer error or unparsable input allows the call with one `secret-guard:` line on stderr.
- **Override:** set `CCXP_ALLOW_SECRETS=1` in the environment of the Claude Code process. The call is allowed and one line (UTC time and rule ids, never the command) is appended to `${CCXP_SECRET_GUARD_LOG:-$HOME/.claude/secret-guard-overrides.log}`.
- **Scope:** a backstop for the common paths on the command string, not a sandbox: a script file, a value read from a file you wrote, or an encoded value is not seen. Hooks load at session start. The `/check secrets` skill is the whole-diff counterpart before a PR.

### Environment guard (`env-guard` hook)

The plugin's `hooks/env-guard.sh` PreToolUse hook (matcher `Bash`, after `secret-guard`) denies a Bash call that would print the whole environment, where one token in it lands in a local transcript. It reuses `rm-guard`'s shell lexer and analyzer (`hooks/env-guard.py`), so a dump is found as a real command inside `&&`, `;`, `|`, `$( )`, backticks, `( )`, `bash -c '...'`, `eval`, `sudo`/`time`/`command` and heredocs fed to a shell. `secret-guard`'s `env-dump` rule covers the bare forms; this hook closes the gaps.

- **Blocked:** bare `export` (also `-p`, `-n`, `-f` with no names), `env`/`printenv` with no command or name (`env FOO=1`, `env -i`), `set` with no arguments, `declare`/`typeset`/`readonly` with no names (`declare -x`, `declare -p`), `compgen -v`/`-e`/`-A variable`, and reading `/proc/<pid>/environ` (`cat`, `tr`, `strings`, `< /proc/self/environ`).
- **Safe alternative (named in the deny message):** `[ -n "${VAR:-}" ] && echo set` to check one variable's presence.
- **Allowed:** `export FOO=bar`, `export FOO`, `env FOO=bar cmd`, `env -u X cmd`, `printenv HOME`, `declare -a arr`, `set -e`/`-euo pipefail`/`-x`/`--`, a dump piped straight into `wc`, `grep -q|-c|-l` or `cut -d= -f1`, and the words as data (quotes, comments, heredoc bodies no shell reads).
- **Fails open:** missing `python3`, an unparsable command or an analyzer error allows the call with one `env-guard:` line on stderr.
- **Override:** `CCXP_ALLOW_ENV_DUMP=1` in the environment of the Claude Code process. Tests: `tests/env_guard_hook.bats` (table-driven block and allow lists).
- **Scope:** a backstop for the common paths, not a sandbox: `python -c 'print(os.environ)'` or a script file that dumps still print; a dump with its output redirected (`env > file`) and here-strings (`bash <<< env`) are not analysed specially (the first is blocked, the second allowed).

### Terms hook (ccxp-agent acronym memory)

The plugin's `hooks/dop-hook.sh` (PreToolUse, matcher `Agent`) is the token throttle: `agent-pairing/scripts/usage-mode.sh` projects when the 5-hour DAY and 7-day WEEK limits run out and sets a mode (GREEN no cap, AMBER 1 job at a time, RED 0: no new job of any kind, no override; an owner cap `dop-gate.sh cap set <n>` lowers GREEN; AMBER whenever a window would run out before its reset), and the hook (with `job-launch.sh`) refuses a numbered job dispatch beyond it with `AMBER: 1 job at a time, queued`, `RED: no new jobs, queued` or `DOP cap <n>: queued`. A refused job is held, with its prompt, by `hud/scripts/ledger.sh queue add` (it survives a restart, is never counted as running) and the HUD shows `⏳ n` next to WORKING; the dispatcher `queue pop`s and dispatches it when a job finishes and the gate has a slot. The dispatcher always stays on opus (there is no model switching, so nothing to type with `/model`); jobs run on sonnet or haiku, never fable. The HUD shows the runout marker `$` and `mode 🟢 G|🟡 A|🔴 R`. Details and worked examples: `agent-pairing/model-picking.md`.

A job is started with one command, `agent-pairing/scripts/dispatch.sh`: gate, number, brief, context file, acceptance checks and ledger row in that order, and nothing registered when a part is missing. The owner's words reach the brief from stdin or a file (`--authz <file|->`), never as a shell argument. The same `Agent` hook refuses a numbered call of the dispatcher (or one whose prompt says it is that job) when the job has no ledger row, brief or checks (on by default; off: `CCXP_DISPATCH_GUARD=0`). `hooks/checks-guard.sh` (PreToolUse, `Read|Grep|Glob|Bash`) refuses a sub-agent's read of a job's acceptance checks; it stops an accident, not intent (off: `CCXP_CHECKS_GUARD=0`; `agent-pairing/delivery.md`).

The one exception is the local lane: `agent-pairing/scripts/local-job.py` runs a read-only lookup, extraction, batch of extractions or closed question about pictures on a local Ollama model (loopback only, fenced by `sandbox-exec`, macOS), in every mode and uncounted. `agent-pairing/scripts/scout.py` uses it for a script-checked reading list before a job (on where the lane is set up; `CCXP_SCOUT=0` turns it off). `agent-pairing/scripts/local-code.py` lets the local model write a small tested change in a throwaway copy, for one Claude job to review and merge several together (`CCXP_CODE=0` turns it off). See `agent-pairing/local-lane.md`.

The plugin's `hooks/terms-hook.sh` (UserPromptSubmit, read-only) tells the model which of your acronyms from `wtf.json` ("where to find", terms lowercase, several meanings per term are fine; a legacy `terms.json` is migrated on first use) or the repo's `.claude/rules/glossary.md` a prompt uses, and how to record one you just defined ("root cause analysis (RCA)"). It is silent unless a term matches. Details: `agent-pairing/terms.md`.

The plugin's `hooks/persona-check.sh` (SessionStart `startup` and UserPromptSubmit) keeps the installed `agents/ccxp-agent.md` in step with the plugin: after a `/plugin` update it runs the bundled `agent-pairing.sh update` once (timestamped `.bak` kept) and says so. There is no manual update command. Off switch: `CCXP_PERSONA_AUTO_REFRESH=0`. Details: `agent-pairing/SKILL.md`.

## Reference docs

Canonical cross-repo docs at this repo's root (peers, not skills) —
reference these from each consumer repo's `dev/guidelines.md` rather than
copying them per-repo:

- [`lifecycle.md`](lifecycle.md) — task lifecycle: status flow, ID format,
  blocking, creating/working/completing procedures.
- [`upgrades.md`](upgrades.md) — the upgrade, migration and deprecation
  process: one lifecycle, one registry (`dev/DEPRECATIONS.md`), the release
  gate and the owner checklist after `/plugin`.
- [`gotchas.md`](gotchas.md) — hard-won operational gotchas.
- [`glossary.md`](glossary.md) — canonical definitions of coined terms &
  acronyms (looked up by `/check docs`'s undefined-jargon check).
- [`engineering-standards.md`](engineering-standards.md) — the code/design
  quality bar (TDD, test-driven refactoring, shared-lib design, quality
  metrics); gated by `design-score`, measured by `quality-probe`.
- [`secrets-management.md`](secrets-management.md) — the generic half of a
  secrets-management policy (automation tiers, adding a new secret). Author
  your own account-structure and vault-map sections to match your org —
  this doc deliberately omits that org-specific half.

## Developing

Edits to `<skill>/SKILL.md` take effect immediately in every consumer
repo — it's a real checkout, not a read-only cache. When ready, commit +
push here; other machines pick up changes with `git pull`, or with
`/plugin update ccxp-skills` where the repo is installed as a plugin.

Run the bats suite through `.github/scripts/run-bats.sh tests/*.bats ...`
(needs GNU `parallel`). It picks a bounded `--jobs` count: locally
`min(cpus/2, RAM/768 MB, 4)`, on CI (`CI=true`) 4. Override with
`BATS_JOBS=<n>` (clamped to 4; `BATS_JOBS_FORCE=1` lifts the clamp).

CI runs all tests on every pull request and sums them up in one check,
`all-tests`; new and changed tests are also repeated under load. See
[`dev/docs/deterministic-tests.md`](dev/docs/deterministic-tests.md).

`.claude-plugin/plugin.json` declares `"skills": "."`, so the plugin's
skill root is the repo root rather than a `skills/` subdirectory. That is
deliberate: each skill sits beside the shared libs (`_gh/`, `_session/`,
`_taskid/`, `_ipm/`, `_docs/`, `_journal/`, `_queue/`) and reaches them through
`../_gh/...`-style relative references. Moving the skills under
`skills/` would break every one of those and the symlink installer with
them. `.claude-plugin/marketplace.json` makes the repo its own
single-plugin marketplace, which is why `/plugin marketplace add` takes
the repo slug directly.

## Adding a new skill

1. Create `<name>/SKILL.md` at the repo root with proper frontmatter
   (`name`, `description`, `argument-hint`)
2. Commit + push
3. Other machines: `git pull`, or `/plugin update ccxp-skills`

No manifest edit is needed — `"skills": "."` means any root directory
containing a `SKILL.md` is picked up automatically, by both install
paths. The frontmatter `name` is what the skill is invoked as, so keep it
equal to the directory name. Verify with `claude plugin validate .`, and
`claude plugin details ccxp-skills` once installed to see the component
inventory and its token cost.

## Skill scripts

If a skill needs helper scripts (bash, python, etc.), put them under
`<skill>/scripts/` and reference them from `SKILL.md` by a path relative
to this skill's own directory (the harness prints that directory as "Base
directory for this skill" when the skill loads — resolve against it, not
against whatever the consumer repo's cwd happens to be):

```bash
bash ../<name>/scripts/<script>.sh <args>
```

There is no absolute path that works under every install method — a
plugin-cache install's path is version-pinned and moves on every
`/plugin update`, and the script runs against an arbitrary consumer
repo's cwd, not this repo's. Scripts must:

- Discover the consumer repo from cwd via
  `gh repo view --json nameWithOwner --jq .nameWithOwner`
  — never hardcode `owner/repo`.
- Resolve sibling shared-lib scripts from *within* a script itself via
  `dirname "${BASH_SOURCE[0]}"`, never a hardcoded path — this is what
  makes the script's own invocations robust regardless of caller cwd
  (see `_taskid/in-this-repo.sh` for the pattern).
- Accept a `REPO` env var override for explicit targeting.
- Read shared config (e.g. `SLACK_WEBHOOK_URL`) from `~/.claude/.env`
  first, then `$(pwd)/.env`, with `ccxp_env_value` (`_session/profile-dir.sh`);
  never `source` a repo's `.env`, which would run it.

### `dev/EPICS/E*.md` / `dev/ROADMAP.md` format (local to each repo)

Every repo owns its own `dev/ROADMAP.md` and `dev/EPICS.md` — there is no
shared hub repo and no `ROADMAP_TARGET_REPO` config (T20261005-639913
retired that global variable; each file lives at the repo's own toplevel,
read and edited as plain local files). `/ipm` step 5b updates `dev/ROADMAP.md`
in place (creating it from `ipm/templates/ROADMAP.md` on first use);
`dev/EPICS.md` is human-authored, proposed/edited by `/retro` Phase 2b.

`ccxp/scripts/epic-status.sh` (T20260911-347027) reads the local
`dev/EPICS.md` to roll up epic-level progress into the daily `/ccxp` standup.
Per epic:

```markdown
### E1 — <title>
Goal: <one line — the standing goal this epic exists for>
Done when: <one line — the concrete completion condition>
Deadline: YYYY-MM-DD          # optional
- [T20260101-000001](../TODO/T20260101-000001-slug.md) — <title>   # link form
- T20260101-000002            # legacy plain form, still accepted
```

- One file per epic under `dev/EPICS/`; the legacy single `dev/EPICS.md` is still read when the directory is absent.
- Link paths are relative to `dev/EPICS/` and must follow the task file when it moves (close → `../JOURNAL/<date>-…`, park → `../PARKING/…`): `_taskid/epic-links.sh sync` does it, `lint` checks it.
- `/epic` (`epic/scripts/epic.sh`) is the operator surface over these files: `status` (read-only), `refresh` (sync + lint + propose missing members), `drive <E<n>>` (member tasks in epic-file order, one `/drive` each, failures summarized and skipped, final report by priority).

- No status rows in the file — status is always derived at standup time
  (from each task's own frontmatter + PR state), so the file can never drift
  out of sync with reality.
- `Deadline:` is optional; omit the line entirely when an epic has none.
- The bullet list is order-significant only for the "Leading" task tie-break
  (first-listed wins a rank tie) — otherwise unordered.
- This is the exact shape `tests/fixtures/epics/EPICS.md` exercises and
  `epic-status.sh`'s parser/render tests assert against — keep the two in
  sync rather than letting this doc drift from what the script actually
  parses.

## Shared helpers (`_<name>/`)

Helpers shared across skills live in leading-underscore directories at the
repo root (Claude Code only loads dirs containing `SKILL.md`, so these
stay invisible as skills). Current set:

- `_taskid/` — mint/resolve task IDs, blob-link URLs, orphaned-ref checks.
- `_gh/` — GitHub helpers (`fresh-base.sh`, `land.sh`, `ci-triage.sh`,
  `gh-app-token.sh`) and the Go source of `ccxp-gh` (`_gh/go/`). Skills and
  scripts call **bare `gh` and `git`**; the old bash forwarders and PATH shims are gone (T20261215-624512).
  - **Account selection (T20261020-231370):** the `ccxp-gh` binary, built and
    installed with `bash _gh/go/install.sh [--link-dir DIR]` (default
    `~/.local/bin/ccxp-gh`; override with `CCXP_GH_BIN`), picks the account
    with write access per repo. Link it as `gh` and `git` in a directory early
    on `PATH` (the owner uses `~/workspace/.bin`); argv[0] selects implicit
    mode, which acts only under `~/workspace` and passes through to the real
    tool elsewhere or on any picker failure. A `GH_TOKEN` you set is used as it
    is: no account is picked. `/migrate` offers the install
    (unit `7.17.0-ccxp-gh-install`); after a change of the source, run
    `install.sh` again.
  - **Without the binary** bare `gh`/`git` run as the real tools (no per-repo
    account switching; fine on a GitHub Actions runner, which uses `GH_TOKEN`).
- `_session/` — on-main task claim lock, Project V2 board mirror,
  PR-ownership resolution, reclaim sweep for dead claims. See
  `_session/README.md`.
- `_ipm/` — current-iteration lookup and `scheduled:` stamping.
- `_journal/` — journal-move helpers for closing a task.
- `_docs/` — the shared markdown-lint wrapper (`lint-docs.sh`) and
  doc-impact/freshness checks.
- `_repos/` — repo registry and matcher behind `/repo` (`repos.sh scan|list|paths|resolve|switch|active`; `active.sh` is the active-repo pointer);
  user-specific paths live only in the user's config dir. See
  `_repos/README.md`.

## Notes

- Skills live at the repo root; `README.md` and `.git/` are ignored by
  Claude Code (only directories containing `SKILL.md` are loaded).
- There is intentionally no per-repo customization mechanism — this pool
  is a union and every machine gets all of it. Revisit if the pool grows
  past ~50 skills or you need per-project pinning.

## Migration notes

- The skill `turnstile-spin` was removed in 11.0.0; use `cloudflare:turnstile-spin` from Cloudflare's official plugin (install commands under "Cloudflare developer platform" above). A copy the old skill saved into a project (`.claude/skills/`) is the project's own file and stays: delete or replace it there.
- `/ccxp-skills:update` was removed in the next release; use `/plugin`. The `ccxp-agent` persona refreshes automatically (`hooks/persona-check.sh`), so the `/agent-pairing update` subcommand was removed too (`/agent-pairing on|off|status` stay).
- The opt-in auto-update hook (`/update auto on|off|status`) was removed with it; use the marketplace auto-update toggle in `/plugin` or the `extraKnownMarketplaces.ccxp-skills.autoUpdate` settings key.
