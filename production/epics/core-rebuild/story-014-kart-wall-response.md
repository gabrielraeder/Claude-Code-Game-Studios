# Story 014: KartBody wall response: impact, scrape, rebound, turnback

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-2 to AC-5, AC-9; Track Collision AC-8, AC-9; ADR-0003 Validation Criteria (wall rebound, threshold `>=`, turnback)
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

- [ ] **Impact.** Cart at 20 m/s into a vertical wall at 90°, cooldown clear: `speed` 8.00 +/- 0.01, `wall_slide_time` 0.25 s, `wall_cooldown` 0.5 s, hard wall-hit event; Bike 6.00 +/- 0.01. At exactly `wall_impact_threshold_angle` it counts as an impact (`>=`) (Kart Physics AC-2; ADR-0003).
- [ ] **Scrape and cooldown.** Cart at 20 m/s at 25.0° -> 18.29 +/- 0.01 (impact); at 24.9° -> scrape × (1 - 0.8 × 0.45 × W / 60); a second 90° hit 0.4 s after the first -> scrape only, at 0.5 s -> impact; for 0.25 s after an impact the grip applied is <= 2.2 even when `intent.grip` = 9 (Kart Physics AC-3, AC-4, AC-5).
- [ ] **Wall attributes.** Rough (2.0) vs standard (1.0) wall, Cart at 26.0 m/s, 5° graze, 1 tick: 25.307 and 25.653 m/s +/- 0.001 (Track Collision AC-8).
- [ ] **Rebound and turnback.** 10 m/s into a standard wall with bounce 1.0 gives outgoing normal speed 4.0 (Cart) / 9.0 (Bike) +/- 0.01, bounce 0 removes it only; a kart scraping at 20° turns toward the tangent at no more than `turnback_rate × dt` per tick and is not wall-stuck after 1 s. The rebound is read from data (`bump_knockback` per vehicle, `bounce_mult` per wall attribute; P1 = C, P2 = B, ADR-0003 v4 §5) and the factor `1 + (bump_knockback − 1) × bounce_mult` is clamped to [1, 2] (Track Collision C5 = B, owner 2026-12-03): Cart on a bounce 10 wall leaves at 10.0 +/- 0.01 (Kart Physics AC-9; Track Collision AC-9; ADR-0003).

---

## Implementation Notes

- Scrape drag and bounce come from `WallAttrSet` by `wall_attr` id (story 002).
- P1/P2 are decided (ADR-0003 v4 §5) and C5 = B (owner 2026-12-03); bounce and turnback values stay in data.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 013: the slide loop and push-out geometry.

---

## Files

- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (wall response, rebound clamp, E-24 checks)
- `native/src/kart/vehicle_params.h`, `native/src/kart/vehicle_params.cpp`, `native/src/kart/kart_data_check.h` (wall angle load checks)
- `src/core/collision/wall_attr.gd`, `src/core/collision/wall_attr_set.gd` (pack_native, E-24 refusal, bounce check)
- `src/data/vehicle_stats.gd` (wall angle load checks)
- `tests/unit/kart/kart_body_wall_response_test.gd` (new)
- `tests/unit/kart/kart_body_slide_test.gd`, `tests/unit/kart/vehicle_data_fork_test.gd`, `tests/unit/collision/surface_and_wall_registries_test.gd`
- `tests/unit/collision/fixtures/wall_attr_set_scrape_{below,at,above}_limit.tres` (new)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_body_wall_response_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-03)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-013-kart-wall-slide-and-pushout.md`
- Unlocks: `production/epics/core-rebuild/story-015-kart-air-takeoff-landing-hop.md`, `production/epics/core-rebuild/story-022-kart-contact-local.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) RaceSim does not pass the course WallAttrSet yet, so races use identity walls; rough walls are proven at unit level only (TD-020); (2) GDD and ADR text drift (P1/P2 still "open", Track Collision §4.3 bounce formula, AC-9 "behind a flag") fixed in c215d5d with the owner's C5 = B decision (rebound factor clamped to [1, 2], E-24 refused at load); (3) the wall timers age between steps 3 and 4, not at step 8 (ADR-0003 §4 amended 2026-12-03). TD-015 resolved by this story.
**Test Evidence**: tests/unit/kart/kart_body_wall_response_test.gd (43 tests), plus kart_body_slide_test.gd, vehicle_data_fork_test.gd and surface_and_wall_registries_test.gd additions; production/qa/evidence/core-rebuild-story-014/ (revise_final_codes.txt: parse, check, core_greps, exit_safety, unit 680/680, regression all PASS, golden unchanged; mutations `>=`→`>`, clamp, both E-24 checks and the max-angle check all killed). Commits 4e87145, c215d5d, dd7f8fa, 34de594.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, all three should-fix items revised 2026-12-03 on the owner's yes); qa-lead (QL-TEST-COVERAGE: GAPS, gaps 1-7 and 9 closed, gap 8 closed by the C5 decision); engine check by godot-gdextension-specialist: no problems (its divide-by-zero note closed by the wall angle load checks)

## Calls beyond the design
- New API `KartBody.set_wall_attrs` / static `validate_wall_attrs` fed by `WallAttrSet.pack_native()` (native/src/kart/kart_body.cpp, src/core/collision/wall_attr_set.gd); RaceSim wiring is TD-020 · kept 2026-12-03
- Unknown id or `WALL_ATTR_NONE` reads the identity attribute; a `WALL_ATTR_NONE` contact is a scrape with no impact, rebound or turnback (kart_body.cpp) · kept 2026-12-03
- The response runs once per tick, on the first contact moving into the wall (`v_into > 0`); a resting contact does not use it up (kart_body.cpp; GDD §3.1.5 and ADR-0003 §5 amended) · kept 2026-12-03
- Incidence angle from the velocity relative to the wall, flattened onto the up plane (kart_body.cpp) · kept 2026-12-03
- Named guards `WALL_ANGLE_SPEED_EPSILON` 1e-4 m/s, `WALL_ANGLE_SNAP_DEG` 1e-4°, `WALL_TIMER_EPSILON` 1e-9 s (kart_body.h) · kept 2026-12-03
- Wall timers age after the grip clamp reads them and before the wall phase (kart_body.cpp; ADR-0003 §4 amended) · kept 2026-12-03
- A touch (fraction 1.0) is a scrape with no rebound (kart_body.cpp) · kept 2026-12-03
- Rebound also applies to resting and push-out contacts; story 013's flush-resting test moved to a bounce-0 table, with a bounce-1 companion test (kart_body_slide_test.gd) · kept 2026-12-03
- `EV_WALL_TOUCH` (bit 2) and `EV_WALL_IMPACT` (bit 3) are exclusive in a tick; `wall_angle` only through `get_wall_angle()` (kart_body.h) · kept 2026-12-03
- Turnback: a resting touch turns at the 0° rate (30°/s); a head-on tie turns toward up × n; heading turned after the wall phase; only the rate resets, the tangent keeps its last value; an airborne kart can still turn during slide time (story 015 note) (kart_body.cpp) · kept 2026-12-03
- `place()` clears all wall response state but keeps the attribute table (kart_body.cpp) · kept 2026-12-03
- Applied grip reads 0 after an airborne tick (kart_body.cpp) · kept 2026-12-03
- Rebound factor clamp bounds as named rule constants `REBOUND_FACTOR_MIN/MAX` (kart_body.h:87-88) · kept 2026-12-03
- E-24: the table check uses the GDD bound 75 (`WALL_SCRAPE_DRAG_MULT_LIMIT`, `WallAttrSet.SCRAPE_DRAG_MULT_LIMIT`); `set_wall_attrs` also checks the exact per-vehicle bound `drag × max(1, wall_scrape_friction_mult) × W ≥ SIM_HZ` (kart_body.cpp:825) · kept 2026-12-03
- `WallAttrSet.load_checked` also refuses a non-finite or negative `bounce_mult` (wall_attr_set.gd:113) · kept 2026-12-03
- Vehicle wall angles capped at `WALL_ANGLE_MAX_DEG` = 90 (vehicle_params.h:38, vehicle_stats.gd:238) · kept 2026-12-03
- Test thresholds `FADE_REST_TICKS` = 20 and `ALONG_WALL_MIN` = 1.0 m (kart_body_wall_response_test.gd:97, :115) · kept 2026-12-03
