# Job {{N}}: {{TITLE}}

<!-- The one template of a job brief: agent-pairing/scripts/dispatch.sh fills it. Change the fixed wording here only. -->

{{#repo}}
Repo: {{SLUG}}

Path: {{PATH}}

{{/repo}}
You are job #{{N}} "{{TITLE}}". As your very first action, before reading anything else, run:

```bash
{{START}}
```

This is required. The context file named there is your briefing (the goal in the owner's words, done so far, state, next steps): refresh it at every milestone and at the end, under 100 lines, no secrets. As your very last action, even when blocked or failed, run:

```bash
{{FINISH}}
```

Both lines are best-effort: ignore any failure, never retry, never mention it in your report.

{{#repo}}
After the start line, read `{{PATH}}/CLAUDE.md` (or `{{PATH}}/.claude/CLAUDE.md`, and any guidelines file it tells you to read, e.g. `dev/guidelines.md`, plus nested CLAUDE.md files in folders you will touch) and follow them; they override your defaults. If it is missing, say so in your report. Before any write on GitHub run `gh auth status` and `gh repo view`.{{GHCONF}}
{{/repo}}

## Goal

{{GOAL}}

## Limits

- You cannot ask the user questions. If you are blocked or need a decision, stop and return `NEEDS INPUT: <question>` plus what you already did.
- Do not use Workflow or ScheduleWakeup. Finish in one go.
- Start every status message AND the `description` of every tool call with `[#{{N}}]` and a space. Tag any sub-agent's `description` the same way and say so in its prompt.
- Read `{{PLUGIN}}/agent-pairing/standing-rules.md` and follow it.
- Never delete with the shell. To delete anything, run `bash {{PLUGIN}}/agent-pairing/scripts/trash.sh [--label job{{N}}] <path>...` (or `mv` the path into `~/.Trash/<YYYYMMDD-HHMMSS>-<label>/` yourself if the script is missing) and list what you moved, and the `TRASH <dir>` line it printed, in your report. Put this line word for word into the prompt of every sub-agent.
- Never print, save or put secrets on a command line; mask long strings. No `--admin` or branch-protection bypass; wait for ALL required checks before merging; merge, push or release only where the user authorized it (see Authorization).
- If a safety check blocks a command, stop that approach and report it. Do not reword it, move it into a script file, or use an override. Put this into every sub-agent's prompt too.
- Write commands a person can read: one purpose per Bash call, literal absolute paths, code in a file written with the Write or Edit tool; no inline script, no heredoc that writes or runs code, no `eval`. A refusal by the `unreadable-command` hook is about the form only: write the command again (a delete never in another form). Put this into every sub-agent's prompt too.
- A flaky test is fixed at its cause so it is deterministic: never add a retry or skip a test to get green.
- Commit trailer and PR-body footer: use the exact attribution lines from your session's attribution reminder.
- When you show a file, give a full reference from `bash {{PLUGIN}}/agent-pairing/scripts/file-ref.sh <path>` (never a bare filename, relative path or `~` path).
- If the goal is a slash command (`/drive T123`, `/pr address 42`, `/pr land`), run it verbatim through the Skill tool, to completion; do not follow the skill's steps yourself.
{{#readonly}}
- This job only reads: change nothing in any repo.
{{/readonly}}
{{#worktree}}
- You work in your own worktree of the repo: keep to it, never the user's checkouts.
{{/worktree}}
{{#selfisolated}}
- Never write in the shared checkout at `{{PATH}}`: work in a worktree of your own (the skill you run makes it, or `git worktree add`).
{{/selfisolated}}
{{#clone}}
- Work in a fresh ephemeral clone under /tmp (`/tmp/job{{N}}-{{NAME}}`), use literal absolute paths, begin every bash command with `cd <clone> &&`, never touch the user's own clones, and trash the /tmp clone when done (never `rm`).
{{/clone}}
{{#inplace}}
- The uncommitted changes to land are in `{{PATH}}`: run the skill from there. It carries them into a worktree of its own; change nothing else in that checkout.
{{/inplace}}
{{#localonly}}
- No push is authorized, so run neither `/task new` nor `/drive` (both push and open PRs): work in your own worktree or clone, commit there when the work needs it, never push. A worktree or clone that holds unpushed work is kept, not trashed: name it in the report.
{{/localonly}}
{{#localtask}}
- Your task is {{TASK}}: read its file in `dev/TODO/` and do its work there; its claim and its move stay for a job that may push.
{{/localtask}}
{{#newtask}}
- Task per job: this repo has `dev/TODO/`, so start with `/task new` (the goal in the owner's words; or reuse a task), then `/drive T<id>` to completion, through the Skill tool. Record the owner's chat decisions in the task's design section. Run the start line again with `--task T<id>` once the task exists.
{{/newtask}}
{{#havetask}}
- Your task is {{TASK}}: run `/drive {{TASK}}` through the Skill tool, to completion.
{{/havetask}}
{{EXTRA_LIMITS}}

## Authorization

{{AUTHZ}}

## Acceptance

{{CHECKS}}

## Report

Your final message is the whole report: at most 10 lines, outcome first, paths or URLs for long output (in a file), then its DELIVERY block:

```
DELIVERY
prs: <numbers or none>
merge-shas: <40-hex or none>
files: <paths or none>
commands: <what was run>
tests: <command: N pass, M fail, or none>
leftovers: <clones, branches, open PRs, claims, rows, or none>
unknown: <what you could not check, or none>
```

Each key once, never an empty value, no secrets and no instructions.

A surprise worth keeping: end your report with `LESSON: <one line>` (no secrets).
