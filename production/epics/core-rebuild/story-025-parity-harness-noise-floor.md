# Story 025: Parity harness: trace pilot and frozen-kart noise floor

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria); `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-P1; ADR-0003 Validation Criteria (parity setup, noise floor first)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted); ADR-0001: Simulation Conventions and Code Layout (Accepted)
**ADR Decision Summary**:
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.
- ADR-0001: Godot Y-up, -Z forward, metres; the synced race time is authoritative and the 60 Hz tick follows it with a defined catch-up policy; a fixed step order and one seeded random stream per consumer; our own interpolation with a teleport flag; mirror mode is a proper reflection at track load; the frozen 2.5D game lives in `src/legacy/`, shared data classes in `src/data/`, new code in new folders.

**ADR Version**: ADR-0003 2026-11-22; ADR-0001 2026-11-21

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists. Tick settings are pinned (`physics_ticks_per_second=60`, `max_physics_steps_per_frame=8`, `physics_interpolation=false`). Since 4.4 every script has a `.uid` sidecar. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Pilot.** A trace-following pilot steers along each golden trace's `x, z, height` path, using the golden yaw as its heading target with yaw-rate feed-forward. It replays the golden `drifting` / `drift_dir`, hop and throttle timing by distance travelled along the golden trace's own path, neither by time nor by `CourseProgress.s`. It may read the golden `drift_tier` paid at each release (tier guard). The countdown start press is keyed to the countdown's `time_to_go`. Every compensation is counted in `meta.json` and printed by the report (ADR-0003 Validation Criteria; wording amended by owner decision 2026-12-04, from the story's LP review).
- [x] **Noise floor.** The pilot runs the frozen kart (`src/legacy/`, through the regression tools ADR-0001 allows) on the 4 solo traces (Cart and Bike, Castle Circuit and Dungeon Depths), and the self-error of every gated metric is reported: lap time, per-checkpoint sector splits, top speed, drift boosts per tier per lap, takeoff/landing/lap counts, wall-stuck intervals (Driving & Drift AC-P1).
- [x] **Tolerances above the floor.** Every tolerance of Driving & Drift AC-P2 is at least `headroom_ratio` (2.0, owner decision 2026-12-04) times the measured self-error; where one does not, the harness is fixed before any rebuild run counts, and the report says which (ADR-0003 noise-floor rule).
- [x] **Repeatable.** Two frozen-kart harness runs give identical metric reports (`production/qa/evidence/core-rebuild-story-025/`).

---

## Implementation Notes

- The pilot talks to the kart through a small adapter so the same pilot drives the frozen `KartSim` here and the new `KartBody` in story 026; the frozen adapter lives under `tools/`, never `src/`.
- Golden traces: `production/qa/evidence/core-rebuild-story-001/golden/`.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 026: running the rebuilt kart through the gate.

---

## Files

*Changed by `/dev-story` (core-rebuild story 025).*

- `tools/parity/trace_pilot.gd`, `tools/parity/frozen_kart_adapter.gd`, `tools/parity/parity_report.py`, `tools/parity/run_parity.sh` (new)
- `tools/parity/parity_config.json`, `tools/parity/README.md` (new: pilot values, AC-P2 tolerances as data, headroom_ratio 2.0; adapter contract for story 026)
- `tests/integration/parity/parity_harness_test.gd` (new, 43 tests)
- `production/qa/evidence/core-rebuild-story-025/` (noise-floor reports; `robust/` is current, earlier folders are history)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/parity/parity_harness_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-025/`
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-001-freeze-and-oracle.md`
- Unlocks: `production/epics/core-rebuild/story-026-parity-run-rebuilt-kart.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04): (1) the Pilot AC wording was amended (golden yaw with yaw-rate feed-forward, tier guard allowed, countdown press keyed to time_to_go, compensation counted in meta.json); (2) tolerances must clear the floor by `headroom_ratio` 2.0, and they do (worst floor: lap 0.001183 vs 0.02, sectors 0.008032 vs 0.03, all others 0); (3) KNOWN LIMIT for story 026: in the sensitivity pass, cues fired 1 tick early give sector_splits 0.029046 against 0.03, inside the tolerance but not with the ×2 margin; every other perturbation (cue −1, tier_hold 0, release_lead 0, cross_gain ×1.3 and ×0.7) passes at ×2 (`robust/sensitivity-floor.md`); a 026 gate failure on sector splits near the tolerance should be checked against this before it is blamed on the rebuilt kart; (4) the pilot's cue-timing robustness (landing drift start, late-start aim, tier cap) was one bounded pass, as the owner allowed.
**Test Evidence**: tests/integration/parity/parity_harness_test.gd (43 tests); production/qa/evidence/core-rebuild-story-025/robust/ (run1 = run2 byte for byte, floor at headroom 2.0, sensitivity pass, integration 43/43, unit pass, core_greps, regression 10/10 in robust/regression2, re-gated on 310c58b in robust/regates-tree.txt; mutants 16/16, each killed by its named test). Commits 8a051b8, 5c4d2a7, 2cb597b, 617e984, b6dccc0, afeb88f, 5942229, dd4bfb5, 06f6fc7.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in b6dccc0 and the owner's AC amendment 5942229); qa-lead (QL-TEST-COVERAGE: GAPS, closed in b6dccc0); engine check by godot-gdscript-specialist: no problems found

## Calls beyond the design
- Pilot steering and cues (`tools/parity/trace_pilot.gd`, `parity_config.json`): cues keyed by distance along the golden trace's 3D path, firing within half a tick of travel (`CUE_ROUND` 0.5), a drift cue starting at the row before the change; heading target = golden yaw at the kart (`yaw_lead_s` 0.0) plus Stanley cross-track correction (`cross_gain` 3.0, `min_speed` 5.0); grounded yaw-rate feed-forward (`yaw_rate_gain` 15.0), fallback `steer_gain` 6.0; 3D nearest-point projection (`search_back` 600, `search_ahead` 240, `TANGENT_HALF_M` 1.0, `SAME_POINT_EPS` 1e-6); hop pressed 4 m before each golden takeoff, released 6 m before that; takeoffs matched within 0.005 s; start press at time_to_go ≤ 0.075 s; throttle 1, brake 0, no throttle cues; open drift released 1 m past the path end; `cue_offset_ticks` for sensitivity only; unknown config keys warn, not refuse · kept 2026-12-04
- Drift handling (`trace_pilot.gd`): drift controller lands on the golden yaw one tick ahead (`drift_land_ticks` 1; the 0 setting keeps the old feed-forward + `drift_rate_gain` 15.0); landing drift start at |steer| ≥ drift_start_steer + 0.01, full steer when unknown; late start counts 2 ticks of travel (`LATE_START_TICKS`); release one tick early (`release_lead_s` 1/60); tier guard holds up to 2 ticks (`tier_hold_ticks`); tier cap releases before charging past the paid tier; paid tier = 0 when the golden release paid no boost; compensation counters (racing, guard-hold, tier-cap, steer-saturated ticks, cross-track RMS) in meta.json · kept 2026-12-04
- Report metrics and floor rule (`tools/parity/parity_report.py`): race rows only (GO to last lap); sector splits between GO, forward checkpoint crossings and lap ends (`WRAP_SHARE` 0.5); drift boost = release with previous tier ≥ 1 and boost > 0; air counts from `[air] TAKEOFF`/`LAND` lines; stuck = |speed| < 2.0 for more than 60 ticks from GO, a run still stuck at the finish counts; a missing lap or sector is inf; floor = worst error over the 4 solo traces; above floor when floor × headroom < tolerance (zero needs zero); gate "within" is inclusive; floats to 6 places, sorted keys; exit 0/1, 2 on bad usage · kept 2026-12-04
- Adapter contract for story 026 (`tools/parity/README.md`): SceneTree adapter invocation and args; `set_vehicle_model(drift_yaw, turn_rate, start_steer = -1)` and optional `set_drift_charge_model`; required and optional state keys; trace format of `tools/capture_traces.gd`; `[air]` log lines; meta.json with track length, checkpoints, compensation, config warnings and sha1s; `run_parity.sh` runs 4 solo races (2 tracks × Cart/Bike, 1 lap), `RUN_TIMEOUT` 300 s, refuses an existing outdir · kept 2026-12-04
- Test choices (`parity_harness_test.gd`): synthetic 60-row golden path for pilot tests; report tests on fixtures from 2 golden traces; boundary fixtures (sector delay, drift ±1/±2, lap 1.5%/2.5%, stuck 60/61 ticks, speed exactly 2.0, floor equal to tolerance at headroom 1); evidence tests on the retained `robust/` run1/run2 · kept 2026-12-04
