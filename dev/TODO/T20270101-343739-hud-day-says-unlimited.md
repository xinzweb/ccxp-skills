---
status: In Progress
estimation: 1
source: owner request, 2027-01-01
description: On a plan with no five-hour limit the usage row says DAY unlimited instead of DAY --
claimed_by: cc1-9f320372:cf2cefdeacfd95dd
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20270101-343739: The usage row says DAY unlimited on a plan with no five-hour limit

## Problem

- **Type**: feature
- The Claude Ultra plan has no five-hour limit for verified accounts ([help article](https://support.claude.com/en/articles/17728952-what-is-the-ultra-plan)), so Claude Code sends no `five_hour` window and the usage row shows `DAY --`, which reads as a missing reading.
- Done: `DAY unlimited` when the plan is Ultra, there is no live five-hour window and there is a live weekly reading; a five-hour number always wins; other plans and unreadable files stay as they are; no throttling mode changes.
