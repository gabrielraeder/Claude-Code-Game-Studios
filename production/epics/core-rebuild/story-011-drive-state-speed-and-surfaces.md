# Story 011: DriveState speed, cap and floor surfaces

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-1 to AC-5; ADR-0003 Migration Plan (`_update_speed` without slope gravity, `_update_surface`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Acceleration.** Cart, full throttle on road from 0: target speed reaches 26.0 m/s at 1.857 s +/- 1 tick and never exceeds 26.0; Bike reaches 24.96 m/s at 1.371 s +/- 1 tick (Driving & Drift AC-1).
- [ ] **Boost cap and decay.** With `boost_time > 0`, target speed never exceeds 35.1 (Cart) / 33.696 (Bike) m/s and reaches 35.1 from 26.0 in 0.217 s +/- 1 tick with throttle 0; from 35.1 with no boost the Cart returns to 26.0 in 0.506 s +/- 1 tick, monotonically (Driving & Drift AC-2, AC-3).
- [ ] **Floor surfaces.** Cart on grass at full throttle settles at 14.158 +/- 0.01 m/s, on mud at 10.211 +/- 0.01 m/s, with the surface looked up in `SurfaceSet` by the surface id passed as an argument, `drive(input_row, surface_id, dt)` (not read from `snapshot.surface_id`) (Driving & Drift AC-4).
- [ ] **No slope gravity.** On a stub snapshot with a 10° slope, `drive()`'s `target_speed` equals the flat-ground output (Driving & Drift AC-5).

---

## Implementation Notes

- `DriveState.drive()` re-implements the frozen control law in `src/gameplay/driving/`, re-typed against `KartSnapshot` / `KartIntent`; nothing is imported from `src/legacy/` (read `kart_sim.gd` as reference only).
- No numeric tuning literal other than 0/1/-1 in `drive()` (Driving & Drift AC-21).
- **Deviation (review):** ADR-0003 and this story say the surface is looked up by `snapshot.surface_id`; as built (ADR-0003 amended, ADR-0007) the surface id is an argument of `drive(input_row, surface_id, dt)` and the speed, grounded flag and up are DriveState snapshot fields. Story 012 owns the copy from the body (its acceptance criterion "Drive wiring").
- **Divergence from the frozen law, GDD Open decision D6:** `floor_drag_mult` (`base_cap = max_speed / max(floor_drag_mult, 1)`) is not implemented; the base cap is `max_speed`. Its frozen source was never traced (INTENT UNKNOWN), so no shipped value is known to lower the cap. **Closed:** D6 not applied (owner, 2026-11-24 kept; 2026-12-03 GDD aligned, term removed from GDD §3.1.2 and §4.1).
- The GDD AC-3 example (0.506 s) assumes throttle held (with throttle 0 coast drag adds 5 m/s2 and the time is about 0.396 s). The test holds throttle. **Resolved:** GDD AC-3 says throttle held (owner, 2026-11-24, commit f0105e7).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 016-019: drift, boosts, hits, start, trick, pads.
- Story 020: slick tail, rubble, greps.

---

## Files

*As built (native, ADR-0007; the planned GDScript `src/gameplay/driving/` files were not written).*

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (new: `DriveState`, speed law in a PER_TICK region)
- `native/src/drive/surface_params.h`, `native/src/drive/surface_params.cpp` (new: packed `SurfaceSet` -> native table, validated)
- `native/src/register_types.cpp` (`DriveState` registered)
- `src/data/surface_type.gd`, `src/data/surface_set.gd` (additive: `pack_native()`, `NATIVE_ROW_KEYS`, `NATIVE_SCHEMA_VERSION`)
- `tests/unit/drive/drive_speed_test.gd`, `tests/unit/drive/drive_fixtures.gd` (new, 42 cases; 44 after the 2026-12-03 review gaps: E-17 and the equal-cap tie)
- `tools/core_greps.sh`, `tools/native_negative_checks.sh` (two rules: no numeric literal in the drive PER_TICK region; drive names no CollisionQuery/KartBody/src/legacy)
- `native/src/race/race_sim.cpp` (review fix: the drive stage reads the body's surface id), `design/gdd/driving-and-drift.md` (D6 closed, AC-3 throttle held), `docs/architecture/adr-0003-kart-physics-model.md` (line 222 aligned to `drive(input_row, surface_id, dt)`, 2026-12-03)
- Commits: eadd8ab, 5eebcd1, 0f4c06d, 98a6500

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_speed_test.gd`, `tests/unit/drive/drive_fixtures.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created; 42 cases pass (`production/qa/evidence/core-rebuild-story-011/drive_test_r2_1.txt`); measured numbers in `measured_numbers.txt`. 2026-12-03 review gaps (E-17, equal-cap tie, fixture constants): 44 cases pass (`close-fix-drive-suite-rerun-2026-12-03.txt`); both new tests seen failing against a mutation (`close-fix-watch-fail-2026-12-03.txt`, `close-fix-watch-fail-equal-cap-2026-12-03.txt`). Close evidence (2026-12-03): `close-drive-suite-2026-12-03.txt`, `close-core-greps-2026-12-03.txt`, `close-fix-build-2026-12-03.txt`, `close-fix-check-2026-12-03.txt`, `close-fix-core_greps-2026-12-03.txt`, `close-fix-exit_safety-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt` (628/628 on the final DLL), `close-fix-regression-2026-12-03.txt` (10/10).

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-009-core-vehicle-data-and-kart-types.md`
- Unlocks: `production/epics/core-rebuild/story-012-first-slice-budget.md`, `production/epics/core-rebuild/story-016-drive-drift-tiers.md`

---

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: None open. The surface id as a `drive()` argument (ADR-0003 and this story's text) is aligned; GDD D6 is closed as not applied.
**Test Evidence**: `tests/unit/drive/drive_speed_test.gd`, `tests/unit/drive/drive_fixtures.gd`; `production/qa/evidence/core-rebuild-story-011/drive_test_r2_1.txt`, `close-drive-suite-2026-12-03.txt`, `close-core-greps-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt`, `close-fix-regression-2026-12-03.txt`
**Reviewed by**: lead-programmer (LP-CODE-REVIEW CONCERNS, revised 2026-12-03); qa-lead QL-TEST-COVERAGE GAPS (E-17, tie, fixtures addressed in 0f4c06d)

## Calls beyond the design
- Yaw rate is 0 and steering is not driven yet; drift arrives in story 016 (`native/src/drive/drive_state.cpp`) · kept 2026-11-24
- `floor_drag_mult` is not applied (GDD D6; the term is removed from the GDD) (`native/src/drive/drive_state.cpp`) · kept 2026-11-24
- An unknown surface id is treated as road and counted (GDD E-16 proposal) (`native/src/drive/drive_state.cpp`) · kept 2026-11-24
- The surface data is packed as float64 rows with 11 columns (`native/src/drive/surface_params.cpp`, `src/data/surface_set.gd`) · kept 2026-11-24
- AC-3 throttle held: the 0.506 s return from 35.1 to 26.0 m/s assumes the throttle held; with throttle 0 it is about 0.396 s (`tests/unit/drive/drive_speed_test.gd`, GDD AC-3) · kept 2026-11-24
- On the native path a NaN input reads as 0 and a bad `dt` as no time passing; the bound method refuses these loudly; RaceSim validates upstream (`native/src/drive/drive_state.cpp`, `drive_native`) · kept 2026-12-03
- The unknown-surface counter survives `reset()` and counts per tick, so a respawn does not hide bad ids (`native/src/drive/drive_state.cpp`) · kept 2026-12-03
