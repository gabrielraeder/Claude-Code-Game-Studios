# Story 050: Castle: race clock, kart registry and tick order

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-13

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria); `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0001 Validation Criteria (determinism, 0.5 s hitch); ADR-0003 v4 tick order; ADR-0004 Migration Plan step 3
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0001: Simulation Conventions and Code Layout (Accepted); ADR-0003: Kart Physics Model (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0001: Godot Y-up, -Z forward, metres; the synced race time is authoritative and the 60 Hz tick follows it with a defined catch-up policy; a fixed step order and one seeded random stream per consumer; our own interpolation with a teleport flag; mirror mode is a proper reflection at track load; the frozen 2.5D game lives in `src/legacy/`, shared data classes in `src/data/`, new code in new folders.
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0001 2026-11-21; ADR-0003 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Tick settings are pinned (`physics_ticks_per_second=60`, `max_physics_steps_per_frame=8`, `physics_interpolation=false`). Since 4.4 every script has a `.uid` sidecar. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes. Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Tick order.** A new composition root (not yet `run/main_scene`) runs a 12-kart race on the Castle Circuit package built by story 042 in the ADR-0003 v4 order: inbox events -> snapshot -> `drive()` -> `step()` -> snapshot -> `progress` -> remote sample -> contact -> end-of-tick snapshot -> send. *(Castle half met 2026-12-11, unmirrored and mirrored: `tests/integration/race/castle_race_tick_order_test.gd`, evidence README "Castle (2026-12-11)".)*
- [x] **Clock.** `RaceClock` makes the synced race time authoritative and the 60 Hz tick follows it with the ADR-0001 §5 catch-up policy; with an artificial 0.5 s hitch the race clock and hazards stay on synced time and the own kart catches up without a jump; a hitch beyond the NetConfig catch-up plus `resync_ticks` limit makes the own kart resync with the teleport flag (ADR-0001 Validation Criteria). *(Reworded 2026-12-10, D3, Claude under owner delegation; for owner review. Was: "with an artificial 0.5 s hitch ... the own kart resyncs with the teleport flag". Shipped NetConfig kept: a 0.5 s hitch catches up, which avoids a visible snap; covered by `race_clock_test.gd` and `race_tick_order_test.gd` hitch tests on both sides of the limit.)*
- [x] **Registry and determinism.** `KartRegistry` owns the 12 slots, `slots_simulated_here()` and one seeded random stream per consumer; a headless run twice with the same inputs and seed produces identical traces (ADR-0001 Validation Criteria).
- [x] **Start.** Karts spawn on the 12 `CourseData` grid poses and the start sequence and start boost run through `DriveState` (Driving & Drift AC-16 on track).

---

## Implementation Notes

> **From story 006:** build collision only through `CollisionBootCheck.checked_query(data, surfaces, walls, probe_max_drop)` (it runs the load check and disposes on failure; `core_greps.sh` forbids a bare `CollisionQuery.new(` outside it), and call `CollisionBootCheck.assert_boot_settings()` at boot, refusing to start on a non-empty result (release builds strip the assert).

- Nothing here references `src/legacy/`.
- Follow `.claude/rules/godot-refcount.md` for any new `connect(`.
- From story 020 (owner decision 2026-12-04): on a mirrored course the rubble wobble's sign flips (GDD §4.11, `yaw_rate −= bump_yaw × sin(phase)`). Planned plumbing: a RaceSim `mirror` config key (`race_sim.cpp` ~:294, validated with the other keys ~:84-135); a third argument to `drive_packed` (~:72, used ~:400); a DriveState `wobble_sign` applied in `rubble_wobble` (`drive_state.cpp` ~:222-223). Tests: mirrored wobble is the bit-exact negation of the unmirrored one. Mutants: drop the sign; apply it to `ground_yaw_rate`; flip it when not mirrored. A change to native per-tick code: check the golden hash stays unchanged when not mirrored.
- From story 045 (2026-12-04): a ClockSync snap can move synced time backwards (e.g. -0.5 s; `snap_count()` increments). Decide (owner) how the race clock handles it; ADR-0001 needs race time monotonic, so one option is to hold the target tick until synced time passes it again.
- From story 022 (owner decision 2026-12-04): when the course is loaded into RaceSim, wire the contact broadphase: set the lap length (`KartContactSolver::set_lap_length`, today only `debug_set_lap_length` calls it, so production never wraps at the lap line) and implement `self_crossing` (ADR-0003 §7 item 4: test all pairs on a figure-eight course; no authoring field yet, see story 029). Add a brute-force contact cross-check on the real course (zero misses vs all pairs, AC-25). Check PROG_DISTANCE is per lap, as the wrap assumes.
- From story 023 (owner decision 2026-12-05): add the course `distance` sampled at the drawn pose to the native remote row (ADR-0006 v2.2 and story 046 Deviation (1): "all-pairs until the native remote row carries `distance`"). Today production keys every remote kart NaN (tested against every kart); only `debug_set_remote_sample` sets the key. Wire it from `RemoteKartView`, drop the stub seam's role in production, and test that the remote broadphase key equals the drawn-pose distance on the real course.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 051: laps and respawn.
- Story 056: network.
- Story 063: making this the main scene.

---

## Files

*Every code, test and tool file story 050 changed (commits 34866ffe, e9f6a3e1, bbf494ad, fc20715a, f81e54ae, f10ce331, 6ac329c1; revise aa615c8f, f3302525, bd1bf03a, 89ab8fc2, 0bd58026, f88e8272, 96b94589, c9e7b969; Castle 26a742c0).*

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (mirror `wobble_sign` in `rubble_wobble`)
- `native/src/kart/kart_contact_solver.h`, `native/src/kart/kart_contact_solver.cpp` (`set_self_crossing`; 2026-12-11: every pair tested, the course-distance cull debug-only)
- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (mirror, self_crossing and course setup keys; per-slot CourseProgress; contact lap wrap; race start; D5 `broadphase_key`; D4 remote CourseProgress and `set_remote(..., teleported_mask)`; revise: `mark_resynced(slot_mask, next_tick)`, `progress_lost` after a failed relocate, quiet relocate on per-tick paths, `debug_set_relocate_fails`, `validate_packed`/`create` split, `init_grid_progress` check, D7 comment)
- `native/src/course/course_runtime.h`, `native/src/course/course_runtime.cpp` (revise: C++-only `relocate_search_quiet`)
- `src/race_main.gd`, `src/race_main.tscn` (new composition root, `RaceMain`; revise: `mark_resynced(mask, local_tick + 1)`, `setup_race` split)
- `src/core/race/race_clock.gd`, `src/core/race/kart_registry.gd` (new; revise: `KartRegistry.rng`/`role` bounds and `NO_ROLE`)
- `src/networking/remote_kart_set.gd` (`teleported_mask()`)
- `tests/integration/race/race_tick_order_test.gd` (new), `tests/unit/race/race_clock_test.gd` (new), `tests/unit/race/kart_registry_test.gd` (new), `tests/unit/drive/drive_wobble_mirror_test.gd` (new), `tests/unit/race/race_sim_factory_test.gd`, `tests/unit/race/race_layout_test.gd` (revise: remote row pin), `tests/integration/course/course_sector_coverage_test.gd` (new, revise G5; Castle case 2026-12-11), `tests/integration/race/castle_race_tick_order_test.gd` (new 2026-12-11, AC1 Castle half); all pairs 2026-12-11: `tests/unit/kart/kart_contact_local_test.gd`, `tests/unit/kart/kart_contact_remote_test.gd` (cull tests enable the debug cull); review 2026-12-13: `native/src/kart/kart_contact_solver.{h,cpp}` (`resolve` split), `src/core/kart/kart_physics_config.gd` (`broadphase_margin` doc: debug cull only), the three contact test files above
- `tools/core_greps.sh` (allow `set_self_crossing`), `tools/track_sector_check.gd` (new; revise: FAIL when `CourseRuntime.create` refuses the course), `tools/blender/make_test_track.py` (D6 gate fan)
- Data regenerated by D6: `art_src/tracks/test_track.blend`, `assets/tracks/core/test_track/test_track.glb`
- Docs: `docs/architecture/proposals/adr-0003-s7-off-course-contact-key.md`, `docs/architecture/proposals/adr-0007-s3-set-remote-teleported-mask.md`, `docs/architecture/proposals/adr-0005-sector-coverage-and-metric.md` (revise), `docs/architecture/proposals/README.md`, `docs/tech-debt-register.md` (TD-029)
- Evidence: `production/qa/evidence/core-rebuild-story-050/` (README.md, stamp.txt, `revise/`, `castle/`, `castle/corner/`, `castle/allpairs/`, `castle/review/`)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/race/race_tick_order_test.gd`, `tests/unit/race/race_clock_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-050/`
**Status**: [x] Created and passing: race suite (test track) and `tests/integration/race/castle_race_tick_order_test.gd` (Castle, 5/5), course coverage on both tracks; Castle gates and mutation in `production/qa/evidence/core-rebuild-story-050/castle/`; all pairs (owner 2026-12-11, after the corner miss in `castle/corner/`): Castle suite 7/7 with the corner cases passing, contact p95 at most 6 us against the 0.2 ms budget, mutant M1 killed, gates in `castle/allpairs/`; review fixes (LP/QL 2026-12-13): shipped-default unit cases, all 66 pairs on 241 of 241 ticks asserted with the debug cull as counter-evidence, corner rounds hits == placed, 32 karts (496 pairs) p95 at most 34.9 us, mutants M1 and M2 killed, gates in `castle/review/` (README "Review fixes (2026-12-13)")

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`, `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`, `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md`
- Unlocks: `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`, `production/epics/core-rebuild/story-052-castle-features-and-hazards.md`

---

## Held at Blocked (2026-12-10, coordinator)

**Criteria (on the test track, D1):** AC1 tick order passes, Castle half open; AC2 clock passes with D2/D3 (AC2 wording gap at exactly 0.5 s, owner); AC3 registry and determinism passes; AC4 start passes. Story 022 note (contact broadphase on the real course, zero misses vs all pairs) passes on the test track after D5/D6: `RACE050_CONTACT` hits > 0, identical to brute force. Story 023 note met as D4. Story 020 note (mirrored wobble) passes, golden unchanged.

**Evidence:** `production/qa/evidence/core-rebuild-story-050/README.md` (gates, revise/gates, mutation 15/15 + revise 7/7, stamp of 25 files). Final gates on 6850bf44: unit 1562/0, race 26/0, kart 9/0, course 44/3 (the 3 are TD-029, story 034), networking 27/0, drive_test 9/0, pipeline 146/0, core_greps, native_exit_safety, regression 11/11, golden hash unchanged. Run result: N/A, RaceMain has no visual surface and is not the main scene (story 063 owes the screenshot).

**Reviews:** LP-CODE-REVIEW CONCERNS (LP1-LP11), QL-TEST-COVERAGE GAPS (G1-G13), engine check no defects; every item fixed in revise (aa615c8f .. 5f17c155) except LP11 line endings (config, owner) and G7 (deferred to story 054, note there).

**Deviations:** D1 test track for Castle; D2 backwards snap holds the target tick; D3 exact 0.5 s hitch catches up under shipped NetConfig (settled 2026-12-10: AC2 reworded, config kept); D4 remote contact key from local CourseProgress on the drawn pose (proposal `docs/architecture/proposals/adr-0007-s3-set-remote-teleported-mask.md`); D5 off-course karts unkeyed (proposal `adr-0003-s7-off-course-contact-key.md`); D6 test track gates densified to 37 (f81e54ae; Castle's equivalent check is proposal `adr-0005-sector-coverage-and-metric.md`); D7 start levels for local slots only until story 054. Defects found in Complete stories' scope: none in code (the contact miss was test-track data).

**To finish:** when story 042's Castle package imports, run the race suite and the course coverage check on Castle and close.

## Calls beyond the design

Each kept 2026-12-10 (Claude, under owner delegation; for owner review).
- D1-D7 above.
- Start windows counted in whole ticks, `floor(w * 60 + 1e-9)`; the GO tick's own row counts as pressed at GO; not holding throttle at GO gives level 0; a slot never held gets no decision (`native/src/race/race_sim.cpp` decide_start).
- `go_tick = round(start_countdown_time / SIM_DT)` from slot 0's vehicle (`src/race_main.gd`).
- PROG_DISTANCE is the continuous race distance (negative on the grid); the contact key reduces it modulo the lap length (`kart_contact_solver.cpp`).
- CourseProgress is told "safe" whenever a kart is grounded (respawn rules are story 051's).
- Remote progress: relocated on first eligible sample and on the teleport bit, stepped with `safe` false; a remote that is not contact-eligible loses tracking.
- `mark_resynced(mask, next_tick)` sets the drop window from the first tick after the jump; `next_tick` is a required argument.
- A failed relocate in `place()` leaves the slot unkeyed (`progress_lost`) and retried quietly each tick (`relocate_search_quiet`, C++ only).
- `KartRegistry` per-consumer seed `hash([race_seed, slot, system_id])`, consumers bot and items; out-of-range `rng()` returns null, `role()` returns `NO_ROLE` (-1).
- `RaceClock` clamps catch_up to at least 1 and resync to at least 0; `start(first_tick)` resets every counter.
- RaceMain exports `self_crossing` (no authoring field yet, story 029) and seams `remotes` / `remote_view_delay = 0.0` (story 056 owns the value); EVENT_CAPACITY 64, DEFAULT_SEED 50 named constants.
- Test track gate fan: a bisector gate per corner plus turned gates 4 m apart (cos ratio >= 0.92), widths 2*7/cos(a) + 0.2 m, a respawn 15 m behind each gate (`tools/blender/make_test_track.py`).
- 34 MB of mutation logs retained in the evidence (owner may trim). Trimmed 2026-12-13 on the owner's yes (see Completion Notes).

Kept by the owner 2026-12-13 (calls since the 2026-12-10 list):
- The Castle suite skips, with a build hint, on a machine without the gitignored Castle package (`tests/integration/race/castle_race_tick_order_test.gd`) · kept 2026-12-13
- Castle tick-order run: 3 local driving karts and 9 bots to GO + 240; each driver must gain at least 18 m, idle bots at most 0.5 m (same file) · kept 2026-12-13
- The old course-distance cull stays as the debug seam `RaceSim.debug_set_broadphase(true)`, to be retired later (TD-045) (`native/src/kart/kart_contact_solver.{h,cpp}`) · kept 2026-12-13
- `broadphase_margin` 2.0 stays in the config, documented as debug cull only (`src/core/kart/kart_physics_config.gd`) · kept 2026-12-13
- Pairs of two remote karts are still never tested (`KartContactSolver::mark_all_pairs`) · kept 2026-12-13
- The Castle corner test pins 9 placeable and 3 unplaceable sites for today's package; unused slots parked at least 15 m apart (`castle_race_tick_order_test.gd`; TD-047) · kept 2026-12-13
- The 32-kart cost was measured with RaceSim built directly on flat fixture ground, since RaceMain allows only the course's 12 grid poses (`castle/review/bench/`) · kept 2026-12-13
- The tests also run a race under the old cull and assert it tests fewer pairs than the shipped stage (`race_tick_order_test.gd`, `castle_race_tick_order_test.gd`) · kept 2026-12-13

## Completion Notes
**Completed**: 2026-12-13
**Criteria**: 4/4 passing (AC1 on the test track and Castle, unmirrored and mirrored; AC2-AC4). Story notes: 022 (contact finds every touching pair, now all pairs, on Castle including the corner sites), 023 (D4), 020 (mirrored wobble) met.
**Deviations**: D1-D7 (above). Owner decisions during the Castle half: contact tests all pairs (2026-12-11), ADR-0003 v6 wording approved and applied with the follow-on wording (40f7055e, 2026-12-13); the old cull's stale code comments updated. Advisory items logged as TD-045 to TD-048.
**Test Evidence**: `production/qa/evidence/core-rebuild-story-050/README.md` (gates, revise, Castle, All pairs, Review fixes). Final gates on 83af7b0d: unit 1652/0, race 61 (6 skips owned by story 051), kart 9/0, course 56/0, networking 27/0, drive_test 9/0, pipeline 165/0, regression 10/11 (only the story 069 D11 Castle mesh.slope tripwire), golden unchanged. After the comment-only edit: rebuild 0, `--check` 0, unit 1652/0, race 61/0. Logs over 1 MB trimmed 2026-12-13 (owner yes): `mutation/M08.txt`, `gates/suite-unit.txt`, `revise/gates/suite-unit.txt`, `castle/gates/suite-unit.txt`; full copies kept outside the repo. Run result: N/A, RaceMain is not the main scene and has no visual surface (story 063 owes the screenshot).
**Reviewed by**: lead-programmer (LP-CODE-REVIEW round 2: APPROVE) and qa-lead (QL-TEST-COVERAGE round 2: ADEQUATE)
