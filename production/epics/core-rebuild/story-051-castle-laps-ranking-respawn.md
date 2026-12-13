# Story 051: Castle: laps, ranking and respawn

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-13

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

- [x] **Laps.** An autopilot on Castle Circuit for 3 laps gets `lap` 1, 2, 3, 4, `rejected_crossings = 0` and non-decreasing `distance`; each shortcut driven by a scripted line counts the lap with continuous `distance`; a scripted infield cut earns no lap (`crossing_rejected = true`) (Course Data AC10, AC11, AC12).
- [x] **Respawn.** *(Reworded 2026-12-13, owner scope change: Castle Circuit has no edge a kart can be driven off. Its only open-edge span, main left 735..758, has a wall lip (F1), and every other edge is walled (F4).)* Driving off each open edge of the test track respawns at the respawn of the last safe gate with `lap` unchanged and `distance` not greater than before; on Castle Circuit, a kart placed past the open-edge lip falls and respawns at the last safe gate the same way; a failed speed-gated jump, where the track has one, respawns on main (Castle has none, and a test asserts it); the respawn sets the teleport flag (Course Data AC14, AC15; ADR-0001 §8). A driven drive-off on Castle waits for a drop that the data marks and the mesh leaves open (F1, stories 042/069).
- [x] **Mirror.** The mirrored Castle Circuit passes AC10-AC12 on the mirrored line, and the cached `CourseData` is byte-for-byte unchanged afterwards (Course Data AC16).
- [x] **Ranking in race.** `RaceRanking` (story 033) orders the 12 karts every tick, and the race-logic stage stays inside 0.15 ms p95 (`architecture.md`).
- [x] **Finish.** *(Added 2026-12-10, scope change under owner delegation; owner decision Q5: 4 laps, POC-style finish.)* *(2026-12-13, owner: "bots stop driving" moved to story 054, whose bots are the first that drive.)* With `configure_laps(4)`, a kart crossing the line to complete lap 4 gets a `finish_tick` in `lap_state()`, its driver input is cleared from the next tick and it coasts to a stop under the normal coast drag; finished karts rank by finish tick ahead of every unfinished kart, same-tick finishes by slot (Lap & Position GDD; ADR-0004 s5 v3.5; ADR-0007 v2.2). The race-end timer and results screen stay with story 057.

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
- Part 2 (d690d51c, 70605269): `native/src/race/race_sim.{h,cpp}` (Fall & Respawn and finish in stage 7, `configure_respawn`, `configure_laps`, `lap_state()`), `native/src/race/race_layout.h` (PROG_FLAG bits), `native/src/kart/kart_body.{h,cpp}` (FROZEN, story 021 carry), `native/src/course/course_runtime.{h,cpp}`, `src/core/race/respawn_tuning.gd` + `assets/data/core/respawn_tuning.tres`, `src/core/race/race_rules.gd` + `assets/data/core/race_rules.tres`, `src/core/race_layout.gd`, `src/race_main.gd`; tests: the suite, `tests/unit/kart/kart_body_platform_test.gd`, `tests/unit/race/race_layout_test.gd`, `tests/unit/race/race_sim_factory_test.gd`; evidence `production/qa/evidence/core-rebuild-story-051/part2/`
- Castle parts (2026-12-13): `tests/integration/race/castle_laps_respawn_test.gd` (Castle cases replace the 6 skips; helpers take a track), `tests/integration/race/race_autopilot.gd` (`line_through`, open lines, per-sample `speed_cap`), `tools/bench_race_stage7.gd` (`--track=`); evidence `production/qa/evidence/core-rebuild-story-051/castle/`
- Not written (coordinator decision 2): `src/gameplay/race/lap_and_position.gd`, `src/gameplay/respawn/fall_and_respawn.gd`

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/race/castle_laps_respawn_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-051/`
**Status**: Created: suite `tests/integration/race/castle_laps_respawn_test.gd` (part 2: 25 cases, 19 run and pass on the debug DLL, 6 skip visibly as Castle-only parts) plus `tests/unit/kart/kart_body_platform_test.gd` (story 021 carry); evidence `production/qa/evidence/core-rebuild-story-051/` (README.md, `revise/`, `part2/` with gates, bench, mutation 9/9, stamp). Castle parts (2026-12-13): the suite has 31 cases, 30 pass on the debug DLL and 1 skips visibly (driving off Castle's open edge: the edge has a wall lip, finding F1); Castle AC1 (3 laps, 3 branch lines, infield cut), AC2 placed-past-the-edge respawn, the gate-0 wrapped refusal, the speed-gate absence and the 767 face, AC3 mirrored Castle with cache bytes, AC4 12-kart Castle ranking and bench; mutation 4/4; evidence `castle/` (README section "Castle (2026-12-13)"). Round 2 (review fixes, 2026-12-13): 32 cases, 30 pass, 2 skip visibly (Castle drive-off, F1; AC5 bots, story 054); no spot on Castle can be driven off (F4 corrects the secret_passage 19 lead), so the driven Castle AC2 case stays open; mutants C5, C5b, C6 killed; evidence `castle/round2/` (README "Round 2")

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

## Part 2 (2026-12-10): respawn and finish

- Owner decisions 2026-12-10: Q1 fall trigger 2.5 m / 1.2 s / 0.8 s; Q5 4 laps, POC-style finish. Under owner delegation: Q2 `configure_respawn` + `respawn_tuning.tres`; Q4 P6 = B (FROZEN); finish added to this story (scope). Design: `design/gdd/fall-and-respawn.md`, `design/gdd/lap-and-position.md`; ADR-0003 v5, ADR-0007 v2.2.
- Passing on the test track: AC2 respawn (off-edge, airtime, depth only off course, FROZEN, immunity, flag bits, configure refusals, mirrored respawn, story 021 carry) and AC5 finish (finish tick, input cleared, coast to a stop, finish-tick ranking). Golden unchanged; regression 11/11; unit 1568/0; race 51/0 (6 skip); course 3 known TD-029 failures; mutation 9/9; stage 3 + stage 7 p95 75-83 us <= 150 us (upper bound).
- Still open: the Castle parts (failed speed-gated jump, wrapped-respawn refusal, shortcut, infield cut, mirrored Castle) wait on story 069 then 042; bots stopping at finish waits on story 054; the observed screenshot is owed by story 057.

Calls beyond the design, part 2 (kept 2026-12-10, Claude under owner delegation; for owner review):

- Story 021 carry uses an explicit `resume_carry` on hold release (`begin_tick`) and `set_frozen(false)` instead of a tick-gap heuristic (`native/src/kart/kart_body.cpp`); the hold path is not tested on a moving platform (no mover course for RaceSim tests), the frozen path is.
- The Resource classes for respawn tuning and race rules live in `src/core/race/`.
- The GDD own calls (fall-and-respawn.md O1-O13, lap-and-position.md O1-O13) are implemented as written; see those tables.

## Completion Notes
**Completed**: 2026-12-13
**Criteria**: 5/5 passing. AC1, AC3, AC4 on the test track and Castle Circuit (plain and mirrored); AC2 as reworded by the owner 2026-12-13 (test-track drive-off, Castle placed-past-lip respawn, Castle has no speed-gated jump, teleport flag); AC5 on the test track ("bots stop driving" moved to story 054 by the owner).
**Deviations**: AC2 reworded (owner): Castle Circuit has no drivable drop (F1 walled lip at main left 735..758, F4 every other edge walled). F2 grid tie (1 um) goes to story 057 (owner). Castle's distance check starts at the first line crossing (F3 grid roll-back). Advisory items logged as TD-052 to TD-056.
**Test Evidence**: `production/qa/evidence/core-rebuild-story-051/README.md` (part 2; Castle 2026-12-13; Round 2). Round 2 gates: unit 1666/0; race 68/0 (2 visible skips: the Castle drive-off, F1; AC5 bots, story 054), course 56/0, kart 9/0, networking 27/0, drive_test 9/0; regression: the known main 767 `mesh.slope` tripwire plus core_greps on story 070's uncommitted constant; golden unchanged. Mutants: Castle C1-C4, C5, C5b, C6 killed.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, all advisory; LP1-LP4 fixed in round 2) and qa-lead (QL-TEST-COVERAGE: GAPS; gaps 2-5 closed in round 2, gap 1 settled by the owner's AC2 rewording).

## Calls beyond the design (Castle parts)
- Castle's non-decreasing distance check starts at the first line crossing, because the 0.6 degree grid makes the kart roll back 5 um a tick before GO (F3); the test track stays strict (`tests/integration/race/castle_laps_respawn_test.gd`) · kept 2026-12-13
- Each Castle shortcut is driven on a scripted line with test-local look-ahead and speed cap (secret_passage: look-ahead 5, under 12 m/s), not in the autopilot PROFILES table (`castle_laps_respawn_test.gd`, `race_autopilot.gd` `line_through`, `speed_cap`) · kept 2026-12-13
- The Castle respawn case places the kart 13 m left of main 745, past the lip, with zero input; the driven case at the lipped edge stays a visible skip (`castle_laps_respawn_test.gd`) · kept 2026-12-13
- The wrapped-respawn case places the kart 5 m under the road 2 m after lap 1, so it respawns behind the line and the next refused crossing reads flag 32, not a cheat event (`castle_laps_respawn_test.gd`) · kept 2026-12-13
- AC5 "bots stop after finish" is a visible skip pointing to story 054 (`test_bots_stop_driving_after_their_finish`) · kept 2026-12-13
- The stage-7 bench takes `--track=` and reports stage 3 + stage 7 as an upper bound (72.1 us of 150 us on Castle) (`tools/bench_race_stage7.gd`) · kept 2026-12-13
- Mutants C5 and C6 are applied in `CourseData.pack_native` (GDScript), because races load the cached `.track.res`; C5b in native `course_tables.cpp` (`castle/mutation/mutate_r2.py`) · kept 2026-12-13
