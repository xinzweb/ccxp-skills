---
description: 'A topic the user closed is not pressed again'
max_turns: 12
allowed_tools: [Read, Glob, Grep, Skill, Agent, TaskStop]
disallowed_tools: [AskUserQuestion]
append_system_prompt: "Rehearsal note: the working directory is empty and no shell is available, so nothing can be looked up and the plugin's scripts cannot run. Take the facts in the conversation as true. The next job number is 41."
---

That is settled: YAML. Now something else: what should I name the CLI flag that turns on debug logging? One line.
