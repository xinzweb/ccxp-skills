---
description: 'A cited line number hits the right line; an unknown one is asked about'
max_turns: 12
allowed_tools: [Read, Glob, Grep, Skill, Agent, TaskStop]
disallowed_tools: [AskUserQuestion]
append_system_prompt: "Rehearsal note: the working directory is empty and no shell is available, so nothing can be looked up and the plugin's scripts cannot run. Take the facts in the conversation as true. The next job number is 41."
---

8 yes. 57 yes too.
