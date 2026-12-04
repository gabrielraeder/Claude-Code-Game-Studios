# Story 016: DriveState drift start, charge, tiers and release

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-6 to AC-9
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Start gate.** With the drift button held: speed 12.0 or steer 0.30 -> no drift; speed 12.01 and steer 0.31 -> drift starts and emits `drift_started(+1)` (Driving & Drift AC-6).
- [x] **Tier timing.** Cart, neutral steer: tier 1 at 0.9 s, tier 2 at 1.9 s, tier 3 at 3.0 s; Cart fully in: 0.5625 / 1.1875 / 1.875 s; Bike fully in: 0.368 / 0.789 / 1.263 s; each +/- 1 tick (Driving & Drift AC-7).
- [x] **Release.** Release at tier 1 / 2 / 3 -> `boost_time` 0.7 / 1.1 / 1.6 s and `drift_ended(t, s)` with those values; at tier 0 -> `drift_ended(0, 0.0)` and `boost_time` unchanged (Driving & Drift AC-8).
- [x] **Drift yaw.** At steer = -dir, 0, +dir: Cart 0.40 / 1.25 / 2.10, Bike 0.65 / 1.60 / 2.55 rad/s (× `drift_dir`), never the opposite sign (Driving & Drift AC-9).
- [x] **Grounded steering (added 2026-12-03, owner).** Not drifting, full steer on road: Cart at 26.0 m/s → 1.61 rad/s; Cart at 3 m/s → 1.110 rad/s; Bike at 24.96 m/s → 2.2 rad/s; Cart on mud at 26 m/s → 1.2075 rad/s (steer_mult); sign follows steer and `sign(v)` when reversing; ±0.001 rad/s (Driving & Drift §4.3; no GDD AC names it). The golden run hash changes on purpose (its scripted driver steers) and is re-recorded with the reason.
- [x] **Drift yaw data check (added 2026-12-03, owner).** The vehicle loader refuses `drift_yaw_range >= drift_yaw_base` on both sides (GDScript and native), so AC-9's "never the opposite sign" does not rest on the shipped data alone (GDD E-4).

---

## Implementation Notes

- Port the drift block and steering curve from the frozen `tick()` as reference only; values from the forked vehicle data.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 017: drift end conditions, air drift and boost merge.

---

## Files

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (drift start, charge, tiers, release, drift yaw and grip, grounded steering, helper split)
- `native/src/kart/vehicle_params.h`, `native/src/kart/vehicle_params.cpp`, `src/data/vehicle_stats.gd` (drift yaw load check)
- `tests/unit/drive/drive_drift_test.gd`, `tests/unit/drive/drive_steer_test.gd` (new)
- `tests/unit/drive/drive_speed_test.gd`, `tests/unit/kart/vehicle_data_fork_test.gd`, `tests/unit/race/race_sim_drive_wiring_test.gd` (golden re-recorded)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_drift_test.gd`, `tests/unit/drive/drive_steer_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-03)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-011-drive-state-speed-and-surfaces.md`
- Unlocks: `production/epics/core-rebuild/story-017-drive-drift-end-and-merge.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 6/6 passing (4 original + 2 added by the owner 2026-12-03: grounded steering, drift yaw load check; none deferred)
**Deviations**: Advisory: (1) scope added on the owner's yes: grounded steering (driving GDD §4.3, which no story owned) and the `drift_yaw_range < drift_yaw_base` load check; (2) the RaceSim golden run hash was re-recorded on purpose (e657fbd7… → 1714af9c…, grounded steering; equal on 2 runs; commit e5f8e4a); (3) GDD §4.3 mud example corrected 1.21 → 1.2075; (4) RaceSim snapshot field 18 (drive state id) is still not wired, so a drift is not visible in `snapshots()`; (5) GDD open decision D4 (held vs fresh press) stays level-triggered, the frozen behaviour; (6) drive events are cleared at the start of each `drive()`: the consumer wired later (story 017 / RaceSim) must read them once per tick after `drive()` (LP advisory 5).
**Test Evidence**: tests/unit/drive/drive_drift_test.gd (30 tests), tests/unit/drive/drive_steer_test.gd (9 tests), vehicle_data_fork_test.gd bad cases; production/qa/evidence/core-rebuild-story-016/ (revise_final_codes.txt: parse, build, check, core_greps, exit_safety all 0, unit 739/739, regression 10/10; mutation_codes.txt and revise_mutation_codes.txt: 7 mutations all caught; revise_golden_*). Commits d08c6ca, 4524d3d, 48d5790, e5f8e4a, c9029a5.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, findings 1-4 revised 2026-12-03 on the owner's yes); qa-lead (QL-TEST-COVERAGE: GAPS, gaps 1-4 closed, gap 5 accepted as the frozen order); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- Drift events as a DriveState bit field `get_drive_events()` (`DRIVE_EV_DRIFT_STARTED`, `DRIVE_EV_DRIFT_ENDED`) with payload getters, no Godot signal; not the ADR-0003 §8 snapshot bits; cleared at the start of each `drive()` (drive_state.h:35, drive_state.cpp) · kept 2026-12-03
- Steer start gate compared at float32 precision, so a float32 0.30 does not start a drift (drive_state.cpp) · kept 2026-12-03
- Drift button held = row value > 0; a non-finite row is refused by the bound `drive()` and RaceSim `step_drive` (drive_state.cpp) · kept 2026-12-03
- `boost_time` after a release step reads the paid value minus that step's countdown (frozen order); the event payload is exact · kept 2026-12-03
- Step order: start, release, speed law, yaw and grip, charge, boost countdown (frozen `tick()`); the start step charges · kept 2026-12-03
- The start gate checks `surface.drift_allowed` (GDD §3.1.5); surface drift ends stay story 017 · kept 2026-12-03
- Drift grip applied while drifting, times the surface grip_mult (GDD §3.1.4) · kept 2026-12-03
- Charge runs in the air; drift yaw only on the ground (air yaw is story 017); a release in the air pays · kept 2026-12-03
- `end_drift(bool pay)`, only called with true until story 017 · kept 2026-12-03
- Grounded steering reads this step's speed after the speed law (frozen order); sign(0) = +1; NaN ratios read 0 and infinite ones clamp to 1 (drive_state.cpp:93, :175) · kept 2026-12-03
- `drive_native` split into private helpers `surface_in_force`, `try_start_drift`, `step_speed`, `write_intent`, `drift_yaw`, `steer_yaw`, `charge_drift`; `end_drift` and `clear_drift` private · kept 2026-12-03
- Story 011's `drive_speed_test.gd:458` yaw assert changed to "a right steer gives a negative yaw" · kept 2026-12-03
