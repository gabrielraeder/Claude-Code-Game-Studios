# Story 051: Castle: laps, ranking and respawn

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress -- part 2 (2026-12-10): respawn (AC2) and finish (AC5) after the owner decisions; Castle parts still wait on story 042
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-10

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: Course Data AC10 to AC16 on Castle Circuit; ADR-0004 Migration Plan step 3 (Lap & Position and Fall & Respawn on `CourseProgress`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted); ADR-0001: Simulation Conventions and Code Layout (Accepted)
**ADR Decision Summary**:
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.
- ADR-0001: Godot Y-up, -Z forward, metres; the synced race time is authoritative and the 60 Hz tick follows it with a defined catch-up policy; a fixed step order and one seeded random stream per consumer; our own interpolation with a teleport flag; mirror mode is a proper reflection at track load; the frozen 2.5D game lives in `src/legacy/`, shared data classes in `src/data/`, new code in new folders.

**ADR Version**: ADR-0004 2026-11-22; ADR-0001 2026-11-21

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7). Tick settings are pinned (`physics_ticks_per_second=60`, `max_physics_steps_per_frame=8`, `physics_interpolation=false`). Since 4.4 every script has a `.uid` sidecar. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Laps.** An autopilot on Castle Circuit for 3 laps gets `lap` 1, 2, 3, 4, `rejected_crossings = 0` and non-decreasing `distance`; each shortcut driven by a scripted line counts the lap with continuous `distance`; a scripted infield cut earns no lap (`crossing_rejected = true`) (Course Data AC10, AC11, AC12).
- [ ] **Respawn.** Driving off each open edge respawns at the respawn of the last safe gate with `lap` unchanged and `distance` not greater than before; a failed speed-gated jump, where the track has one, respawns on main; the respawn sets the teleport flag (Course Data AC14, AC15; ADR-0001 §8).
- [ ] **Mirror.** The mirrored Castle Circuit passes AC10-AC12 on the mirrored line, and the cached `CourseData` is byte-for-byte unchanged afterwards (Course Data AC16).
- [ ] **Ranking in race.** `RaceRanking` (story 033) orders the 12 karts every tick, and the race-logic stage stays inside 0.15 ms p95 (`architecture.md`).
- [ ] **Finish.** *(Added 2026-12-10, scope change under owner delegation; owner decision Q5: 4 laps, POC-style finish.)* With `configure_laps(4)`, a kart crossing the line to complete lap 4 gets a `finish_tick` in `lap_state()`, its driver input is cleared from the next tick and it coasts to a stop under the normal coast drag; bots stop driving; finished karts rank by finish tick ahead of every unfinished kart, same-tick finishes by slot (Lap & Position GDD; ADR-0004 s5 v3.5; ADR-0007 v2.2). The race-end timer and results screen stay with story 057.

---

## Implementation Notes

- Lap & Position and Fall & Respawn are Feature-layer modules reading `CourseProgress`; neither reads the spline.
- From story 021 (owner decision 2026-12-04): the platform carry window is `p_t - SIM_DT` (`kart_body.cpp` `carry_on_platform`). A kart held (`hold(slot_mask)`) or frozen on a moving platform for N ticks is carried only one tick of platform motion when released. When hold / freeze lands here, store the last evaluated pose time and carry from it, with a test.
- From story 032 (2026-12-05, LP review L5/L9): after a respawn behind the line (the gate-0 wrapped respawn), the next forward line crossing is refused and `invalid_wraps` / `rejected_crossings` increment; Lap & Position must not show it as a cheat event. The native grid packs origins only (`CourseRuntime.init_grid_progress`), so a grid kart's heading comes from `CourseData.grid_pose`.
- From story 033: ranking is the native class `KartRanking` (not `RaceRanking` � the legacy `class_name` clash).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 057: HUD display of laps and ranking.

---

## Files

*Files this story changed (/dev-story).*

- `native/src/race/race_sim.cpp`, `native/src/race/race_sim.h`: stage 7 laps and ranking (`hook_laps_and_ranking`), the >12-slot course refusal, `debug_course_progress` (debug DLL only)
- `native/src/race/race_layout.h`: PROG_LAP / PROG_RANK comments (revise: PROG_LAP is the ranking lap)
- Revise (reviews LP/QL/engine): `race_sim.cpp` remote slots' lap and distance from their drawn-pose CourseProgress, >12 message from MAX_RANKED; the suite, `race_autopilot.gd` (per-track PROFILES) and `tools/bench_race_stage7.gd` (stage 3 + stage 7 upper bound, DLL hash)
- `tests/integration/race/castle_laps_respawn_test.gd` (new), `tests/integration/race/race_autopilot.gd` (new, test tool)
- `tests/unit/race/race_sim_factory_test.gd`: unbuilt refusal case for `debug_course_progress`
- `tools/bench_race_stage7.gd` (new, stage-7 benchmark)
- `production/qa/evidence/core-rebuild-story-051/`
- Not written (coordinator decision 2): `src/gameplay/race/lap_and_position.gd`, `src/gameplay/respawn/fall_and_respawn.gd`

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/race/castle_laps_respawn_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-051/`
**Status**: Created: suite `tests/integration/race/castle_laps_respawn_test.gd` (15 cases: 8 run and pass on the debug DLL, 7 skip visibly as OPEN parts); evidence `production/qa/evidence/core-rebuild-story-051/` (README.md; the review revise in `revise/`). Partial: test track only (story 050 D1); AC2 respawn, AC11/AC12 and their mirrored parts OPEN.

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`
- Unlocks: `production/epics/core-rebuild/story-053-castle-items.md`, `production/epics/core-rebuild/story-054-castle-bots-on-routes.md`

## Held at Blocked (2026-12-10, coordinator)

- Passing on the test track (story 050 D1): AC1 three autopiloted laps [0,1,2,3,4]; AC3 mirrored AC10 with the byte-for-byte cached CourseData check; AC4 ranking every tick, incl. remote slots on their drawn-pose lap and a lap-over-distance case. Budget half of AC4: PASS as an upper bound (stage 3 + stage 7 per-tick p95 58.4 / 64.5 / 61.6 us <= 150 us, debug DLL, Ryzen 7 7800X3D; stage 3 also holds body physics, so the lap/progress share alone is not separated).
- Gates (revise): parse, build --check, core_greps, native_exit_safety, regression 11/11 (golden 49451054...26 unchanged), unit 1563/0, race 41/0 (7 skip), kart, networking, drive_test, pipeline; course 3 known TD-029 failures. Mutation round 1 7/7, round 2 4/4 killed. Evidence: `production/qa/evidence/core-rebuild-story-051/` and `revise/`.
- Run result: N/A -- no player-reachable surface shows laps or ranks yet (HUD is story 057, RaceMain becomes the main scene in story 063); story 057 owes the OBSERVED screenshot.
- OPEN for the owner: Q1 fall trigger (legacy values recommended: 2.5 m drop, 1.2 s airborne, 0.8 s respawn); Q2 how respawn tuning reaches RaceSim; Q4 KP P6 hold vs frozen; Q5 lap count and finish; the missing Lap & Position and Fall & Respawn GDDs.
- OPEN on Castle (story 042): shortcut lap, infield cut, wrapped respawn (story 032), and their mirrored stubs (skipped visibly in the suite).

## Calls beyond the design

Kept 2026-12-10 (Claude, under owner delegation; for owner review):

- PROG_LAP is the ranking lap (`get_lap`, can drop on a backward crossing), not laps completed; `max_lap` gets its own field when finish/HUD land; lap events come from `was_new_lap()` (`native/src/race/race_layout.h`, `race_sim.cpp` hook comment).
- Remote slots rank on the lap and distance of their own drawn-pose CourseProgress; untracked or off-course remotes keep their last values; story 056 may replace this with the wire lap (`native/src/race/race_sim.cpp:1254`).
- Slots with `progress_lost` rank on stale distance; stage 7 must stay after any respawn decision in the same tick (`race_sim.cpp:1227`).
- A course race over 12 slots is refused, message built from MAX_RANKED (`race_sim.cpp:436`).
- Autopilot gains, turn ticks and race laps live in a per-track PROFILES table, test_track only; a track without an entry fails by name (`tests/integration/race/race_autopilot.gd:26`).
- The stage-7 bench lives in `tools/bench_race_stage7.gd` and reports stage 3 + stage 7 as an upper bound, with the DLL build hash.
- The remote-lap test drives the remote with RemoteKartSet records, since `debug_set_remote_sample` only sets the broadphase key (`tests/integration/race/castle_laps_respawn_test.gd:350`).
