# Story 023: Kart contact solver: remote karts, events, merge and freeze

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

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

- [x] **Local vs remote.** The local kart takes the full separation and only its knock share; exactly one `KartEvent` is produced; a pair of two remote karts is skipped (Kart Physics AC-22).
- [x] **Max-merge.** Magnitude 3 locally, then 5 by event from the same slot -> total added knock magnitude 5 (not 8, not 3); after `bump_cooldown` (0.3 s) the pair memory is clear (Kart Physics AC-23).
- [x] **Bump ordering.** After a local contact and after a received bump event, the next `drive()` reads the reduced `speed`, and the `bumped` bit is in the end-of-tick snapshot (Kart Physics AC-24).
- [x] **Freeze and eligibility.** A FROZEN body runs no queries, holds zero speed, is excluded from contact and drops received bumps; a received bump earlier than `last_teleport_tick` is dropped; `contact_eligible` = 0 (STALE, EMPTY, extrapolated > 0.1 s) removes the kart from every pair; the remote broadphase key is the `distance` sampled at the drawn pose (ADR-0003 Validation Criteria).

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
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-022-kart-contact-local.md`
- Unlocks: `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04/05): (1) KNOCK event payload widened to 6 floats (impulse, strength, from slot, pose tick; `EVENT_PAYLOAD_MAX` 6; ADR-0003 Key Interfaces amended), resolving ADR §8 "strength" vs the layout's "speed loss"; (2) a remote slot's vehicle entry gives a contact shape and no body (null = no contact); the story 012 refusal test was reworded to the new rule; (3) the planned GDScript files became native per ADR-0007; (4) the remote broadphase key at the drawn pose is proven at solver level through `debug_set_remote_sample`; production keys remote karts NaN (all-pairs) until the native remote row carries `distance`, now routed to story 050; (5) the 0.1 s extrapolation rule for `contact_eligible` belongs to story 046; this story covers "eligible 0 removes the kart from every pair"; (6) no golden run contains a bump, so `EV_BUMPED` / `SNAP_FLAG_BUMPED` are covered by unit tests only (`revise_notes.txt`); (7) two revise mutants survive by design: R1b (`take_bump` finite guard, unreachable behind the impulse bound) and R5 (speed refresh always, equivalent).
**Test Evidence**: tests/unit/kart/kart_contact_remote_test.gd (32 tests) and the revised local test; production/qa/evidence/core-rebuild-story-023/ (final: unit 1247/0, regression 10/10, mutants 15/15; revise: unit 1258/1258, regression 10/10 in revise_regression, mutants 20/22 with 2 explained survivors; golden and TD-024 prefix hashes unchanged). Commits 310c58b, 4b61ecf, 4a64ee7.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 4b61ecf); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 4b61ecf); engine check by godot-gdextension-specialist (3 low findings, fixed in 4b61ecf)

## Calls beyond the design
- Received KNOCK rows: `apply_events` refuses the whole call on any bad row (non-finite field, strength outside [0, 1], bad from slot, tick outside [0, 2^24) via `EVENT_TICK_LIMIT`, impulse over `BUMP_EVENT_IMPULSE_LIMIT_MULT` 100 × the victim's `bump_knock_max`); the producer clamps its emitted tick into [0, 2^24 − 1]; a non-finite knock makes `take_bump` return before any change (`race_sim.cpp`, `kart_body.cpp`, `race_layout.h`) · kept 2026-12-05
- Bump memory and drops: bumps to held or FROZEN karts are dropped; m ≤ already adds nothing and keeps the timer; pair timers age in `step_intent` with the epsilon snap (local clear on tick 18, events on 19); with `bump_cooldown` 0 no pair memory is written; `BUMP_PAIR_SLOTS` 32 static_asserted against `CONTACT_MAX_KARTS` and `MAX_SLOTS`; `last_teleport_tick` −1 initially, `RaceSim::place` sets current_tick + 1 and clears the memory, drop rule `tick < last_teleport_tick` (`kart_body.cpp`, `race_sim.cpp`) · kept 2026-12-05
- FROZEN: early return zeroes speed, velocity, knock and `pending_push`, the body tick counts, no timers age; `set_frozen(true)` zeroes them at once, `set_frozen(false)` changes nothing else; bound `set_frozen`/`is_frozen`, RaceSim seam `debug_set_frozen` between ticks only (`kart_body.cpp`, `race_sim.cpp`) · kept 2026-12-05
- Events and snapshot: KartEvent is the RaceSim KNOCK row with whole-number floats for slot and tick; events emitted in ascending pair order, at most `CONTACT_MAX_EVENTS` 496; no event for an overlapping non-closing local-remote pair (local still takes the full separation); `EV_BUMPED` ORed into `SNAP_EVENTS` for local and received bumps; snapshot speed refreshed only after an applied bump (`kart_contact_solver.*`, `race_sim.cpp`) · kept 2026-12-05
- Remote karts: always human for `bot_push_mult`; closing velocity = the `set_remote` row velocity (no knock on the wire); up from basis column y (fallback +Y), heading from −column z; no sample → NaN key (tested against every kart) and pose tick = current tick, reset in `set_remote` each tick; stub seam `debug_set_remote_sample` between `set_remote` and `step_contact`; the broadphase window includes remote shapes; remote-remote skipped in the broadphase and again in `resolve_pair`; each kart's own restitution and full-impact speed; remote vehicles validated with `parse_vehicle` only (`kart_contact_solver.cpp`, `race_sim.cpp`) · kept 2026-12-05
- Accessors and tests: non-debug `KB_GUARD` getters `get_pair_bump_mag` and `get_last_teleport_tick`; AC-24 compares DriveState target speeds against control sims; a received knock is read after `apply_events`, before decay; event fixture strengths 0.5 and 1.0; R1b and R5 recorded as unreachable/equivalent survivors (`kart_body.cpp`, `kart_contact_remote_test.gd`) · kept 2026-12-05
