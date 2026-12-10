# Story 050: Castle: race clock, kart registry and tick order

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-10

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

- [ ] **Tick order.** A new composition root (not yet `run/main_scene`) runs a 12-kart race on the Castle Circuit package built by story 042 in the ADR-0003 v4 order: inbox events -> snapshot -> `drive()` -> `step()` -> snapshot -> `progress` -> remote sample -> contact -> end-of-tick snapshot -> send.
- [ ] **Clock.** `RaceClock` makes the synced race time authoritative and the 60 Hz tick follows it with the ADR-0001 §5 catch-up policy; with an artificial 0.5 s hitch the race clock and hazards stay on synced time and the own kart resyncs with the teleport flag (ADR-0001 Validation Criteria).
- [ ] **Registry and determinism.** `KartRegistry` owns the 12 slots, `slots_simulated_here()` and one seeded random stream per consumer; a headless run twice with the same inputs and seed produces identical traces (ADR-0001 Validation Criteria).
- [ ] **Start.** Karts spawn on the 12 `CourseData` grid poses and the start sequence and start boost run through `DriveState` (Driving & Drift AC-16 on track).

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

*Every code, test and tool file story 050 changed (commits 34866ffe, e9f6a3e1, bbf494ad, fc20715a, f81e54ae, f10ce331, 6ac329c1; revise aa615c8f, f3302525, bd1bf03a, 89ab8fc2, 0bd58026, f88e8272, 96b94589, c9e7b969).*

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (mirror `wobble_sign` in `rubble_wobble`)
- `native/src/kart/kart_contact_solver.h`, `native/src/kart/kart_contact_solver.cpp` (`set_self_crossing`)
- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (mirror, self_crossing and course setup keys; per-slot CourseProgress; contact lap wrap; race start; D5 `broadphase_key`; D4 remote CourseProgress and `set_remote(..., teleported_mask)`; revise: `mark_resynced(slot_mask, next_tick)`, `progress_lost` after a failed relocate, quiet relocate on per-tick paths, `debug_set_relocate_fails`, `validate_packed`/`create` split, `init_grid_progress` check, D7 comment)
- `native/src/course/course_runtime.h`, `native/src/course/course_runtime.cpp` (revise: C++-only `relocate_search_quiet`)
- `src/race_main.gd`, `src/race_main.tscn` (new composition root, `RaceMain`; revise: `mark_resynced(mask, local_tick + 1)`, `setup_race` split)
- `src/core/race/race_clock.gd`, `src/core/race/kart_registry.gd` (new; revise: `KartRegistry.rng`/`role` bounds and `NO_ROLE`)
- `src/networking/remote_kart_set.gd` (`teleported_mask()`)
- `tests/integration/race/race_tick_order_test.gd` (new), `tests/unit/race/race_clock_test.gd` (new), `tests/unit/race/kart_registry_test.gd` (new), `tests/unit/drive/drive_wobble_mirror_test.gd` (new), `tests/unit/race/race_sim_factory_test.gd`, `tests/unit/race/race_layout_test.gd` (revise: remote row pin), `tests/integration/course/course_sector_coverage_test.gd` (new, revise G5)
- `tools/core_greps.sh` (allow `set_self_crossing`), `tools/track_sector_check.gd` (new; revise: FAIL when `CourseRuntime.create` refuses the course), `tools/blender/make_test_track.py` (D6 gate fan)
- Data regenerated by D6: `art_src/tracks/test_track.blend`, `assets/tracks/core/test_track/test_track.glb`
- Docs: `docs/architecture/proposals/adr-0003-s7-off-course-contact-key.md`, `docs/architecture/proposals/adr-0007-s3-set-remote-teleported-mask.md`, `docs/architecture/proposals/adr-0005-sector-coverage-and-metric.md` (revise), `docs/architecture/proposals/README.md`, `docs/tech-debt-register.md` (TD-029)
- Evidence: `production/qa/evidence/core-rebuild-story-050/` (README.md, stamp.txt, `revise/`)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/race/race_tick_order_test.gd`, `tests/unit/race/race_clock_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-050/`
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`, `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`, `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md`
- Unlocks: `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`, `production/epics/core-rebuild/story-052-castle-features-and-hazards.md`
