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

## Decision (owner, 2026-12-18)

- Owner, in chat: "979 option A". Option A: a hub-started autopilot also walks the member repos' queues in pin order.
- This overrides the earlier recommendation of C; the design below is for A only.

| Option | Verdict | Why |
|---|---|---|
| A. Hub run walks member queues in pin order | **Chosen** | Owner's decision; design below |
| B. Hub run dispatches pinned member tasks only | Rejected | Needs the same per-repo `visit_log` and caps as A for less value; kept only as A's first implementation stage (config `hub_walk` = `pins`) |
| C. One autopilot per member repo | Rejected | Owner wants one hub-started run; N runs and N launches is the status quo the question was about |
| D. Keep as is | Rejected | Leaves the owner's question unanswered |

## Design for A

> Labels: **verified** = read in this repo on `main` (2026-12-18); **assumed** = reasoned, not run; **UNKNOWN** = open, with a proposed default.

### Model

- **Hub run**: a run bound to the hub repo H (binding unchanged: `autopilot/binding.md:11-13`).
  - State, config and history stay in H's data directory only (`autopilot/scripts/ap-data.sh:2-8`); nothing is written under a member's `ccxp-autopilot/` directory and no clone is written (verified header).
- **Hub detection**: H is a hub when its dispatch clone's `origin/<default>` carries `dev/HUB.md`.
  - The HUD uses the same test (`hud/scripts/hud-hub.sh:39-52`, verified).
  - The hub clone handed to `hub-pins.sh` is H's own freshly pulled dispatch clone, never the owner's clone. The env/config `hub` key (`autopilot-state.sh:913-922`) stays for member-started runs (assumed).
- **Opt-in**: new config key `hub_walk`: `0` off, `pins` pins only, `all` pins then every member's tiers.
  - Missing key = today's behaviour (verified: `_ap_config_spec` is the only key list, `autopilot-state.sh:1488-1491`).
  - Default UNKNOWN; proposed `pins` for a hub repo (bounded first step), `0` elsewhere.
- **Lap order** (`all`): hub pins in pin order across all members; then tier by tier (1 to 4); inside a tier H first, then the members in `## Members` order, each repo's tier list rotated by its own cursor.
  - Tier-major keeps `--urgent` meaning "tier 1 and 2 everywhere" (`autopilot/parallel.md:7`).
- **Member discovery**: `## Members` of H's HUB.md from `origin/<default>` (`task/scripts/todo-hub.sh` `hub-parse`, verified); H itself is skipped as a member (its work is the unqualified path).
  - The `_repos` registry is not needed: clone URLs come from H's origin URL with the `owner/repo` path swapped (assumed: one host and transport for all members).
- **Hub self-membership (open question 2): resolved, verified.**
  - The team hub's `dev/HUB.md` lists `Synx-Data-Labs/synxdb-team` (itself) under `## Members` (read through the GitHub contents API, 2026-12-18), so `hub-pins.sh <H> <H>` already prints H's own pins (`task/scripts/hub-pins.sh:43-59`).
  - A hub that does not list itself gets no own pins (d236 unchanged).

### Per-repo pieces

| Piece | Design | Cite / label |
|---|---|---|
| Qualified id | `<owner/repo lower-case>:T<id>` for a member task; H's own tasks stay bare (no migration, old files read unchanged), also when a hub pin names H itself (`next-visit` maps H's slug back to a bare id). `plan --fallback` and `classify` accept the qualified form too. `clone-of <id> [--slot N]` prints the root to pass to `task-ready.sh --root` | `ap-visit` `autopilot-state.sh:1086-1095`, `ap-probe-decision` `:1134-1141` reject non-ids; `ap-busy` `:567-580` silently drops one: all must accept the qualified form. Verified |
| Dispatch clone | One per (member, slot): `/tmp/autopilot-hub-<hub-key>-<member-key>-<hash8>[-s<N>]`, created lazily, kept across wakes (open question 5), removed at `off`. Not the member's own `ap-clone-path` (`:1381-1392`): that is the member's own run's clone and shares its `claimant_id` (machine + clone path hash, `_session/claimant-id.sh:103`, `_session/task_claim.sh:139-156`), so two runs would collide | path and id verified; namespace is the design |
| Claims | In the member repo, by `/drive ... --no-isolate` run from the member clone (`autopilot/dispatch-prompt.md:3`); `task-ready.sh <id> --root <member clone>` (`drive/scripts/task-ready.sh`, takes any root) | verified |
| Slots, ledger | `max_dop` and `reserved_slots` stay global; a slot entry gains `repo` (`slots` = `{"<n>": {task, since, repo?}}`, `parallel.md:49`); ledger label `autopilot cycle s<N> <repo-short>` (`parallel.md:35`) | additive, assumed |
| Per-repo cap | New keys `member_max_dop` (default 1: one cycle per member, so one clone per member in practice) and `member_cycle_cap` (proposed 16 per day); counters in state `members.<slug>.{cycles_today,busy}` | UNKNOWN defaults |
| Global caps | `daily_cycle_cap` and `daily_merge_cap` keep counting every cycle of every repo in H's state (`ap-cap` `:616`, `ap-record` `:800`) | verified unchanged |
| `visit_log` | Key = qualified id. Prune (`AP_JQ_VISIT_PRUNE` `:1038`) takes `$live` per repo and never prunes a repo whose clone could not be read (existing null-keeps rule, `_ap_live_ids` `:1029-1036`) | rule verified, extension assumed |
| `cursors` | Key `"<tier>"` for H (unchanged), `"<slug>#<tier>"` for a member; `_ap_cursor_set` `:885` and `_ap_rotate` `:896` take the key; `_ap_fresh` `:407-433` must carry `members` over `off`/`start` | carry list verified |
| `lap` | `visited` holds qualified ids; `progress` stays one global flag; `lap-end` still needs every slot free (`:1111-1133`) | verified |
| `next-visit` | Prints `T<id>` (H) or `<slug>:T<id>`; reads each member's `queue.md` from its clone; in-flight, visited and `target-repo:` rules apply per repo (`_ap_foreign` `:1011-1021` takes any root); a member at its cap or without a free per-repo slot is passed over for this call, so a full repo never makes the scan spin | `:1042-1084` verified; pass-over is design |
| Pin whose repo is full | Skipped this wake (not visited, nothing recorded), the next pin proceeds, the lap may end with it unvisited, it is tried again next wake (open question 3) | default |
| `probe-decision` | Unchanged apart from the qualified key (`:1134-1162`) | verified |

### Cross-cutting

- **binding.md one-run-per-repo**: unchanged for what is bound.
  - The hub run binds H only; member clones are never bound; `repos.sh switch` is unaffected (the gate reads only this session's record, `autopilot/binding.md:17`).
  - A member whose own autopilot state is `on` (read-only look at `<profile>/ccxp-autopilot/<member>/state.json`) is passed over (member state `owned`), so two runs never work one repo. Proposed default; UNKNOWN whether the owner wants both (claims would arbitrate, `autopilot/SKILL.md:143` "best-effort").
- **`hub-pins.sh` when H is the run's own repo**: one new mode, `hub-pins.sh --all <hub>`, prints `<member-slug><TAB><id>` per pin in pin order for every pin naming a `## Members` entry (full slug or unique short name; ambiguous or non-member skipped).
  - The per-member mode stays (`:43-59`); pins naming H use `--all` too, since H is a member of itself.
- **Profile and account boundary (open question 4)**: two rules exist today (verified).
  - `dev/guidelines.md:105` assumes one account for siblings.
  - The soft switch refuses another profile or account (`_repos/repos.sh:657-677`, `agent-pairing/scripts/repo-account.sh:1-14`), reading the repo's `.envrc`; a fresh `/tmp` clone has none, so that gate cannot read it.
  - Default: one account; a member the account cannot reach fails the clone or pull and is `failed` (below). No registry or owner-clone read.
  - UNKNOWN: also run `repo-account.sh` on a member's registry path when present (read-only); proposed: not until a mixed-account member exists.
- **Other-repo isolation**: members are touched only in fresh `/tmp` clones from the origin URL, never in the owner's clones, never by `cd` into one (`dev/guidelines.md` Multi-repo "Cross-repo work"; `drive/SKILL.md:118-119`), verified rule.
- **Failure isolation**: a new `member-sync <slug>` clones when missing, then `git pull --ff-only` under a timeout, and records `members.<slug>.{status ok|failed|owned, at, reason}`; it exits 0 on a member failure.
  - `next-visit` passes a non-`ok` member over and retries after `member_retry_minutes` (UNKNOWN, proposed 30).
  - A missing or unreadable member `queue.md` skips that member, never exit 3: exit 3 (`:1054`) stays for H's own queue, because only that makes `lap-end` unsafe (`parallel.md:21`).
- **Authorization text**: `ap-dispatch-prompt` hard-codes "for this repo only" (`:1399`); a member cycle names the member slug (`job-gates.sh --authz`).
  - The eligibility guardrail (`dispatch-prompt.md:5-22`) applies unchanged; the member's own CLAUDE.md and guidelines rule the cycle (`drive/SKILL.md:174-186`).
- **Report and HUD**: `report` adds one line per member (status, cycles today, reason) and `slot N: <slug>:T<id>`.
  - The AP cell gets a qualified `current_task` (`hud/scripts/hud-lib.sh:277-333` reads it as a string; assumed fine, needs a test); the hub cell is unchanged.
- **`off` and final report**: `_ap_off` (`:556-565`) prints a `clone <path>` line per member clone; `ap-done` (`:1434-1450`) scans each member clone's `dev/JOURNAL` additions since `started_at` and labels `Merged <slug>:T<id>`, all before the clones are removed (`SKILL.md:62`).
  - Clone cost (largest member, first-lap time): UNKNOWN, measure in the pins-only stage.
- **Versioning**: additive state keys and optional config keys, old files read as today: MINOR (`dev/guidelines.md` rubric), no `/migrate` unit (assumed; the first state test loads an old fixture to confirm). No version bump in this task.

## Open questions

| # | Question | Status |
|---|---|---|
| 1 | Drive other repos at all? | Resolved: yes, owner chose A |
| 2 | Hub lists itself under `## Members`? | Resolved, verified |
| 3 | Pin skipped when its repo is capped? | Resolved by default: skipped this wake, retried next |
| 4 | One account for all members? | Default yes (`guidelines.md:105`); mixed-account check UNKNOWN |
| 5 | Clone lifetime | Resolved by default: one per (member, slot), kept across wakes, removed at `off` |
| 6 | `hub_walk` default, `member_cycle_cap`, `member_retry_minutes`, skip a member whose own run is on, member clone size | UNKNOWN; proposed defaults above |

## Implementation sub-tasks (staged in `queue.md`, in this order)

- T20261218-198333: `hub-pins.sh --all`
- T20261218-423806: qualified task ids in the state commands
- T20261218-419896: member discovery, sync, clones, failure isolation
- T20261218-280305: `next-visit` walks pins across members (`hub_walk=pins`), with the per-repo `visit_log` prune
- T20261218-364467: per-member caps and slots
- T20261218-218958: tier walk for unpinned member tasks (`hub_walk=all`)
- T20261218-386037: `off`, final report, report and HUD across clones
- T20261218-275649: docs, dispatcher prose, dispatch prompt

## Done criteria

- [x] The owner picks A (recorded above).
- [x] Hub self-membership resolved (verified); account boundary decided by default.
- [x] The design names, per piece, the dispatch clone, claim location, order, slots and caps, `visit_log`, binding rule, guardrails and migration, each tied to a `file:line`.
- [x] Implementation tasks filed with BATS tests named; no code or version bump here.
- [ ] Owner confirms the UNKNOWN defaults (open question 6); then close this design task.

## Test plan

- Design review only: each claim above is checked against the cited lines; no test run is needed for this task.
