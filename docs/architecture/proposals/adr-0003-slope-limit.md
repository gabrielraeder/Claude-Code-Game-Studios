# Proposal: ADR-0003 §5, a numeric ground slope limit

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-05)
**Amends:** `docs/architecture/adr-0003-kart-physics-model.md` §5 "Queries, suspension, air", the **Step-up contract with ADR-0005** bullets; consequential wording in ADR-0005 §5 row I16. The ADRs are not edited by this proposal.
**Affects:** story 039 (closed, D5: I16 checks step height only); story 035 AC "Checks" (the step-up rule names "steeper than the slope limit"); `assets/data/core/track_import_limits.tres`.

## Problem

ADR-0003 §5 requires anything "steeper than the drivable limit" to be on the wall layer, and ADR-0005 I16 repeats "steeper than the ground slope limit", but no ADR or data field gives the number. Story 039 shipped I16 with the step-height half only (record (e), D5): "No data field or ADR holds a ground slope limit."

Facts that bound the choice:
- **The frozen kart has no limit.** It drove a spline whose slope was always drivable; its only slope term is `speed -= slope_gravity × sin(atan(slope))` (`src/legacy/vehicle/kart_sim.gd` :615-618), with `slope_gravity` 1.5 m/s² against `accel` 14 (cart) and 18.2 (bike). The engine can climb any slope, so **no limit can be derived from force**.
- **The ground rays bound it kinematically.** A ray starts `probe_lift` (0.5 m) above the probe point; if the ground ahead rises more than that in one tick, it is not found (§5 "invisible to the rays"). At the fastest boosted speed, cart 26.0 × `boost_speed_mult` 1.35 = 35.1 m/s, one tick (1/60 s) is 0.585 m, so tan θ ≤ 0.5 / 0.585: **θ ≤ 40.5°** (bike 41.7°). This is a first-order bound (ride height and probe offsets are ignored) and should be probed before it is relied on.
- **I16 already implies a cap.** I16 FAILs ground "rising more than `max_step_up` within one sample". At the default `sample_spacing_m` of 1.0 m a smooth grade steeper than atan(0.5 / 1.0) = **26.57°** already FAILs, so today's effective limit is 26.57°, tied to the sample spacing by accident.
- `TrackImportLimits.wall_flat_normal_y` = 0.5 (60°) is I9's line between wall and floor-like faces; a ground limit must be below it.

## Current text (ADR-0003 §5, quoted)

> - **Step-up contract with ADR-0005:**
>   - The **maximum step-up height is `probe_lift`** (default 0.5 m).
>   - Anything a kart must not climb, whether a rise taller than `probe_lift` or ground steeper than the drivable limit, **must be on the wall layer**.
>   - **ADR-0005's `track_check` must enforce this** on every baked track. This is a requirement on ADR-0005.

## Proposed text (ready to paste; the value is the owner's choice below)

> - **Step-up contract with ADR-0005:**
>   - The **maximum step-up height is `probe_lift`** (default 0.5 m).
>   - **The drivable limit is `TrackImportLimits.ground_max_slope_deg`** (amended v-next, owner decision YYYY-MM-DD, story 039 D5), default **26.5°**. It must be below the ray-reach bound atan(`probe_lift` / (`max_speed` × `boost_speed_mult` × `SIM_DT`)), minimum over the core vehicles (40.5° today), and below acos(`wall_flat_normal_y`); the import refuses a limits instance that breaks either (NOT ASSESSED under I2).
>   - Anything a kart must not climb, whether a rise taller than `probe_lift` or ground steeper than `ground_max_slope_deg`, **must be on the wall layer**.
>   - **ADR-0005's `track_check` must enforce this** on every baked track. This is a requirement on ADR-0005.

ADR-0005 §5 row I16, the matching clause: "…or whose ground triangle within the route corridor has `normal·up` < cos(`ground_max_slope_deg`) and a vertical extent above `max_step_up` (a short riser, a kerb, passes)…". If the owner picks a value above 26.57°, the sampled step clause becomes "rises more than `max_step_up` + spacing × tan(`ground_max_slope_deg`)", so grade and step stop overlapping.

## Where the number lives

`TrackImportLimits` (recommended): it is already a `bake_key` input (no ADR-0005 §6 change), it already holds I9's `wall_flat_normal_y`, and the kart body never reads a slope limit at run time; it is a content contract, not a body parameter. `KartPhysicsConfig` is the alternative if the owner wants ADR-0003 to own the field, but it is not hashed into `bake_key` today, so that choice also adds it to the proposal in `adr-0005-s6-bake-key-vehiclestats.md`. `VehicleStats` is wrong: both karts share one ground model, and I16 would have to take a minimum anyway.

## Consequences

- **Code:** one field in `src/pipeline/track_import_limits.gd` and its `.tres`; the triangle-normal clause in `check_i16_climbable` (`track_checks_bake.gd`); the two bound checks at limits load. Story 035's mesh `track_check` reads the same field.
- **Tests:** I16 boundary tests at the limit ±0.5° on a ground ramp, a steep riser under and over `max_step_up`; the existing `test_i16_ledge_of_0_6_m_fails_and_0_4_m_passes` must still pass.
- **Schema, golden hash:** `CourseData` unchanged; packages re-import once (`TrackImportLimits` is in `bake_key`). Golden traces unaffected.
- **Must measure:** the steepest grade on the generator-baked Castle and Dungeon (ramps included). If either exceeds 26.5°, option A needs those ramps on a different footing (trick ramps are launch surfaces) or option B.

## Options (owner choice)

1. **26.5°, made explicit (Recommended):** equals what I16 already enforces at 1 m sampling, so no new FAIL on existing fixtures; conservative for a first content pass, and near the grades Mario Kart-style tracks drive.
2. **40°, the ray-reach bound rounded down:** the steepest the body is expected to follow at boosted speed; needs the probe first and the sampled-step clause change.
3. **45° (Godot `floor_max_angle` default, a common engine value):** familiar, but above the kart's ray reach at boost, so a boosted kart could lose ground on a legal slope. Not recommended.
