# Story 013: KartBody wall slide loop and push-out

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-6, AC-7, AC-8; ADR-0003 Validation Criteria (push-out, inner corner, wall-top guard, slide-loop counter, touch rule)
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

- [ ] **Loop cap and touch.** The slide loop never runs more than 3 sweeps (counter), and a clear cast with a rest hit at `to` moves the full motion with no slide (Kart Physics AC-6).
- [ ] **Push-out.** A sphere started 0.3 m inside a vertical wall, a 45° sloped wall and an edge is pushed out by at most 0.25 m per tick and is clear within 2 ticks (the `d / (n·n̂_h)` formula); an inner corner clears in 2 push-out sweeps (Kart Physics AC-7).
- [ ] **Wall-top guard.** A kart over a wall top (`|n_h| < 0.3`) gets no horizontal push and no wall response, has `depenetrated` set with the guard cause, and no division by `n · n̂_h` occurs (Kart Physics AC-8).

---

## Implementation Notes

> **From the story 004 reviews (decided 2026-11-22):** `sweep_walls` reports a flush contact at `from` as `started_inside` (depth 0), so after a touch the next tick starts inside. The slide loop treats `started_inside` with depth <= `wall_skin` as a **resting contact**: no push-out sweep, no `depenetrated` event. Guard `wall_attr < 0` (`CollisionQuery.WALL_ATTR_NONE`: use the default attribute, treat the normal as unreliable). Branch on `started_inside`, never on `fraction == 0`. A touch (`fraction` 1.0) does not guarantee zero depth.

- Depth is computed (no depth field in `PhysicsGetRestInfoResult3D`); at an inner corner rest returns only the deepest contact, hence 2 push-out sweeps (ADR-0003 probes).
- Count `depenetrated` guard events per track; story 026 reports them.

- **Decided 2026-11-24 (owner, GDD 3.1.6):** resting (depth <= `wall_skin`) is checked before the wall-top guard; one push-out budget per tick is shared by all walls and a budget stop drops the rest of that tick's motion.
- **Resting contact and a second wall (review item 5).** The cast is blind from an overlapped start, so a resting contact first took the motion whole and a second wall ahead was entered by up to one tick of motion (0.43 m at 26 m/s), then pushed out next tick, a 6 cm jitter every other tick in a corner. Fixed at the root: a resting contact moves the sweep start `RESTING_CLEARANCE_SKINS` (2) x `wall_skin` clear of its wall (`WallLoop::nudge`, the kart itself is not moved) and sweeps the remaining motion again, inside the 3-sweep cap. Pinned by `test_resting_on_wall_a_while_driving_into_wall_b_stops_at_wall_b`.
- **Faces with |n_h| < 0.3 that a sweep touches or blocks (review item 7).** The kart is stopped (blocked) or takes the touch with no slide; the sweep sets the local event bit `EV_WALL_FACE_UNUSABLE` (bit 12) and counts it (`get_unusable_face_count()`), so story 026 can report them per track. Such a face should not exist on a baked track (GDD E-9 and E-14: floor-like faces belong on the ground layer; `track_check` is the gate). This is the E-11/E-14 note for the unusable-face case; the GDD itself was not edited.
- **Mover shove.** A mover moving into a kart at rest never becomes kart velocity (GDD 3.1.6 item 3: that shove is knock, story 021 (AC-17)): the velocity removal takes at most the kart's own speed into the wall.
- `speed` is not reduced near walls until story 014 (TD-015).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 014: speed loss, scrape, cooldown, rebound and turnback.

---

## Files

- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (wall slide loop, push-out, wall-top guard, resting contact, counters and event bits; the code is native, not `src/core/kart/kart_body.gd` as first planned)
- `tests/unit/kart/kart_body_slide_test.gd`, `.uid` (new: AC-6, AC-7, AC-8, the owner-decision boundaries, movers, floor-like faces, determinism; close pass 2026-12-03 adds the acute-wedge nudge test and the `CONTACT_POINT_EPSILON` guard test)
- `tests/unit/race/race_sim_wall_timing_test.gd`, `.uid` (new: collision stage is strictly below the body stage with walls in play)
- `tests/unit/kart/kart_fixtures.gd` (wall fixture helpers appended)
- `tests/unit/kart/kart_body_ground_test.gd` (close pass: shared with story 010, see its Files)
- `docs/tech-debt-register.md` (TD-015, speed near walls)
- `design/gdd/kart-physics.md` (3.1.6 step 0 resting re-sweep, Version History row 2026-12-03) and `docs/architecture/adr-0003-kart-physics-model.md` (section 8 bit 12 row and amendment line, 2026-12-03)
- Evidence: `production/qa/evidence/core-rebuild-story-013/` (run logs, `mutations.md` with M17 to M19, `measured.txt`, `close-fix-*-2026-12-03.txt`, `run_close_fix.sh`, `regression_close_fix/`)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_body_slide_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created: `tests/unit/kart/kart_body_slide_test.gd` (36 cases, all three criteria) and `tests/unit/race/race_sim_wall_timing_test.gd`; passing (full `tests/unit` 623/623 on 2026-12-03, regression 10/10). Mutations: `production/qa/evidence/core-rebuild-story-013/mutations.md` (19 breaks; M01 is an equivalent mutant, the rest are caught).

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-012-first-slice-budget.md`
- Unlocks: `production/epics/core-rebuild/story-014-kart-wall-response.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 3/3 passing (Kart Physics AC-6, AC-7, AC-8)
**Deviations**: advisory only, still open: speed is not reduced near walls until story 014 (TD-015). The `run_wall_phase` split, the nudge clear, the guard test, the cap mutation and the doc fixes of the owner decision of 2026-12-03 are done.
**Test Evidence**: `tests/unit/kart/kart_body_slide_test.gd`, `tests/unit/race/race_sim_wall_timing_test.gd`; gates in `production/qa/evidence/core-rebuild-story-013/close-fix-*-2026-12-03.txt`
**Reviewed by**: lead-programmer (LP-CODE-REVIEW CONCERNS, revised 2026-12-03); qa-lead QL-TEST-COVERAGE GAPS (addressed)

## Calls beyond the design
- One 0.25 m push-out budget per tick, shared by all walls (`WallLoop::push_left`, `kart_body.cpp` `push_out`) · kept 2026-11-24
- Resting is checked before the guard (`resolve_overlap`, `kart_body.cpp`) · kept 2026-11-24
- The into-wall velocity is removed on every contact, with the speed left to story 014 (`note_wall_contact`; TD-015) · kept 2026-11-24
- Sloped push-out depth is divided by |n_flat| (`push_out`) · kept 2026-11-24
- `WALL_ATTR_NONE` is passed through to story 014 (`get_wall_contact_attr`) · kept 2026-11-24
- `EV_DEPENETRATED` is always set together with its cause bit (`push_out`, `resolve_guard`) · kept 2026-11-24
- The resting nudge re-sweep (`WallLoop::nudge`, `resolve_resting`; GDD 3.1.6 step 0 amended) · kept 2026-12-03
- No further sweep at or below `WALL_MOTION_EPSILON` (`run_wall_phase`, `resolve_resting`) · kept 2026-12-03
- `EV_WALL_FACE_UNUSABLE`, local bit 12 (`kart_body.h`; ADR-0003 section 8 row added) · kept 2026-12-03
- The mover-velocity clamp: a mover's shove never becomes kart velocity, the knock is story 021 (AC-17) (`note_wall_contact`) · kept 2026-12-03
- The `get_unusable_face_count` accessor (`kart_body.cpp`) · kept 2026-12-03
- Test constants `TOUCH_MARGIN` 3e-5 and `MOVER_WALL_ATTR` 17 (`kart_body_slide_test.gd`) · kept 2026-12-03
- M01 as an equivalent mutant (`mutations.md`) · kept 2026-12-03
- The guard takes the remaining motion unswept (`resolve_guard`) · kept 2026-12-03
- Unusable faces, blocked or touch (`slide_blocked`, `resolve_swept`) · kept 2026-12-03
- `wall_cap_hits` counts only when motion is left (`run_wall_phase`) · kept 2026-12-03
