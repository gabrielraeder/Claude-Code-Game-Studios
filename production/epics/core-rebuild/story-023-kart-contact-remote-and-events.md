# Story 023: Kart contact solver: remote karts, events, merge and freeze

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-22, AC-23, AC-24; ADR-0003 Validation Criteria (frozen mode, teleport drop, `contact_eligible`, remote broadphase key)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Local vs remote.** The local kart takes the full separation and only its knock share; exactly one `KartEvent` is produced; a pair of two remote karts is skipped (Kart Physics AC-22).
- [ ] **Max-merge.** Magnitude 3 locally, then 5 by event from the same slot -> total added knock magnitude 5 (not 8, not 3); after `bump_cooldown` (0.3 s) the pair memory is clear (Kart Physics AC-23).
- [ ] **Bump ordering.** After a local contact and after a received bump event, the next `drive()` reads the reduced `speed`, and the `bumped` bit is in the end-of-tick snapshot (Kart Physics AC-24).
- [ ] **Freeze and eligibility.** A FROZEN body runs no queries, holds zero speed, is excluded from contact and drops received bumps; a received bump earlier than `last_teleport_tick` is dropped; `contact_eligible` = 0 (STALE, EMPTY, extrapolated > 0.1 s) removes the kart from every pair; the remote broadphase key is the `distance` sampled at the drawn pose (ADR-0003 Validation Criteria).

---

## Implementation Notes

- Bump victim timeline per ADR-0003 v4/v2 notes (bump tick on the victim's timeline).
- Remote poses come from a stub view here; story 046 builds the real `RemoteKartView`.
- From story 022 (owner decision 2026-12-04): local contacts must also go through max-merge (GDD 4.16, AC-23). Today `KartBody::take_bump` (`kart_body.cpp`) adds knock on every contact tick, inside the cooldown too, so two karts that stay touching add knock each tick up to the 16 / 22 cap; the frozen `_take_bump` added only when the new magnitude was larger. Revise `test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss` (`tests/unit/kart/kart_contact_local_test.gd`) to the max-merge rule, with a mutant. `pending_push` stays uncapped (owner decision).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 046: `RemoteKartView` and `contact_eligible` source.
- Story 048: sending bump events.

---

## Files

*Changed by `/dev-story` (core-rebuild story 023). The planned `src/core/kart/kart_contact_solver.gd` and `kart_event.gd` became native per ADR-0007 (stage 2 `apply_events` and stage 6 `step_contact`); a KartEvent bump is a KNOCK row of the RaceSim event pair, widened to 6 floats (owner decision 2026-12-04). Revise 2026-12-04 (LP, QL and engine reviews) noted in brackets.*

- `native/src/kart/kart_contact_solver.h`, `native/src/kart/kart_contact_solver.cpp` (remote capture, remote-remote skip, full separation against a remote kart, one bump event per local-remote pair)
- `native/src/kart/kart_body.h`, `native/src/kart/kart_body.cpp` (max-merge pair memory aged in the step, `apply_bump` with the FROZEN and `last_teleport_tick` drops, `set_frozen`, `EV_BUMPED`, read accessors) [revise: non-finite knock refused in `take_bump`, no pair memory with `bump_cooldown` 0, `BUMP_EVENT_IMPULSE_LIMIT_MULT`, `BUMP_PAIR_SLOTS` doc]
- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (received KNOCK events applied and validated, remote contact shapes from `slot_vehicles`, KNOCK events emitted, `EV_BUMPED` in the row, teleport tick at `place`, seams `debug_set_remote_sample` and `debug_set_frozen`) [revise: impulse bound and tick range refused, emitted tick clamped, speed refreshed only for an applied bump, `MAX_SLOTS <= BUMP_PAIR_SLOTS` static_assert]
- `native/src/race/race_layout.h`, `src/core/race_layout.gd` (KNOCK payload 6 floats: impulse, strength, from slot, pose tick) [revise: `EVENT_TICK_LIMIT`, native only]
- `docs/architecture/adr-0003-kart-physics-model.md` (Key Interfaces amendment line, owner approved 2026-12-04)
- `tests/unit/kart/kart_contact_remote_test.gd` (new, 32 tests after the revise)
- `tests/unit/kart/kart_contact_local_test.gd` (`test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss` revised to the max-merge rule)
- `tests/unit/race/race_layout_test.gd`, `tests/unit/race/race_sim_buffers_test.gd` (new layout pins, constant rename)
- `tests/unit/race/race_sim_drive_wiring_test.gd` (story 012 remote-vehicle refusal reworded: a vehicle on a remote slot gives a shape, not a body)
- `tests/unit/race/race_sim_factory_test.gd` (unbuilt refusal cases for the two new seams)
- `production/qa/evidence/core-rebuild-story-023/` (final gates, mutation pass; revise gates, `mutation_revise/`, `revise_notes.txt`)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/kart/kart_contact_remote_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-022-kart-contact-local.md`
- Unlocks: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`
