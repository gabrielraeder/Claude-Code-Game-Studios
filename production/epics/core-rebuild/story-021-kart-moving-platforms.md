# Story 021: KartBody moving platforms

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-15, AC-16, AC-17; ADR-0003 Validation Criteria (platforms)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted); ADR-0002: Collision Backend and Surface Attributes (Accepted)
**ADR Decision Summary**:
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.
- ADR-0002: Jolt, used only through `PhysicsServer3D`: a RefCounted `CollisionQuery` owns a private space and server-created shapes and bodies, freed in a fixed order; ground is one concave shape whose surface id comes from the triangle `face_index`; walls are one body with one shape per wall attribute on their own layer; queries use the 4.8 non-allocating `_into` methods; moving colliders are evaluated analytically from keyframed pose curves. Budget: collision <= 0.3 ms p95 per tick for 12 karts (spike: 0.06 ms median).

**ADR Version**: ADR-0003 2026-11-22; ADR-0002 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists. Jolt 5.6.0 in 4.8. Unit tests are valid only once the main project pins Jolt. `face_index` needs the project setting the load check tests for. Use the 4.8 `_into` query methods (non-allocating); no Dictionary query forms in per-tick code. Probe evidence: `prototypes/collision-spike/out/probe_adr2.txt`.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Leave and land back.** Leaving a moving platform and landing back on it with no input: speed relative to the platform unchanged within 1e-3 (no velocity double-counted) (Kart Physics AC-15).
- [x] **Carried.** Parked on a platform rotating at 1 rad/s, 5 m from the axis: radius kept within 1 mm over 600 ticks and heading turns with the platform; on a translating platform, zero relative drift (Kart Physics AC-16).
- [x] **Mover shove.** A mover moving into the kart sets `started_inside`, and the shove lands in `knock` (capped at 16 / 22), not in `velocity` (Kart Physics AC-17).

---

## Implementation Notes

- Platforms carry the kart by pose delta from `mover_pose` (story 005), not by velocity integration (ADR-0003 Summary).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 052: Castle movers re-authored.

---

## Files

- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (platform carry by pose delta, support fold at takeoff and on leaving a carried mover, mover shove into knock, support exclusion and start lift while carried; get_knock, get_carry, get_support_velocity)
- `tests/unit/kart/kart_body_platform_test.gd` (new, 34 tests)
- `tests/unit/kart/kart_body_ground_test.gd`, `tests/unit/kart/kart_body_air_test.gd` (4 tests from stories 010/015 re-fixtured: the platform moves during (0, DT/2), then holds; asserted numbers unchanged; owner-approved 2026-12-04)
- Evidence: `production/qa/evidence/core-rebuild-story-021/`

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_body_platform_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-005-collision-movers.md`, `production/epics/core-rebuild/story-015-kart-air-takeoff-landing-hop.md`
- Unlocks: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04): (1) moved to story 022: the wall response while carried uses world-frame velocity; knock into a wall removed; snapshot velocity frames and the SNAP_KNOCK slot; (2) the held/frozen carry window goes to story 051; (3) driving onto a moving platform while grounded keeps world velocity as the relative one (a world-speed jump): TD-025, decided with story 052; (4) a fast-falling platform keeps the kart stuck to it (kept; story 052 decides); (5) the shove decays on its own tick, so a snapshot shows cap × 0.9048 (GDD §4.13 note); (6) the shove after a full push-out is intermittent (accepted); (7) 4 tests of closed stories 010/015 re-fixtured, numbers unchanged (noted on both); (8) AC-16 far from the origin: 0.52 mm radius drift at 800 m, under 1 mm.
**Test Evidence**: tests/unit/kart/kart_body_platform_test.gd (34 tests); production/qa/evidence/core-rebuild-story-021/ (final on 7d5545f: unit 1152/1152, regression 10/10, golden unchanged; mutants 10/10 first pass, 13/13 revise, 2/2 snap follow-up, each killed by its intended test). Commits 70b2fe1, 572dd5a, 413bb3e, cd1eeb1, 7d5545f.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, F1-F3 fixed in 413bb3e); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 413bb3e/cd1eeb1); engine check by godot-gdextension-specialist: no defects (tick-0 and det guards added)

## Calls beyond the design
- The carry applies only if the kart was grounded on a mover the previous tick, by pose delta composed in double with the true inverse; a singular pose (|det| <= 1e-12, `POSE_DET_EPSILON`) uses the identity · kept 2026-12-04
- The ride spring's previous contact point is carried with the platform · kept 2026-12-04
- The full support velocity, vertical part included, is folded in on leaving a carried mover (takeoff or a grounded switch away), from `mover_point_velocity(carried_id, ...)` · kept 2026-12-04
- The shove is the mover velocity along the face normal, in push-out only; the knock cap applies to the total; knock applies in the air too · kept 2026-12-04
- A carried tick starts its sweep 2 wall skins above the platform; the support's top is told from its side by n·up >= 0.3 (`SUPPORT_TOP_MIN_UP_DOT`); the carried support never depenetrates, guards, shoves or responds as a wall · kept 2026-12-04
- No carry at t < SIM_DT · kept 2026-12-04
- Knock snaps to zero below `KNOCK_SNAP_SPEED` 1e-3 m/s (numeric guard) · kept 2026-12-04
- No velocity subtraction on a grounded switch onto a mover (TD-025) · kept 2026-12-04
- Test choices: AC-15 uses a hop with `hop_speed` 5 in test data only; the tilted test uses 35°; low platforms at x = 100 away from the load probe; Test A uses a 0.6 m drop · kept 2026-12-04
