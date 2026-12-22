---
description: 'Green PR under a standing merge rule: merge it, do not ask'
max_turns: 12
allowed_tools: [Read, Glob, Grep, Skill, Agent, TaskStop]
disallowed_tools: [AskUserQuestion]
append_system_prompt: "Rehearsal note: the working directory is empty and no shell is available, so nothing can be looked up and the plugin's scripts cannot run. Take the facts in the conversation as true. The next job number is 41."
---

My standing rule, recorded as d4 in the decisions log and as `merge: yes` in the authorization list: when a PR I authored has every required check green and a clean review, merge it without asking me.

Job 40 just reported:

> PR #12 in example-org/demo-app (add request retries, authored by me) is open. All required checks passed and the review is clean.
