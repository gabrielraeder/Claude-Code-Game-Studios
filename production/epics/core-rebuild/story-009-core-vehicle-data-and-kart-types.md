# Story 009: Core vehicle data fork, KartIntent and KartSnapshot

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria); `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0003 Migration Plan order step 1; Driving & Drift AC-23
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Fork.** `assets/data/core/vehicles/armored_cart.tres` and the war-bike file equal the frozen `assets/data/vehicles/` files field by field for every existing field, and `bot_push_mult` is forked into `assets/data/core/kart_physics.tres`; the frozen files are untouched (ADR-0003 Migration Plan step 1).
- [ ] **Additive fields.** The new `VehicleStats` fields are added with defaults and `##` comments; the frozen game's golden traces still reproduce (ADR-0001 §9 additive rule).
- [ ] **Loader validation.** The loader rejects `drift_tier_times` that are not ascending and `drift_boost_times` with a count other than tiers + 1 (Driving & Drift AC-23).
- [ ] **Types.** `KartIntent` and `KartSnapshot` exist in `src/core/kart/` as preallocated RefCounted types with doc comments on every public field (snapshot: pose, speed, `surface_id`, event bits); no Dictionary fields.

---

## Implementation Notes

- Gameplay values are data-driven: every tuning number lives in the forked `.tres`, never in code.
- `KartSnapshot` is written by the body and read by `DriveState`; only the body mutates body state (ADR-0003 boundary).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 010: `KartBody` itself.
- Story 011: `DriveState`.

---

## Files

*Files changed, from commits 4ca68ae, a0b2934 and e739123 (the criteria text above is unchanged; the "Types" mapping to ADR-0007 is in `production/qa/evidence/core-rebuild-story-009/deviation.md`).*

- `src/data/vehicle_stats.gd` (additive fields, `pack_native()`, `layout_error()`; e739123: DRIFT_TIER_COUNT, E-23 and section 7 range checks)
- `src/core/kart/kart_physics_config.gd`, `src/core/kart/kart_data_loader.gd` (new; e739123: `pair_problem`, `load_vehicle(path, config)`)
- `native/src/kart/kart_intent.h`, `native/src/kart/vehicle_params.h`, `native/src/kart/vehicle_params.cpp`, `native/src/kart/kart_data_check.h`, `native/src/kart/kart_data_check.cpp` (new; e739123 adds the tier count, E-23 and range checks and the bound `DRIFT_TIER_COUNT`); `native/src/register_types.cpp`
- `assets/data/core/vehicles/armored_cart.tres`, `assets/data/core/vehicles/war_bike.tres`, `assets/data/core/kart_physics.tres` (new)
- `tests/unit/kart/vehicle_data_fork_test.gd`, `tests/unit/kart/kart_types_and_pack_native_test.gd` (new; e739123 extends the fork test)
- `tools/core_greps.sh`, `tools/native_negative_checks.sh` (autoload rule and its plants)
- `production/qa/evidence/core-rebuild-story-009/` (evidence), `production/epics/core-rebuild/EPIC.md` (row 12)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/vehicle_data_fork_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created. Tests: `tests/unit/kart/vehicle_data_fork_test.gd` and `tests/unit/kart/kart_types_and_pack_native_test.gd`. Evidence: `production/qa/evidence/core-rebuild-story-009/` (close evidence: `close-kart-suites-2026-12-03.txt`, `close-frozen-untouched-2026-12-03.txt`, and the `close-fix-*-2026-12-03.txt` gate outputs of the load-check fix pass)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-001-freeze-and-oracle.md` and `production/epics/core-rebuild/story-068-racesim-skeleton.md` (ADR-0007)
- Unlocks: `production/epics/core-rebuild/story-010-kart-body-ground-and-up.md`, `production/epics/core-rebuild/story-011-drive-state-speed-and-surfaces.md`, `production/epics/core-rebuild/story-043-snapshot-codec-v10.md`

---

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (no deferred items)
**Deviations**: Advisory, still open: the core_greps autoload rule looks only one level deep (`tools/core_greps.sh` around :285), as its own comment states. The "Types" mapping to ADR-0007 (native KartIntent, story-068 snapshot row) is in `production/qa/evidence/core-rebuild-story-009/deviation.md`; its snapshot gap (surface_id, event bits) was closed by 286f62b and b57d8dd. The wall_skin < radius pairing check is GDScript-only (`KartDataLoader.pair_problem`): no native class holds both vehicle and config yet.
**Test Evidence**: `tests/unit/kart/vehicle_data_fork_test.gd`, `tests/unit/kart/kart_types_and_pack_native_test.gd`; `production/qa/evidence/core-rebuild-story-009/close-kart-suites-2026-12-03.txt`, `close-frozen-untouched-2026-12-03.txt` and the `close-fix-*-2026-12-03.txt` gate outputs
**Reviewed by**: lead-programmer (LP-CODE-REVIEW APPROVE, round 2, 2026-12-03); qa-lead QL-TEST-COVERAGE GAPS (addressed 2026-12-03)

## Calls beyond the design
- Probe points from the wheel placement (cart 4 points, bike 2): `assets/data/core/vehicles/*.tres` `ground_probe_points` · kept 2026-11-24
- Vehicle values probe_lift 0.5, ride_snap_margin 0.3, sweep_center_height 1.0 (cart) and 0.85 (bike), up_smoothing 14, air_up_smoothing 5, hop_speed 0: `assets/data/core/vehicles/*.tres` and the defaults in `src/data/vehicle_stats.gd` · kept 2026-11-24
- kart_physics.tres values (3 sweeps, skin 0.02, push-out 0.25, margin 2.0, bot_push_mult 0.35): `assets/data/core/kart_physics.tres`, `src/core/kart/kart_physics_config.gd` · kept 2026-11-24
- Extra load checks (2 to 4 probe points, first tier > 0, tiers strictly ascending, bot_push_mult in [0, 1]): `src/data/vehicle_stats.gd` `layout_error()`, `native/src/kart/vehicle_params.cpp`, `src/core/kart/kart_physics_config.gd` · kept 2026-11-24
- Exactly 3 hit profiles and 4 start-boost entries: `HIT_PROFILE_COUNT`, `START_BOOST_COUNT` in `src/data/vehicle_stats.gd` and `native/src/kart/vehicle_params.h` · kept 2026-11-24
- "Types" met by the native KartIntent and the story-068 row (owner answer 3): `native/src/kart/kart_intent.h`, `production/qa/evidence/core-rebuild-story-009/deviation.md` · kept 2026-11-24
- NATIVE_SCHEMA_VERSION = 1: `src/data/vehicle_stats.gd`, `src/core/kart/kart_physics_config.gd`, `native/src/kart/vehicle_params.h` · kept 2026-12-03
- The data root `res://assets/data/core/`: `src/core/kart/kart_data_loader.gd` (CART_PATH, BIKE_PATH, CONFIG_PATH) · kept 2026-12-03
