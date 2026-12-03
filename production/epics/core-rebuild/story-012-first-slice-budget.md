# Story 012: First-slice budget: KartBody + drive() vs 0.3 ms

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0003 Migration Plan order step 2 (measure body + `drive()` against 0.3 ms in the first slice); Kart Physics AC-28 (first half); `architecture.md` Performance Budgets
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Measured.** 12 `KartBody` + `DriveState.drive()` in a running tree on the test mesh (story 007's mesh), scripted inputs, 1 lap: p95 per tick <= 0.3 ms on the owner's PC, debug editor build accepted as an upper bound until 4.8 export templates exist (ADR-0003 Migration Plan; Kart Physics AC-28).
- [ ] **Drive wiring (story 011 review).** `RaceSim` feeds `DriveState` from the body, not from test seams: before each `drive_native` call it copies the body's speed, grounded flag and up into the `DriveState` snapshot (`DriveState::set_snapshot` fields) and passes the body's surface id as the `surface_id` argument, on the same tick; a test shows a kart on grass settling at 14.158 +/- 0.01 m/s through `RaceSim`, not through the per-object API. The drive stage is built once per slot with `DriveState.create` and `reset()` at the start and at a respawn.
- [ ] **Separated.** Collision time inside the same run is reported as its own stage and stays inside its 0.3 ms (ADR-0002).
- [ ] **Decision on a miss.** The report (`production/qa/evidence/core-rebuild-story-012/first-slice-bench.md`) records median, p95, machine, build and command; if p95 > 0.3 ms it names the three hottest functions (profiler shares) and a technical-director decision is logged before story 013 starts.

---

## Implementation Notes

- This is the early warning on the kart budget: run it before walls, air and contact are added.
- Use `tools/profile_tick.gd`-style stage stamps; profiler numbers are used as shares only (the profiler inflates time).
- **DriveState wiring contract (story 011 review):** (1) `DriveState` reads the snapshot fields it needs (speed, grounded, up) from the body and takes the surface id as an argument, so the copy happens in `RaceSim`; (2) `drive_native` takes a row of `DRIVER_STRIDE` floats and a finite dt, does nothing on an unbuilt object, and reads a NaN as 0; the bound `drive` checks these, `drive_native` does not; (3) `reset()` keeps the unknown-surface debug count, `clear_unknown_surface_count()` clears it; (4) yaw is 0 and `hop` is false until story 016, grip is the grounded vehicle grip times the surface multiplier, 0 in the air.
- **KartBody wiring contract (story 010 review):** `KartBody` is not wired into `RaceSim.step_bodies` yet. When it is: (1) a body that takes off stays airborne until story 015 adds landing, so the slice must keep karts grounded (no takeoff geometry) until then; (2) `RaceSim` calls `KartBody::clear_events()` once per tick, before `step_intent` (events accumulate and are never auto-cleared); (3) `RaceSim` validates the query, the cursor and the finite intent once at setup, so the guards in `step_intent` never fire in a correct run; (4) `write_row` writes the 20 approved snapshot fields only: `surface_id` and event bits wait for the owner's decision in `production/qa/evidence/core-rebuild-story-010/proposed-layout-amendment.md`.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 024: the full-feature re-measure and the contact budget.

---

## Files

*As built (commits b0f18d2, 07f07fa, 98a6500).*

- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (RaceSim owns one `KartBody` and one `DriveState` per non-remote slot; the drive and body hooks; the held-slot event fix N2)
- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (accessors RaceSim reads, the collision-time accessor); `native/src/core/stage_clock.h`; `native/src/register_types.cpp`
- `tests/unit/race/race_sim_drive_wiring_test.gd` (new), `tests/unit/race/race_sim_factory_test.gd`, `tests/unit/kart/kart_body_ground_test.gd`
- `tools/bench_first_slice.gd`, `tools/bench_first_slice.sh` (the budget bench; replaces the planned `tools/bench_kart.gd`, which was never made), `tools/race_sim_exit_probe.gd`, `tools/native_exit_safety.sh`, `tools/core_greps.sh`
- `docs/tech-debt-register.md`; `production/epics/core-rebuild/EPIC.md`
- `production/qa/evidence/core-rebuild-story-012/` (first-slice-bench.md, STATE.md, run logs, close evidence)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: the integration run named in the criteria; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-012/`
**Status**: [x] Created
- Tests: `tests/unit/race/race_sim_drive_wiring_test.gd` (grass 14.158 through RaceSim, same-tick wiring, held-slot events, first-tick surface 0), `tests/unit/race/race_sim_factory_test.gd`, `tests/unit/kart/kart_body_ground_test.gd`.
- Report: `production/qa/evidence/core-rebuild-story-012/first-slice-bench.md` (12 karts, 72 us p95 spread, 65 us clustered, budget 300 us; bench DLL).
- Close evidence (2026-12-03): `close-suites-2026-12-03.txt`, `close-fix-n2-old-build-2026-12-03.txt` and `close-fix-n2-old-code-race-2026-12-03.txt` (N2 test fails on the old code), `close-fix-n2-new-build-2026-12-03.txt` and `close-fix-n2-new-code-race-2026-12-03.txt` (passes with the fix), `close-fix-build-2026-12-03.txt`, `close-fix-check-2026-12-03.txt`, `close-fix-core_greps-2026-12-03.txt`, `close-fix-exit_safety-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt` (628/628), `close-fix-regression-2026-12-03.txt` (10/10).

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-007-collision-benchmark.md`, `production/epics/core-rebuild/story-010-kart-body-ground-and-up.md`, `production/epics/core-rebuild/story-011-drive-state-speed-and-surfaces.md`, and `production/epics/core-rebuild/story-068-racesim-skeleton.md` (ADR-0007)
- Unlocks: `production/epics/core-rebuild/story-013-kart-wall-slide-and-pushout.md`

---

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory, accepted by the owner 2026-12-03: AC-1 was measured on the bench DLL on the owner's PC, not as a debug editor build; story 024 measures again.
**Test Evidence**: `tests/unit/race/race_sim_drive_wiring_test.gd`, `tests/unit/race/race_sim_factory_test.gd`; `production/qa/evidence/core-rebuild-story-012/first-slice-bench.md`, `close-suites-2026-12-03.txt`, `close-fix-n2-old-code-race-2026-12-03.txt`, `close-fix-n2-new-code-race-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt`, `close-fix-regression-2026-12-03.txt`
**Reviewed by**: lead-programmer (LP-CODE-REVIEW APPROVE, 2026-12-03); qa-lead QL-TEST-COVERAGE GAPS (Q1 addressed)
Run result: N/A — RaceSim is not instantiated by the game yet (composition root is story 050)

## Calls beyond the design
- Bench route: karts are re-placed every 40 m, because steering is not written until story 016 (`tools/bench_first_slice.gd`) · kept 2026-11-24
- Bots have a body but stay parked until story 054 (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- RaceSim's setup takes 4 optional keys: `slot_vehicles`, `config`, `surfaces`, `query` (`native/src/race/race_sim.cpp`, `create`) · kept 2026-11-24
- A disposed collision query refuses the whole tick at `begin_tick` (`native/src/race/race_sim.cpp`, `begin_tick`) · kept 2026-11-24
- A kart test matches a less specific error text (`tests/unit/race/race_sim_factory_test.gd`; a native fix can restore it later) · kept 2026-11-24
- N1: after `place`, the first drive tick reads surface 0 whatever is underneath; speed is 0 then; revisit in the respawn story. Pinned by `test_first_drive_tick_after_place_reads_surface_zero_whatever_is_underneath` (`native/src/race/race_sim.cpp`, `place`) · kept 2026-12-03
- N3: the bench's scripted inputs are tool constants (`tools/bench_first_slice.gd`) · kept 2026-12-03
- AC-1 performance accepted: 12 karts at 72 us p95 spread and 65 us clustered against 300 us, on the bench DLL; story 024 measures again (`production/qa/evidence/core-rebuild-story-012/first-slice-bench.md`) · kept 2026-12-03
