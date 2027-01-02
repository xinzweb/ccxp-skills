# Terminal bell

ccxp rings the terminal bell so you can look away. On by default. **Off switch: `CCXP_BELL=0`** (in the environment of Claude Code, for example the `env` block of `settings.json`).

## What rings when

| When | Bells |
|---|---|
| A quick answer (your own turn, under 60 s) that asks you nothing | none |
| A quick answer that ends with a question to you | two |
| Your turn took 60 s or longer | one |
| A background job finished and Claude answered it | one |
| You must decide: a long or job turn, or a wake, ends asking you something new or with a new item waiting on you (`Next:`, a thread waiting on you) | two |
| Claude Code itself waits for you: a permission prompt, `AskUserQuestion`, an MCP form, also in a quick turn | two |
| A quick wake that asks you nothing new: `[idle-wake]`, `/autopilot on`, a scheduled prompt (a `/loop` tick, also a one-off reminder), the idle watcher, a bus note | none |
| A wake that worked 60 s or longer | one |
| Headless (`claude -p`, the SDK, the local lane), detached `claude --bg` jobs, a sub-agent's own answers | none |
| Anything from 23:00 to 07:00 local time, dialogs included | none |

- **Night**: by the clock of the machine that runs Claude Code. A question or a waiting item that did not ring, at night or because of the limit below, rings when a later answer shows it again.
- **At most one signal a minute** in one session: a finished turn or job is silent when a bell rang in the last 60 s. "Needed" wins: two bells still follow one, but a second question within a minute of two bells does not ring. A dialog always rings (Claude Code is blocked until you answer it).
- **Seconds**: `CCXP_BELL_SECONDS` (default 60) is what counts as a quick answer.
- **Two bells** are sent about half a second apart, so that they sound as two.
- **A question to you** (`hooks/bell.jq`): the last line ends with `?` or `？`, or a sentence near the end asks you ("Should I ...?", "需要我...吗？"). Not counted: courtesy ("Anything else?"), text in double quotes, inline code or code blocks, the standing lists under the reply. The first `Next:` list a session shows is its starting point, not news. When in doubt it is not two bells.
- **One event, one ring**: a repeated Stop is silent, and a wake does not ring again for the same question.
- **Permission prompts and dialogs** ring when Claude Code says it is waiting: about six seconds after you last typed. A prompt asked for a sub-agent rings too. The turn's clock starts again when the prompt is shown, so your own turn that ends less than 60 s later rings no more: you were just there.

## No macOS notification

A notification sent by a script would appear on the machine that runs Claude Code, not on the one you sit at. The bell travels with the terminal, and your terminal can turn it into a banner.

## Terminal settings

- **tmux**: `set -g bell-action any` (a bell from any window reaches you) and `set -g visual-bell off` (a sound, not a message).
- **iTerm2**: Settings, Profiles, Terminal: "Silence bell" off; under notifications, turn on the alert for bells to get a banner.
- **mosh** passes the bell through.
- **Test your terminal**: run `printf '\a'` in an ordinary shell. Not with `!` inside Claude Code, which catches the output.
- Claude Code's own `terminal_bell` notification channel rings about a minute after an answer: with it on you hear that one too.

## How it works

- `hooks/bell.sh start` (UserPromptSubmit) notes when the turn began and why; `ring` and `again` (Stop, Notification) return `{"terminalSequence": "\u0007"}`, which Claude Code (2.1.141 or later) writes to the terminal.
- State: `<profile>/state/bell/<session>.json`, mode 600, numbers and checksums only, removed after 7 days.
- Needs `jq`. Anything missing or broken means silence.
