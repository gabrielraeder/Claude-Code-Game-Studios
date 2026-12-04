# Story 018: DriveState hits, slowdown profiles and start boost

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-14 to AC-16
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Hit.** `hit()` during a tier-3 drift -> no boost paid, `boost_time` 0, no control for 1.1 s (Cart) / 1.25 s (Bike) +/- 1 tick; a second `hit()` during the spin returns false (Driving & Drift AC-14).
- [x] **Slowdown profile.** Cart, slowdown profile 2 from 26 m/s -> speed never below 7.235 m/s, and the profile ends after 0.6 s (Driving & Drift AC-15).
- [x] **Start.** Start level 3 -> `boost_time` 2.0 s; stall -> throttle ignored for 1.0 s +/- 1 tick with steer still working; level 4 -> ignored (Driving & Drift AC-16).

---

## Implementation Notes

- Port the start and slowdown functions as reference only; `HitSlowdownProfile` is shared data in `src/data/`.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 053: which items call `hit()`.

---

## Files

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (hit and spin, slowdown profiles, race start and stall, control gating, pending hit event)
- `tests/unit/drive/drive_hits_start_test.gd` (new)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_hits_start_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-017-drive-drift-end-and-merge.md`
- Unlocks: `production/epics/core-rebuild/story-019-drive-trick-and-pads.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory: (1) start level and hits are not wired into RaceSim yet (race-start system / story 053); (2) GDD AC-15 / §4.10 wording, E-24 (out-of-range level not recorded) and a "new slowdown replaces a running one" row go into the GDD (owner-approved 2026-12-04); (3) story paths were stale: the code is native `DriveState`, tests under `tests/unit/drive/`.
**Test Evidence**: tests/unit/drive/drive_hits_start_test.gd (34 tests); production/qa/evidence/core-rebuild-story-018/ (unit 870/870, regression 10/10, golden unchanged, 6 + 5 mutations caught). Commits b6db498, ee8449b, 724a216, 1fc7cce.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, no must-fix, revised); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 724a216); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- Suite at `tests/unit/drive/drive_hits_start_test.gd` (native DriveState), not `tests/unit/driving/` · kept 2026-12-04
- One `apply_start(level, stalled)`, `hit() -> bool`, `apply_hit_slowdown(index)`, `start_hit_immunity()` plus read seams; `*_native` entries for RaceSim / story 053 · kept 2026-12-04
- `DriveControls` / `read_controls` gating: the drift button is read always, the start needs control · kept 2026-12-04
- The frozen "control lost pays the drift" path is kept but unreachable · kept 2026-12-04
- `hit()` reports DRIFT_ENDED at once and again as a pending bit in the next `drive()`; `reset()` drops pending bits · kept 2026-12-04
- A hit while not drifting sends no drift event; `hit()` does not start immunity (frozen + GDD) · kept 2026-12-04
- The slowdown timer counts only while grounded; a new profile replaces a running one; a zero-duration profile stops a running one and the index reads -1 · kept 2026-12-04
- An out-of-range start level is ignored and not recorded, but a stall still applies · kept 2026-12-04
- Spin drag runs after the reverse limit in the speed step; test floors use float32-packed values; no new data fields · kept 2026-12-04
