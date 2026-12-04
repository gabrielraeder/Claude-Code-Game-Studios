# Story 019: DriveState trick boost and pads

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Feature
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-17, AC-18; ADR-0003 Validation Criteria (trick boost via step 13 copy; frozen `kart_sim.gd:916`, `:931`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Trick window.** Drift pressed 0.30 s before takeoff with airtime 0.25 s -> 0.7 s boost on landing; pressed 0.32 s before, or airtime 0.24 s -> no boost (Driving & Drift AC-17).
- [x] **Paid once.** A takeoff within `trick_window` of the hop press, then a landing with airtime >= `trick_min_airtime`, pays `trick_boost_time` exactly once, with the events arriving through the step 13 copy into `DriveState`; a hop-only flight pays nothing (ADR-0003 Validation Criteria).
- [x] **Pads.** Pad input on 3 consecutive ticks -> `boost_time` refreshed each tick and `pad_boosted` emitted once (Driving & Drift AC-18).

---

## Implementation Notes

- Frozen reference: `kart_sim.gd:916` sets `_trick_pending`, `:931` pays it in `_land`.
- From story 015 (2026-12-03): the QA cases must cover "a hop-only flight pays no trick boost" (ADR-0003 Validation Criteria) and the step-13 copy of EV_TOOK_OFF / EV_LANDED (with `land_airtime`, `land_impact`, `land_hop_airborne`) into `DriveState`. KartBody exposes the landing payload through `get_land_airtime()`, `get_land_impact()`, `get_land_hop_airborne()` (no snapshot slot).
- Pads are a surface kind (`boost_pad`), read by id.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 052: pads and ramps placed on Castle.

---

## Files

- `native/src/drive/drive_state.h`, `native/src/drive/drive_state.cpp` (trick boost, pads, take_air_events, take_pad, event bits)
- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp` (hook_air_events, slot_is_stepped)
- `tests/unit/drive/drive_trick_pads_test.gd` (new, 22 tests)
- `tests/unit/race/race_sim_drive_wiring_test.gd` (air-event copy tests)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/drive/drive_trick_pads_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-015-kart-air-takeoff-landing-hop.md`, `production/epics/core-rebuild/story-018-drive-hits-slowdown-start.md`
- Unlocks: `production/epics/core-rebuild/story-020-drive-surface-transitions-and-boundary.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory: (1) pads are not wired into RaceSim: `DriveState.take_pad(grounded, on_pad, seconds)` exists, and the owner decided (2026-12-04, GDD D5) that pad duration lives per track; wiring waits for story 052 (pads placed on Castle); (2) what sets `intent.hop` stays open (GDD 3.1.11; harmless while hop_speed is 0); (3) "sinking disarms the trick" has no owning story in core-rebuild (route to Fall & Respawn); only `reset()` disarms now; (4) story paths were stale: native DriveState, tests under `tests/unit/drive/`; ADR-0003 line 813 still names `tests/unit/driving/`.
**Test Evidence**: tests/unit/drive/drive_trick_pads_test.gd (22 tests) and 5 tests in tests/unit/race/race_sim_drive_wiring_test.gd; production/qa/evidence/core-rebuild-story-019/ (unit 993/993 at 1939a26, regression 10/10, golden unchanged, 5 + 2 mutations caught). Commits 1750add, 023b79d, 68aea03, 91a4cc7.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: APPROVE with should-fixes, revised); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 68aea03; hop handoff deferred until a hop can happen); engine check by godot-gdextension-specialist: no problems

## Calls beyond the design
- Suite at `tests/unit/drive/`; pad seconds come from the caller · kept 2026-12-04
- Trick and pad events are pending-only (the next `drive()` reports them once), unlike story 018's immediate-plus-pending; new `DRIVE_EV_TRICK_BOOSTED` · kept 2026-12-04
- The trick pays at the stage-7 copy `RaceSim::hook_air_events` (before items and hazards); held slots are skipped, bots get the copy; `slot_is_stepped()` shared by both loops · kept 2026-12-04
- Hop-only flights judged from `land_hop_airborne`; landing impact stored but unused · kept 2026-12-04
- Negative copy values are refused, but only the values a copy reads are checked · kept 2026-12-04
- No new data fields (the pad 1.1 s is a test constant only) · kept 2026-12-04
- The held-slot test steps the debug body by hand; the bot test relies on bots having no driver row (revisit at story 054) · kept 2026-12-04
