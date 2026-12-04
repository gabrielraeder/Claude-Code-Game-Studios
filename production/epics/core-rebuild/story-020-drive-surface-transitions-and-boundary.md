# Story 020: DriveState surface transitions, rubble, determinism and boundary

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-19 to AC-22 (TD-004)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Slick tail.** Slick -> road: slick grip in force for 0.6 s +/- 1 tick, then road; slick -> grass: grass on the next tick; slick then respawn: no tail; slick -> `boost_pad`: the tail keeps counting (Driving & Drift AC-19).
- [x] **Rubble.** At 15.6 m/s the added yaw is a sine of amplitude 1.1 rad/s whose phase advances with distance; two runs give bit-identical yaw sequences (Driving & Drift AC-20).
- [x] **Boundary grep.** `tools/core_greps.sh` finds no `CollisionQuery`, `KartBody` mutation or `src/legacy` reference in `src/gameplay/driving/`, and no numeric tuning literal other than 0/1/-1 in `drive()` (Driving & Drift AC-21).
- [x] **Determinism.** Two runs of the same input sequence produce bit-identical `KartIntent` streams (Driving & Drift AC-22).

---

## Implementation Notes

- Rubble phase uses distance, not time or a random stream.
- From story 017 (2026-12-03): add the rubble wobble to the yaw AFTER `step_yaw` stores `ground_yaw_rate` (frozen order), so the air-yaw takeoff seed never includes the wobble.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 024: whole-body determinism.

---

## Files

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (slick tail, rubble wobble, surface getters)
- `native/src/drive/surface_params.h` (neutral doc)
- `tests/unit/drive/drive_surfaces_determinism_test.gd` (new, 25 tests)
- `tools/native_negative_checks.sh` (greps_drive_names_collision_query, greps_drive_names_src_legacy)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_surfaces_determinism_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-019-drive-trick-and-pads.md`
- Unlocks: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) owner decision 2026-12-04: the rubble wobble sign flips on a mirrored course; no mirror flag reaches the sim yet, so the flip is moved to story 050 (Implementation Note there, with the plumbing plan); (2) contract: RaceSim must pass the last ground surface id while airborne (GDD §3.1.7); a RaceSim-level test is noted on story 024; (3) the native SurfaceRow validator accepts a neutral row with tail_time or bump_yaw > 0 (ignored at run time; `SurfaceSet.load_checked` is the data gate); (4) story paths were stale: native DriveState, tests under `tests/unit/drive/`; (5) commit d15e03d also carried story 029's two `\b` negative cases (shared index).
**Test Evidence**: tests/unit/drive/drive_surfaces_determinism_test.gd (25 tests); production/qa/evidence/core-rebuild-story-020/ (unit 1052/1052, regression 9/10 with item_net passing alone on re-run, TD-014; golden unchanged; 18/18 mutants killed by their intended test). Commits d15e03d, 1bcfd27, 84b2259, ca1dd55, d4a16bb, 768bfe3, 7598cb6.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, no must-fix, revised); qa-lead (QL-TEST-COVERAGE: GAPS, closed in d4a16bb/768bfe3); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- WOBBLE_MIN_SPEED 0.001 as a constexpr float guard (E-28) · kept 2026-12-04
- A neutral surface (road, boost_pad, trick_ramp, unknown id) counts the tail down and its own tail_time is ignored; the note sits on the native SurfaceRow · kept 2026-12-04
- The rubble phase is never wrapped (frozen); a respawn or race start resets it (GDD §3.2) · kept 2026-12-04
- The wobble uses this step's speed after the speed law; "15.6 m/s" read as the snapshot speed · kept 2026-12-04
- Test seams `get_surface_tail_time`, `get_surface_phase`; a local `_packed_with()` test helper · kept 2026-12-04
- The slick tail pinned at 35 road ticks (FROZEN_SLICK_TAIL_TICKS, 0.583 s, frozen parity); the mud tail 0.3 gives 18 ticks · kept 2026-12-04
- AC-21 needed no new rule; two negative cases added; headers stay out of scope (the rule scans PER_TICK regions in .cpp) · kept 2026-12-04
