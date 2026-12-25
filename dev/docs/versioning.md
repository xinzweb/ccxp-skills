# ccxp-skills Versioning Scheme

How this repo numbers its releases (the "bacver" scheme: a version number tells a caller whether an update can break them).

## Core idea

- **MAJOR means breaking, and only breaking.** Nothing else earns a MAJOR bump.
- **One version per repo**, not per skill: the whole plugin ships under one number (`.claude-plugin/plugin.json`).
- **Every change is judged from the caller's view** (a user or a script):
  - Test: does something a caller already relies on stop working or disappear?
  - Yes: breaking, so MAJOR. No: not breaking.

## Levels

| Level | Trigger | Caller impact |
|-------|---------|----------------|
| **PATCH** (x.y.Z) | Fixes with no visible change | None beyond correctness |
| **MINOR** (x.Y.z) | New skills, commands, flags or optional config keys; changed behaviour of an existing skill; new or changed information shown | Old invocations and files keep working; callers may see something new or different |
| **MAJOR** (X.y.z) | Anything that breaks what a caller already relies on (see below) | What a caller relied on stops working or disappears |

## What is breaking (MAJOR)

- **Taking away a feature**: a mode, capability or behaviour a caller could use is gone.
  - Example: dropping solo-repo mode is MAJOR, not MINOR (shipped as 9.6.0 by mistake).
- **A published skill or command renamed or removed.**
  - Example: renaming an agent persona changes its `claude --agent <name>` invocation and breaks old scripts and aliases.
- **A flag, subcommand or optional config key removed.**
- **An on-disk config or state file schema changed** so old files or readers break (ships a `/migrate` unit).
- **Information removed from the UI** (HUD, reports): a caller may read or parse it.
  - One exception: a HUD row or report shortened at the owner's own request is MINOR. The release notes list what is no longer shown.

## What is not breaking

- **Adding a command**, skill, flag or optional config key.
- **Changing the behaviour of an existing skill** while old invocations keep working.
- **Adding or changing information in the UI**; removing it is breaking, except for a row shortened at the owner's own request (above).

These are MINOR when the caller sees something new or different, and PATCH when nothing visible changes.

## New features and their off switch

- A new feature ships **on by default**, with one switch that turns it off (MINOR). A feature that needs a set-up is on where that set-up exists.
- The same PR adds a row for the switch to `dev/DEPRECATIONS.md`, with its removal task.
- When the feature gave no trouble, a later release removes the switch. That is **always MAJOR**: a caller may have it set.

## Batches

- Classify each change since the last tag, then bump to the **most severe level found** (most-severe-wins).
- One breaking change anywhere makes the whole plugin MAJOR, even if the rest is PATCH or MINOR.

## Later: the published page

- Once the bacver page is published, this doc and `dev/guidelines.md` should refer to that page instead of restating the scheme.
- Until then this doc is the reference; the swap is a one-line pointer change.
