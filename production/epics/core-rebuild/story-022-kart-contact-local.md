# Story 022: Kart contact solver: local pairs and broadphase

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-18 to AC-21, AC-25; ADR-0003 Validation Criteria (pair restitution, both-local pairs, broadphase)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Head-on.** Two local Carts head-on at 20 m/s each: knock magnitude 16.0 each (capped), speed × 0.90 (Kart Physics AC-18).
- [x] **Mixed pair.** Cart vs Bike side contact closing at 8 m/s, both local: Cart speed × 0.92, Bike × 0.68; Cart takes 0.318 and Bike 0.682 of the separation in `pending_push`; no `position` write during contact; the pair is resolved once, each kart's knock uses its own `bump_restitution`, the vertical gate uses the smaller `bump_max_height_diff` (Kart Physics AC-19; ADR-0003).
- [x] **Weights and vertical gate.** Human Cart vs bot Cart: the human takes 0.259 of the separation (`bot_push_mult`); bot vs bot 0.5; karts 1.19 m apart along up touch, 1.21 m apart never touch (Kart Physics AC-20, AC-21).
- [x] **Broadphase.** The window is 4.7 m with a Cart in the race, and it finds the same pairs as brute force over a 12-kart race (zero misses) (Kart Physics AC-25).

---

## Implementation Notes

- `KartContactSolver` re-implements `_resolve_kart_contacts`, `_push_of`, `resolve_kart_contact` and `_take_bump` as ADR-0003 §7 changes them; reference only.
- Broadphase key is course distance; until Course Data exists, tests supply distances from the fixture.
- From story 021 (owner decisions 2026-12-04), to land here with tests:
  - While carried, `velocity` is relative to the platform. The wall response (`note_wall_contact` / `respond_to_wall`: `into`, angle, impact, turnback) must use the world-frame velocity (`velocity + support_velocity`) against a static wall (a kart on a ferry hitting a quay).
  - Remove the knock component driving into a wall (GDD kart-physics §3.1.5 item 5, `max(knock·n_h, 0)`), so a shove toward a wall does not keep pressing the kart into it.
  - Snapshot frames: `velocity` / `speed` are platform-relative while carried and world-frame in the air; closing-speed and bump maths must add `support_velocity`. Write the `SNAP_KNOCK` slot (currently 0; it is one float, so decide what it carries, e.g. `|knock|`) and check the golden hash.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 023: remote karts, events, merge, freeze.

---

## Files

*Changed by `/dev-story` (core-rebuild story 022). The planned `src/core/kart/kart_contact_solver.gd` became native per ADR-0007 (stage 6, `RaceSim::step_contact`).*

- `native/src/kart/kart_contact_solver.h` (new)
- `native/src/kart/kart_contact_solver.cpp` (new)
- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (pending_push, take_bump, bump cooldown, contact reads, world-frame wall response while carried, knock into wall removed, |knock| in the row)
- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (contact stage, SNAP_KNOCK, SNAP_FLAG_BUMPED, debug contact seams, unbound contact_knock/contact_speed)
- `native/src/race/race_layout.h` (snapshot slot comments)
- `native/src/kart/vehicle_params.cpp` (bump value ranges refused at load)
- `tests/unit/kart/kart_contact_local_test.gd` (new, 40 tests)
- `tests/unit/race/race_sim_factory_test.gd` (unbuilt refusal cases for the new seams)
- `production/qa/evidence/core-rebuild-story-022/` (gates, mutation pass)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_contact_local_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-014-kart-wall-response.md`
- Unlocks: `production/epics/core-rebuild/story-023-kart-contact-remote-and-events.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04): (1) E-22 normal fallback follows the GDD: centres offset on kart i's up plane, then kart i's right; `CONTACT_NORMAL_EPSILON` 1e-4 per the GDD; (2) lap length and `self_crossing` stay unwired until story 050 (comment at `contact.configure`); story 050 also cross-checks the broadphase by brute force on the real course and checks PROG_DISTANCE is per lap; (3) local contacts move to max-merge in story 023, and `pending_push` stays uncapped (a test shows it cannot pass a wall); (4) the planned GDScript `kart_contact_solver.gd` became native per ADR-0007; (5) release-DLL stage timing not measured (debug p95 2.2 µs against 200 µs).
**Test Evidence**: tests/unit/kart/kart_contact_local_test.gd (40 tests); production/qa/evidence/core-rebuild-story-022/ (final: unit 1224/0, regression 10/10 in revise_final_regression, golden and TD-024 prefix hash unchanged; mutants 20/20 first pass, 17/17 review batch, each killed by a named test). Commits 7aa56bc, 3027518, 4da850e, f5ae1c5.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 4da850e); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 4da850e); engine check by godot-gdextension-specialist (findings fixed in 4da850e)

## Calls beyond the design
- `SNAP_KNOCK` carries |knock| in m/s after contact (`race_layout.h`, `kart_body.cpp`) · kept 2026-12-04
- The vertical gate is measured along the lower slot's up; equal to the gate counts as touching (`kart_contact_solver.cpp`) · kept 2026-12-04
- Each kart uses its own `bump_full_impact_speed` and `bump_restitution` (`kart_contact_solver.cpp`) · kept 2026-12-04
- Knock still applies inside the 18-tick bump cooldown; the cooldown gates only speed loss and the bumped bit (`kart_contact_solver.cpp`, `kart_body.cpp`) · kept 2026-12-04
- Speed loss scales `speed`, not the velocity vector (`kart_body.cpp` `take_bump`) · kept 2026-12-04
- Held karts skip contact (`kart_contact_solver.cpp`) · kept 2026-12-04
- Closing velocity = velocity + knock + support velocity when grounded, through one shared `KartBody::frame_velocity()` also used by the wall response (`kart_body.h`) · kept 2026-12-04
- The knock component into a wall is removed on every wall contact, `WALL_ATTR_NONE` included (`kart_body.cpp`) · kept 2026-12-04
- While carried, the wall response uses world-frame velocity (`kart_body.cpp`) · kept 2026-12-04
- Next-tick motion order: velocity·dt + knock·dt + pending_push + carry (`kart_body.cpp`) · kept 2026-12-04
- `bump_timer` ages in `step_intent` with the wall timers and snaps to zero under `dk::BUMP_TIMER_EPSILON` (`kart_body.cpp`) · kept 2026-12-04
- Broadphase key is course distance; a non-finite key is tested against every kart; the window is inclusive (`<=`) (`kart_contact_solver.cpp`) · kept 2026-12-04
- Bump values outside the GDD §7 ranges are refused at load; the deck-clearance bound on `bump_max_height_diff` waits for course data (`vehicle_params.cpp`) · kept 2026-12-04
- The 0.2 ms budget is asserted by a unit test on the debug DLL (`test_contact_stage_p95_for_12_karts_is_within_budget`) · kept 2026-12-04
- Test choices: the cooldown test counts the kart's own leftover knock; the permuted-pack test compares knocks and pushes only; the pack is keyed by physical kart, not slot (`kart_contact_local_test.gd`) · kept 2026-12-04
