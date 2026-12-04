# Story 046: RemoteKartView and RemoteKartSet

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: none (Network Session & Sync has no GDD yet; ADR-0006 is the spec)
**Requirement**: ADR-0006 Validation Criteria 4; ADR-0003 (`contact_eligible`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025, network sub-story; ADR-0006 Migration Plan step 2). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0006: Network Snapshot for 3D (Accepted); ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**:
- ADR-0006: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0006 2026-11-22; ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use. Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Interpolate and cap.** The interpolation midpoint is correct; extrapolation stops at 0.25 s; contact eligibility drops at 0.1 s of extrapolation and when STALE or EMPTY (ADR-0006 Validation 4).
- [x] **Teleport epoch.** An epoch change holds, then snaps, even when the flagged record was dropped; the first record is a teleport; `clear()` resets the epoch baselines (ADR-0006 Validation 4).
- [x] **Events once.** A record's events are reported exactly once to SIM and once to PRESENTATION, including when one sample passes three records (ADR-0006 Validation 4).
- [x] **Ordering.** Duplicate and older ticks are ignored (ADR-0006 Validation 4).

---

## Implementation Notes

- `RemoteKartSet.sample_into(snaps, t)` uses the SIM cursor and fills `contact_eligible` for the contact solver (ADR-0003 v4 tick order; story 023).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 047: `NetMetrics`.

---

## Files

- `src/networking/remote_kart_view.gd` (new)
- `src/networking/remote_kart_set.gd` (new)
- `tests/unit/networking/remote_kart_view_test.gd` (new, 40 tests; view and set)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/networking/remote_kart_view_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-043-snapshot-codec-v10.md`
- Unlocks: `production/epics/core-rebuild/story-047-net-metrics-and-net-config.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) owner decisions 2026-12-04 written into ADR-0006 v2.2: HELD is contact-eligible only while the held record is <= `contact_extrapolation_max` old (follow-up 9ec3912, `held_for`); events of overwritten records are reported together as one pending OR at the newest overwritten record's time; remote karts use all-pairs contact at A2 until the native remote row carries `distance`; (2) remote distance is held while extrapolating (moot under all-pairs); (3) STALE refuses pushes until `clear()` (ADR §10 OQ-2 provisional, kept); (4) `sample_into_packed` replaces `sample_into`; (5) item_net (TD-014) failed once in the first regression and passed alone.
**Test Evidence**: tests/unit/networking/remote_kart_view_test.gd (40 tests plus the follow-up's hold-age tests); production/qa/evidence/core-rebuild-story-046/ (revise 30/30 mutants, follow-up 6/6 mutants killed by their named targets; clean re-run 9d7d554 regression 10/10, golden unchanged; follow-up networking suites, item_net and trace compare pass, other failures attributed to other stories' uncommitted files). Commits 27cc863, bf7f6b0, 97b6ec5, 9cfb5c1, 9d7d554, 9ec3912, 3a83c47.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, no must-fix, revised); qa-lead (QL-TEST-COVERAGE: GAPS, closed in the revise); engine check by godot-gdscript-specialist: no problems

## Calls beyond the design
- push refuses records while STALE until `clear()`; EMPTY takes precedence over STALE; no stale timeout (STALE only via `mark_stale`) · kept 2026-12-04
- Extrapolation holds distance, speed and velocity; an EMPTY row is written as zeros with an identity basis · kept 2026-12-04
- Eligible up to exactly 0.1 s; hold age `held_for` measured from the held record's time, not from when the hold began · kept 2026-12-04
- push_error once in the RemoteKartSet constructor plus `is_valid()`; a refused push leaves `last_push_teleported` unchanged; the rotation check uses the engine's default `is_normalized` tolerance · kept 2026-12-04
