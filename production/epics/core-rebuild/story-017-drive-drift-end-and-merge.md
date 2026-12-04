# Story 017: DriveState drift end conditions, air drift and boost merge

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-10 to AC-13
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Speed end.** Drift at tier 2 with speed set to 8.39 -> drift ends and pays 1.1 s (Driving & Drift AC-10).
- [x] **Surface end.** Drift onto mud -> drift ends with no boost and `surface_drift_ends` = 1 (Driving & Drift AC-11).
- [x] **Air drift.** Drift held with `grounded = false` keeps charging and outputs the air yaw rate, not the drift yaw (Driving & Drift AC-12).
- [x] **Max-merge.** `boost_time` 1.2 then a tier-3 release -> 1.6, not 2.8 (Driving & Drift AC-13).

---

## Implementation Notes

- Port `_end_drift` as reference only.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 018: hits during drift.

---

## Files

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (surface and speed ends, air yaw, surface_drift_ends counter)
- `tests/unit/drive/drive_drift_end_test.gd` (new)
- `tests/unit/drive/drive_drift_test.gd`, `tests/unit/drive/drive_steer_test.gd` (story 016 air placeholders replaced)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_drift_end_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-03)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-016-drive-drift-tiers.md`
- Unlocks: `production/epics/core-rebuild/story-018-drive-hits-slowdown-start.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) `surface_drift_ends` survives `reset()`, so race start must call `clear_surface_drift_ends()` (TD-023); (2) the surface end in the air relies on KartBody keeping the last ground surface while airborne (covered by kart_body_air_test); (3) story 020's rubble wobble must be added after `step_yaw` stores `ground_yaw_rate` (note added to story 020); (4) driving GDD §8 test path updated to `tests/unit/drive/`; (5) story 016's air placeholder asserts replaced with GDD §4.8 values.
**Test Evidence**: tests/unit/drive/drive_drift_end_test.gd (23 tests); production/qa/evidence/core-rebuild-story-017/ (final_codes.txt: parse, build, check, core_greps, exit_safety all 0, unit 756/756, regression 10/10; mutation_codes.txt: 6 mutations all caught; gaps_codes.txt: unit 762/762 after the coverage-gap tests; golden unchanged). Commits 743fb45, bf5c3c4, d422a31.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: APPROVE, advisories recorded above); qa-lead (QL-TEST-COVERAGE: GAPS, gaps 1-5 closed in d422a31); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- Test file under `tests/unit/drive/` (native DriveState), not the story's original `tests/unit/driving/` path · kept 2026-12-03
- `surface_drift_ends` is a DriveState member with `get_surface_drift_ends()` / `clear_surface_drift_ends()` and survives `reset()` (drive_state.h:127) · kept 2026-12-03
- The surface drift end runs first on every step, airborne included, pays nothing and counts one (drive_state.cpp:75) · kept 2026-12-03
- The end-speed check (strict `<` against `drift_min_speed × drift_end_speed_frac`) runs in the air too and reads the snapshot speed before the speed law · kept 2026-12-03
- Takeoff detected through `was_grounded` on the first airborne step; the air yaw seed is the last ground yaw (drift or steering), clamped to ±`air_yaw_max` (drive_state.cpp:90, :114) · kept 2026-12-03
- `reset()` and `dispose()` clear the air yaw and last ground yaw and set grounded to true (`clear_air()`) · kept 2026-12-03
