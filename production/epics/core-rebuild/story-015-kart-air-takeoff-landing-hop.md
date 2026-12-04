# Story 015: KartBody air: takeoff, landing and hop

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-11, AC-14; Track Collision AC-5; ADR-0003 Validation Criteria (ramp lip, hop with `hop_speed > 0`)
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

- [ ] **Takeoff threshold and landing.** A 0.46 m drop in one tick gives a took-off event, a 0.44 m drop does not; launched with 5 m/s along up onto level ground, the kart lands after 0.50 s +/- 1 tick with impact 5.0 +/- 0.2 m/s and `airtime` reported, and `speed` after landing = velocity · heading (Kart Physics AC-11).
- [ ] **Ramp lip.** A ramp lip at 26 m/s takes off, and the landing reports airtime and impact (Kart Physics AC-14).
- [ ] **Hop.** With `hop_speed > 0` (test fixture only), a hop is an explicit takeoff on the same tick, the ride clamp is bypassed for that tick, `EV_TOOK_OFF` and `EV_HOP_AIRBORNE` are set and `hop_airborne` at landing (ADR-0003 Validation Criteria).
- [ ] **Surface in the air.** An airborne kart keeps its last surface id; landing on mud switches to mud on that tick (Track Collision AC-5).

---

## Implementation Notes

- Event bits are written into the snapshot and copied into `DriveState` at step 13 (ADR-0003 v4); the trick boost that reads them is story 019.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 019: trick boost payout.
- Story 021: landing back on a moving platform.

---

## Files

- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (takeoff, landing, hop, air surface, read seams)
- `tests/unit/kart/kart_body_air_test.gd` (new)
- `tests/unit/kart/kart_fixtures.gd` (ramp_lip_ground, ledge_ground)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_body_air_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-03)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-014-kart-wall-response.md`
- Unlocks: `production/epics/core-rebuild/story-019-drive-trick-and-pads.md`, `production/epics/core-rebuild/story-021-kart-moving-platforms.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) GDD §3.1.9, E-30 and P9 described the hop as going through the gap path; the code follows ADR-0003 v4 §3 (explicit takeoff) and the GDD was aligned on the owner's yes 2026-12-03; (2) ADR-0003 §5 hop wording, landing at gap <= 1e-4 m and the §8 EV_LANDED payload (`land_hop_airborne`) amended 2026-12-03; (3) the final regression had `item_net` fail once and pass on re-run alone, the frozen-game flake TD-014 (occurrence added); (4) `step_intent` length logged as TD-021; the landing branch versus a future ground launch logged as TD-022; (5) story 019's QA cases must cover the hop-only no-trick rule and the step-13 copy (note added to story 019). Advisory test gaps (QL): a hop on a grounded no-ray tick, the 0.44 m case's ride_offset assert, exact epsilon boundaries.
**Test Evidence**: tests/unit/kart/kart_body_air_test.gd (14 tests); production/qa/evidence/core-rebuild-story-015/ (final_codes.txt: parse, build, check, core_greps, exit_safety, unit 700/700 all 0; regression 9/10 with the item_net flake, rerun_item_net_codes.txt 0; mutation_codes.txt: 3 mutations each caught; golden unchanged). Commits 66d06e8, 80eb3ce.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: APPROVE, 3 doc should-fix items applied 2026-12-03); qa-lead (QL-TEST-COVERAGE: ADEQUATE); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- Landing at gap <= `LANDING_GAP_EPSILON` = 1e-4 m, a named numeric guard (kart_body.h:105, kart_body.cpp:684) · kept 2026-12-03
- Every takeoff folds `up × ride_velocity` into `velocity`; `ride_velocity` keeps its value in the air and is reset at landing (kart_body.cpp:578, :597) · kept 2026-12-03
- "New up" at landing is the landing contact normal; impact and the along-up removal use it (kart_body.cpp:599) · kept 2026-12-03
- Impact taken relative to `support_velocity` (zero on static ground; the mover subtraction is story 021) (kart_body.cpp:600) · kept 2026-12-03
- `speed` taken after the basis rebuild on the landing tick, from the heading that tick publishes (kart_body.cpp:716) · kept 2026-12-03
- Hop priority: a takeoff by gap or no ray hit on the hop tick wins; a hop needs grounded with rays hitting; only the ceiling is skipped on the hop tick, the floor at 0 stays (kart_body.cpp:585, :676, :694) · kept 2026-12-03
- The landing payload (`land_airtime`, `land_impact`, `land_hop_airborne`) lives until `clear_events()` or `place()` (kart_body.cpp:993) · kept 2026-12-03
- New read seams `get_air_time`, `is_hop_airborne`, `get_land_airtime`, `get_land_impact`, `get_land_hop_airborne`; snapshot layout unchanged (kart_body.h:261-269) · kept 2026-12-03
- `hop_airborne` is cleared by a non-hop takeoff and at landing (kart_body.cpp:572, :607) · kept 2026-12-03
- `air_time` counts the landing tick, as frozen, and resets at landing · kept 2026-12-03
- AC-11's "launched with 5 m/s along up" uses a hop with `hop_speed` 5 as the launch, since no launch event exists yet (kart_body_air_test.gd) · kept 2026-12-03
- Story 014 air behaviours unchanged: turnback during wall_slide_time in the air; applied grip reads 0 after an airborne tick · kept 2026-12-03

- Note 2026-12-04 (story 021, owner-approved): the platform tests in `tests/unit/kart/kart_body_ground_test.gd` / `kart_body_air_test.gd` were re-fixtured for the platform carry (the platform moves during (0, DT/2), then holds); every asserted number is unchanged.
