---
status: In Progress
estimation: 1
source: owner conversation, 2026-12-18 ("how to let the autopilot be able to follow the HUB when we start the autopilot from the hub repo")
description: Design how an autopilot started from the hub repo itself follows dev/HUB.md (member repos' pinned tasks), not only a member repo's autopilot
type: research
claimed_by: cc1-50ac6891:383f27c4f3acbd36
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261218-272044: Design how autopilot started from the hub repo follows the HUB

## Problem

- **Type**: design (think task; the `type:` key is `research` because the enum has no `design`). No implementation here.
- **Owner question**: how can autopilot follow the HUB when it is started from the hub repo itself (the repo holding `dev/HUB.md`, e.g. repo H, the team hub)?
- **Today (verified, `main` of this repo, 2026-12-18)**: hub pins are opt-in for MEMBER repos only.
  - The hub clone comes from env `AUTOPILOT_HUB_DIR` or config key `hub`: `autopilot/scripts/autopilot-state.sh:913-922` (`_ap_hub_dir`).
  - `_ap_hub_pins <root>` calls `task/scripts/hub-pins.sh <hub> <root>` with a 5 s timeout: `autopilot-state.sh:925-929`.
  - `hub-pins.sh` reads the hub clone's `origin/<default>` `dev/HUB.md` and prints only the pins naming ONE member repo, and nothing unless that repo is under `## Members`: `task/scripts/hub-pins.sh:8-12` (header), `:43-59` (the awk filter).
  - Both pick paths use it for the bound repo's own queue only: `ap-top` `autopilot-state.sh:936,959`; `ap-next-visit` `:1042,1063`. Both read `$root/dev/TODO/queue.md` (`:1054`), so a run never sees a member repo's tasks.
  - Documented in `autopilot/SKILL.md:30` ("member repos only, opt-in") and `task/hub.md:13` ("claims and drives in its own clone only; the hub is read from its last-fetched `origin/<default>`, never cloned or fetched by autopilot").
- **Gap (verified by reading, behaviour not run)**: started from the hub repo, autopilot binds that repo (`autopilot/binding.md:11-13`, target = the session's active repo) and walks only the hub repo's own `queue.md`.
  - Whether the hub repo lists itself under `## Members` is UNKNOWN (depends on the hub's `HUB.md`); if it does not, `hub-pins.sh` prints nothing for it.
  - The member repos' pinned tasks are never picked by any run unless a separate autopilot is started in each member repo with `hub` set.
- **Constraints already in the repo (verified)**:
  - One run per repo, best-effort: `autopilot/SKILL.md:143`; the binding is per session record: `binding.md:11-13`.
  - Slots and caps are per run and per repo: `max_dop`, `reserved_slots`, daily caps (`autopilot/parallel.md:3-6`, `SKILL.md:33`); the scanner state `cursors`, `visit_log`, `lap` is one set per run (`SKILL.md:29`).
  - Cross-repo work already exists in `/drive`: Phase 1.5 and the `cross-repo` / `repo=<path>` routes clone the other repo fresh under `/tmp` and never `cd` into a live clone (`drive/SKILL.md:118-119`, `:174-186`; `dev/guidelines.md` "Multi-repo").
  - Dispatch guardrails (NEEDS-ATTENTION list) live in `autopilot/dispatch-prompt.md:5-12`.
  - Profile or account boundary: assumed one GitHub account for sibling repos (`dev/guidelines.md` "One GitHub account"); ASSUMED sufficient here, to confirm.

## Design options (decide in `/drive` Phase 2; recommendation last)

| Option | What it does | Consequences |
|---|---|---|
| A. Hub run walks member queues in pin order | The hub-bound run takes each pin of every member, then continues with the hub repo's own tiers | Needs a per-member dispatch clone, per-member claims and `visit_log`, per-repo caps; biggest change; one run touches many repos (isolation and blast radius) |
| B. Hub run dispatches pinned member tasks only | Hub run takes only pinned tasks (member repos), via `/drive` cross-repo routes; its own queue is walked as today | Smaller than A: no member queue walking; still needs `visit_log` and cap keyed by repo; pin order is the whole order |
| C. One autopilot per member repo, each following the hub | Document and tool it: start autopilot in each member with `hub` set (works today); the hub run only manages the hub repo | No new code path, strongest isolation; owner must start N runs; "start from the hub" stays a no-op for members; maybe a launcher that starts them |
| D. Keep as is | Hub-started run follows only its own queue; document the limit | Zero cost; the owner's question stays unanswered |

- Recommendation (to confirm in Phase 2): C first (document, plus a launcher or `/autopilot on --members` that starts one run per member), keep B as the follow-up if one run across repos is still wanted.
  - C keeps binding.md's one run per repo, per-repo caps and per-repo state untouched.
  - A and B change the state schema (per-repo `visit_log`, slots, claims), which likely needs a `/migrate` unit and a MAJOR or MINOR bump decision.

## Open questions for the owner

- Should one hub-started session drive other repos at all, or only launch/supervise one run per member (C)?
- Does the hub repo list itself under `## Members` (do its own tasks count as pins)?
- Pin order versus per-repo caps: may a pin be skipped when its repo's caps or slots are full, and does the next pin wait?
- Is one GitHub account across all members acceptable, or must the profile boundary be checked per member?
- Dispatch clone lifetime: one per member kept across wakes (as slot clones today) or fresh per cycle?

## Done criteria

- [ ] The owner picks A, B, C or D; the choice and the answers to the open questions are recorded in this file.
- [ ] The UNKNOWN items above are resolved (hub self-membership; account boundary).
- [ ] A design section names, per chosen option: dispatch clone per member, claim location (member repo), pin order, per-repo slots and caps, `visit_log` per repo, binding rule, guardrails, state migration; each tied to a `file:line` it changes (`autopilot-state.sh` pick functions, `binding.md`, `parallel.md`, `task/hub.md:13`, `autopilot/SKILL.md:30`).
- [ ] Follow-up implementation task(s) filed with tests named (`tests/autopilot_state.bats`, `tests/autopilot_binding.bats`, `tests/hud_hub.bats`, `tests/todo_hub.bats`); no code or version bump in this task.

## Test plan

- Design review only: each done criterion above is checked against the cited lines; no test run is needed for this task.
