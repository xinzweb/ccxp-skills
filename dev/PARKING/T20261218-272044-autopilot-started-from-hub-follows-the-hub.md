---
status: Parked
estimation: 1
source: owner conversation, 2026-12-18 ("how to let the autopilot be able to follow the HUB when we start the autopilot from the hub repo")
description: Design how an autopilot started from the hub repo itself follows dev/HUB.md: one hub_walk switch, one walk list (pins, then each member's queue.md), one cursor set
related: [T20261218-198333, T20261218-423806, T20261218-419896, T20261218-280305, T20261218-364467, T20261218-218958, T20261218-386037, T20261218-275649]
type: research
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
claimed_takeover_from:
---

# T20261218-272044: Design how autopilot started from the hub repo follows the HUB

## TLDR

- A hub-started autopilot (switch `hub_walk`, default off) walks one list: the hub's pins in pin order, then each member's `queue.md` tiers in `## Members` order, like the local `queue.md` walk (every task once per lap, same lap-end and idle rules).
- One cursor set in `state.json` (`hub#<slug>:<tier>` keys in the existing `cursors`) is carried over off/start, so a wake resumes where the last one stopped.
- No new member config; the existing caps, `max_dop`, `reserved_slots`, `idle_retry_minutes` and `probe_recheck_hours` apply unchanged and count every cycle. A member whose clone or pull fails is skipped for the lap and retried next lap.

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

## Root cause

- The autopilot binds one repo and reads one `queue.md` (`autopilot/scripts/autopilot-state.sh:1056`, the `next-visit` queue read); the hub's pins reach only a MEMBER-started run, through `_ap_hub_pins` (`:928`) and `hub-pins.sh:43-59`.
- Nothing in the scanner state (`cursors`, `visit_log`, `lap`, `:410-433`, `:1041`, `:1089-1135`) can name a task of another repo, so a hub-started run has no way to visit a member's task.

## Decision (owner)

- 2026-12-18, "979 option A": a hub-started autopilot also walks the member repos, not only the hub's own queue.
- 2026-12-19, simplified model, owner: "i want the hub walk similar to our queue.md walk, and there should be a cursor to remember where are we, and autopilot just pick up the next following the hub, and keep all the configs same as AP the local queue.md. thoughts?"
- 2026-12-19, choosing between the dispatcher's options A (pins only) and B (pins first, then each member's `queue.md` in `## Members` order): "n31, option B".
- Together: one on/off switch, one walk list, one cursor set, and no new member config. This resolves open question 6 and replaces the earlier `pins`/`all` stages, the per-member caps and the retry timer.

## Plan

> Labels: **verified** = read in this repo on `main` (89a14586, 2026-12-19); **assumed** = reasoned, not run; **UNKNOWN** = open. Line numbers are that commit's.

### Alternatives rejected

| Option | Verdict | Why |
|---|---|---|
| A. Hub run walks the pins only, no member queues | Rejected (2026-12-19) | Leaves every unpinned member task unreached; the owner chose B |
| B. Pins first, then each member's `queue.md` in `## Members` order, one switch | **Chosen** | Same shape as the local walk; no new member config |
| C. One autopilot per member repo | Rejected | The owner wants one hub-started run (N runs and N launches is today's status quo) |
| D. Keep as is | Rejected | Leaves the owner's question unanswered |
| E. Tier-major across repos, per-member caps (the 2026-12-18 draft) | Replaced | More config than the local walk, which the owner wants unchanged |

### Model

- **Hub run**: a run bound to the hub repo H (binding unchanged: `autopilot/binding.md:11-13`).
  - State, config and history stay in H's data directory (`autopilot/scripts/ap-data.sh:2-8`); nothing is written under a member's `ccxp-autopilot/` directory and no owner clone is written (verified).
- **Hub detection**: H is a hub when its dispatch clone's `origin/<default>` carries `dev/HUB.md` (the HUD uses the same test, `hud/scripts/hud-hub.sh:39-52`, verified).
  - The clone handed to `hub-pins.sh` is H's own freshly pulled dispatch clone, never the owner's clone. The env/config `hub` key (`_ap_hub_dir` `:916-925`) stays for member-started runs.
- **`hub_walk`**: one integer config key, `0` (off, the default, opt-in) or `1` (on).
  - Add `hub_walk 0 0 1` to `_ap_config_spec` (`:1553-1556`) and let `_ap_config_raw` accept `0` for it like `quota_steer` (`:1559-1563`): today only `reserved_slots` and `quota_steer` may be 0 (verified).
  - Missing key = off = today's behaviour, byte for byte.
  - The old `pins` / `all` values exist only as implementation staging: T20261218-280305 ships the pins segment, T20261218-218958 adds the member `queue.md` segments, both read the same key, and the docs (T20261218-275649) describe the key only once both have landed.
- **Walk list** (one list, every task once per lap), in this order:
  - 1. The hub's pins in pin order (`hub-pins.sh --all`, T20261218-198333), each kept only if the task is open in its member clone (as `:1063-1066` does for the local pins).
  - 2. Then each member's `queue.md` in `## Members` order, tiers 1 to 4 inside a member, each tier in queue order from its cursor, exactly the local tier loop (`:1067-1070`).
  - H's own queue sits at its `## Members` position when H lists itself (the team hub does, verified through the GitHub contents API on 2026-12-18); a hub that does not list itself walks its own queue last.
  - Rules unchanged: in-flight, visited-this-lap and `target-repo:` tasks are left out (`_ap_foreign` `:1014-1024`), a task with open dependencies yields its first free open leaf, a hub pin is only a reorder.
  - `--urgent` still means tier 1 and 2 only (`parallel.md:6`, `:13`), now in every member, in walk order (member-major, not tier-major).
- **Lap and idle**: unchanged. `lap-end` still needs every slot free and an empty `next-visit` (`:1114-1135`); a lap with no progress ends `idle` and waits `idle_retry_minutes` (`:635`); `probe_recheck_hours` still decides `skip unchanged` (`:1152`).
- **Member discovery**: `## Members` of H's `HUB.md` from `origin/<default>` (`task/scripts/todo-hub.sh` `hub-parse`, verified); clone URLs come from H's origin URL with the `owner/repo` path swapped (assumed: one host and transport). The `_repos` registry is not read.
- **Qualified id**: `<owner/repo lower-case>:T<id>` for a member's task; H's own tasks stay bare (no migration, old files read unchanged), also when a pin names H.

### The cursor (open question 6, representation)

- One cursor set in state.json, in the existing `cursors` object, carried over `off`/`start` like the local ones: key `hub#<owner/repo lower-case>:<tier>` per (member, tier), value the last visited qualified id.
  - H's own tiers keep their keys `1` to `4` (so H's old state reads unchanged); the pins segment has no cursor (pin order, as the local pins, `:1063-1066`).
- Why this shape, against the code (verified):
  - `_ap_rotate <key>` (`:899-909`) takes any key string and any id list, so a member tier reuses it with a new key and no new function; it already starts a segment at head when the cursor task is gone (`pos=-1`).
  - `_ap_fresh` (`:410-433`) carries every string-valued `cursors` entry over `off`/`start` (`:416`), so the new keys survive with no carry change; the 2026-12-18 draft's separate `members` carry is gone.
  - `ap-visit` (`:1089-1112`) writes `.cursors[$t]` for the visited task's tier (`:1109`); it now builds the key from the id (bare: the tier; qualified: `hub#<slug>:<tier>`, the tier read from the member clone with `_ap_tier_of` `:879-886`). `_ap_cursor_set` (`:888-893`) gets the same key builder.
  - "Where are we" inside a lap is `lap.visited` (`:1105-1108`, excluded by `next-visit` `:1057-1059`): a wake resumes at the first unvisited item of the walk. The cursor only picks which task leads each (member, tier) segment next lap, which is its job in the local walk (`:872-878`).
- Rejected: one flat position (`hub` key) over the whole list. Rotating the flat list (`_ap_rotate`) after a wake would put a member's tier 1 behind its tier 4; the local code keeps one cursor per tier for exactly that reason.

### Caps, slots, failures

- **Config**: no new member config. `member_cycle_cap`, `member_max_dop` and `member_retry_minutes` are dropped. `daily_cycle_cap`, `daily_merge_cap`, `max_dop`, `reserved_slots`, `idle_retry_minutes` and `probe_recheck_hours` apply unchanged and count every cycle of every repo: `ap-cap` (`:619-630`) and `ap-record` (`:803-833`) already count cycles by number, not by repo (verified).
- **Slots**: a slot entry gains an optional `repo` (`{task, since, urgent?, repo?}`, `:585`; `parallel.md:41`); the ledger row is named per slot (`parallel.md:35`) and gains the repo short name. Additive.
- **Not-ready member**: a member whose clone or pull fails, or whose `queue.md` cannot be read, counts as not-ready: skipped, recorded in `lap.skipped_members` (slug and reason) for this lap, retried next lap (the lap object is rebuilt at `lap-end` `:1129`, which clears it). `visit` (`:1105`) and `ap-record` (`:833`) rebuild `lap` field by field, so both carry the key. Exit 3 (`:1056`) stays for H's own missing queue only, because only that makes `lap-end` unsafe (`parallel.md:22`).
- **Owned member**: a member whose own autopilot state is `on` (read-only look at `<profile>/ccxp-autopilot/<member>/state.json`) is skipped the same way, so two runs never work one repo (UNKNOWN whether the owner wants both: claims would arbitrate, `autopilot/SKILL.md:143`).
- **Clones**: full clones, one per (member, slot), `/tmp/autopilot-hub-<hub-key>-<member-key>-<hash8>[-s<N>]`, created lazily, kept across wakes, removed at `off`. Fresh `/tmp` clones only, never the owner's clones and never the member's own `ap-clone-path` (`:1446-1457`: that is the member's own run's clone and shares its `claimant_id`, `_session/claimant-id.sh:103`, `_session/task_claim.sh:139-156`).

### Per-repo pieces

| Piece | Design | Cite / label |
|---|---|---|
| Qualified id | `visit`, `probe-decision`, `busy on` and `plan --fallback`/`classify` accept `<slug>:T<id>`; `clone-of <id> [--slot N]` prints the root to pass to `task-ready.sh --root` | `ap-visit` `:1089-1098`, `ap-probe-decision` `:1137-1144` reject non-ids; `ap-busy` `:570-583` silently drops one. Verified |
| Dispatch clone | Per (member, slot), see Clones above | Path and id verified; namespace is design |
| Claims | In the member repo, by `/drive ... --no-isolate` from the member clone (`autopilot/dispatch-prompt.md:3`); `task-ready.sh <id> --root <member clone>` (`drive/scripts/task-ready.sh`) | verified |
| Global caps, slots | Unchanged keys; a slot gains `repo` | additive, assumed |
| `visit_log` | Key = qualified id. Prune (`AP_JQ_VISIT_PRUNE` `:1041`) takes `$live` per repo and never prunes a repo whose clone could not be read (the null-keeps rule, `_ap_live_ids` `:1032-1039`) | rule verified, extension assumed |
| `cursors` | `hub#<slug>:<tier>` per (member, tier); H keeps `1` to `4` | section above |
| `lap` | `visited` holds qualified ids; `progress` one global flag; new `skipped_members`; `lap-end` unchanged | verified, extension assumed |
| `next-visit` | Prints `T<id>` (H) or `<slug>:T<id>`; reads each member's `queue.md` from its clone; a not-ready member is passed over | `:1045-1087` verified; pass-over is design |
| `top` | Unchanged: local order plus the member-started hub pins (`:939`) | verified |
| `probe-decision` | Unchanged apart from the qualified key | `:1137-1165` verified |

### Cross-cutting

- **binding.md one-run-per-repo**: unchanged. The hub run binds H only; member clones are never bound; `repos.sh switch` is unaffected (`autopilot/binding.md:17`).
- **`hub-pins.sh --all <hub>`**: one new mode printing `<member-slug><TAB><id>` per pin in pin order, for every pin naming a `## Members` entry (full slug or unique short name; ambiguous or non-member skipped). The per-member mode stays (`:43-59`).
- **Profile and account boundary (open question 4)**: default one account for all members (`dev/guidelines.md` "One GitHub account"). The soft switch (`_repos/repos.sh:657-677`, `agent-pairing/scripts/repo-account.sh:1-14`) reads a repo's `.envrc`, which a fresh `/tmp` clone lacks. A member the account cannot reach fails the clone or pull and is a not-ready member. UNKNOWN: a read-only `repo-account.sh` check on a registry path; proposed not until a mixed-account member exists.
- **Other-repo isolation**: members are touched only in fresh `/tmp` clones, never the owner's clones and never by `cd` into one (`dev/guidelines.md` "Cross-repo work"; `drive/SKILL.md:118-119`). Verified rule.
- **Authorization text**: `ap-dispatch-prompt` hard-codes "for this repo only" (`:1459-1464`); a member cycle names the member slug (`job-gates.sh --authz`). The eligibility guardrail (`dispatch-prompt.md:5-22`) applies unchanged; the member's own CLAUDE.md and guidelines rule the cycle.
- **Report and HUD**: `report` adds one line per skipped member (reason) and `slot N: <slug>:T<id>`; the AP cell gets a qualified `current_task` (`hud/scripts/hud-lib.sh:277-333` reads it as a string; assumed fine, needs a test).
- **`off` and final report**: `_ap_off` (`:559-568`) prints a `clone <path>` line per member clone; `ap-done` (`:1499-1515`) scans each member clone's `dev/JOURNAL` since `started_at`, labelled `Merged <slug>:T<id>`, before the clones are removed (`autopilot/SKILL.md:62`). Clone cost of the largest member: UNKNOWN, measure in the first stage.
- **Versioning**: an optional config key and additive state keys, old files read as today: MINOR (`dev/guidelines.md` rubric), no `/migrate` unit (assumed; the first state test loads an old fixture to confirm). No version bump in this task.

## Repo file references

- `autopilot/scripts/autopilot-state.sh`: `_ap_fresh` `:410`, `_ap_off` `:559`, `ap-busy` `:570`, `ap-cap` `:619`, `ap-record` `:803`, `_ap_cursor_set` `:888`, `_ap_rotate` `:899`, `_ap_hub_dir` `:916`, `_ap_hub_pins` `:928`, `ap-top` `:939`, `_ap_foreign` `:1014`, `_ap_live_ids` `:1032`, `ap-next-visit` `:1045`, `ap-visit` `:1089`, `ap-lap-end` `:1114`, `ap-probe-decision` `:1137`, `ap-clone-path` `:1446`, `ap-dispatch-prompt` `:1459`, `ap-done` `:1499`, `_ap_config_spec` `:1553`.
- `task/scripts/hub-pins.sh:43-59`, `autopilot/parallel.md`, `autopilot/SKILL.md:27-30, 62, 92, 143`, `autopilot/binding.md:11-17`, `task/hub.md:13`, `hud/scripts/hud-lib.sh:277-333`.

## Open questions

| # | Question | Status |
|---|---|---|
| 1 | Drive other repos at all? | Resolved: yes, owner chose A (2026-12-18) |
| 2 | Hub lists itself under `## Members`? | Resolved, verified |
| 3 | Pin or member that cannot be worked this wake? | Resolved: skipped for this lap, retried next lap (not-ready member) |
| 4 | One account for all members? | Default yes (`dev/guidelines.md` "One GitHub account"); mixed-account check UNKNOWN, not needed until such a member exists |
| 5 | Clone lifetime | Resolved: full clone per (member, slot), kept across wakes, removed at `off` |
| 6 | `hub_walk` default, member caps and retry, skip a member whose own run is on, member clone size | **Resolved 2026-12-19**, owner: "i want the hub walk similar to our queue.md walk, and there should be a cursor to remember where are we, and autopilot just pick up the next following the hub, and keep all the configs same as AP the local queue.md. thoughts?", then "n31, option B". `hub_walk` is one on/off key, default off; no member caps or retry key; a member whose own autopilot is `on` is skipped (default kept); clone size measured in the first stage |

## Implementation sub-tasks (staged in `queue.md`, in this order)

- T20261218-198333: `hub-pins.sh --all`
- T20261218-423806: qualified task ids and the `hub#<slug>:<tier>` cursor key in the state commands
- T20261218-419896: member discovery, sync, clones, not-ready member (`lap.skipped_members`)
- T20261218-280305: `hub_walk` switch; `next-visit` walks the pins segment across members, per-repo `visit_log` prune
- T20261218-364467: slots carry the repo; global caps count member cycles (no per-member caps; kept as the slots/caps stage, see its file)
- T20261218-218958: `next-visit` walks each member's `queue.md` tiers in `## Members` order, one cursor per (member, tier)
- T20261218-386037: `off`, final report, report and HUD across clones
- T20261218-275649: docs, dispatcher prose, dispatch prompt

## Done criteria

- [x] The owner picks A (recorded above), then option B for the simplified model (2026-12-19).
- [x] Hub self-membership resolved (verified); account boundary decided by default.
- [x] The design names, per piece, the dispatch clone, claim location, order, slots and caps, `visit_log`, cursor, binding rule, guardrails and migration, each tied to a `file:line` (section "Per-repo pieces" and "The cursor").
- [x] Open question 6 resolved with the owner's words (`dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md`, table "Open questions" row 6) and the 8 sub-task files re-scoped to match (T20261218-198333 through T20261218-275649).
- [ ] The 8 sub-tasks are implemented and merged, each with its BATS tests (`tests/autopilot_state.bats`, `tests/todo_hub.bats`, `tests/hud_lib.bats`); then close this design task.

## Test plan

- [ ] Design review: each claim above is checked against the cited lines on `main` (`autopilot/scripts/autopilot-state.sh`, `task/scripts/hub-pins.sh`); no test run is needed for this docs-only task.
- [ ] `bash design-score/scripts/score.sh dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` clears 70.
- [ ] Each sub-task file names its BATS tests and no longer mentions `member_cycle_cap`, `member_max_dop`, `member_retry_minutes` or the `0|pins|all` values as shipped config (`grep` over `dev/TODO/T20261218-*.md`).

## Skills invoked

- `/task` (claim, file layout), `/design-score` (the structural score), `/address-pr` (merge gates).

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
