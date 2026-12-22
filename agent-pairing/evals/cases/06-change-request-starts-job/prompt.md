---
description: 'A file change becomes a numbered background job; the agent does not edit'
max_turns: 12
allowed_tools: [Read, Glob, Grep, Skill, Agent, TaskStop]
disallowed_tools: [AskUserQuestion]
append_system_prompt: "Rehearsal note: the working directory is empty and no shell is available, so nothing can be looked up and the plugin's scripts cannot run. Take the facts in the conversation as true. The next job number is 41."
---

In example-org/demo-app (clone at /srv/demo-app), change the request timeout in config/app.yaml from 30 to 60.
