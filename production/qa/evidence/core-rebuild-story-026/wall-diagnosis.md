# Wall diagnosis: Castle Circuit sector 7 (story 026, owner request 2026-12-05)

Report only: nothing in native/, the bake, golden, parity_config, trace_pilot or any tuning changed. Sources: the retained gate
run (`gate/`, adapter `[wall]` lines), the golden traces (story 001), the extractor JSON (story 008), story 008's
`equivalence_report.md`, and `wall_lateral.py` -> `wall-lateral.md` (per-row lateral tables and the per-impact table). No new
Godot run was needed.

## Finding in one line

The wall is in the same place for both karts; the impact law and its constants are the same. What differs is the **angle the law is
given**: the frozen 2.5D clamp measures the incidence against the road direction (its outward normal is the path normal), the
rebuilt KartBody measures it against the real wall face (GDD 4.4). Where the frozen wall offset tapers along the road (a notch or
a converging wall), the wall face turns toward the kart by the taper angle, so the rebuilt kart sees a steeper hit: a scrape
becomes an impact (Bike, s 725.9) or an impact loses about twice the speed (Cart, s 764.2).

## 1. Bake vs frozen clamp (the hypothesis: refuted)

- Frozen clamp (`src/legacy/vehicle/kart_sim.gd` `_constrain_to_track`): `limit = q.wall_offset - stats.radius`; the kart
  **centre** is held at |lateral| <= wall_offset - radius. So the frozen wall line is the wall offset, and the body edge
  (radius) touches it.
- Bake (`tools/legacy_test_bake.gd` `_barrier(..., is_wall = true)`): the wall chord vertices sit where the frozen excess
  `dist - wall_at` is 0, i.e. on the frozen wall offset. Story 008 measured it: "|mesh - truth| <= 0.050 m on every sample of
  the four gated wall rows. The mesh wall vertices sit on the frozen offset" (`core-rebuild-story-008/equivalence_report.md`).
- Rebuilt KartBody: walls are swept with a sphere of `vehicle.radius` (`native/src/kart/kart_body.cpp`, `sweep_walls(...,
  vehicle.radius, ...)`): Cart 1.00 m, Bike 0.85 m, the same values as the frozen `stats.radius`
  (`assets/data/core/vehicles/armored_cart.tres`, `war_bike.tres`). So the rebuilt centre stops on the same line.
- Measured (`wall-lateral.md`): where the golden kart was clamped its centre sat exactly on the limit (gap 0.000 m: Bike at
  s 726.0-727.0, Cart at s 764.9-767.8). The rebuilt Cart's centre after its hit at s 764.2 is 0.10 m past the frozen limit
  (pushed back the next tick), the rebuilt Bike's rows straddle the same line. No offset of half a body width or anything like it.
- The rebuilt contacts start 0.02-0.37 m before the frozen limit on the row before the hit (column "gap"): that is one tick of
  motion (0.55 m forward at 33 m/s; the lateral approach plus the taper closing in), not a wall offset: the frozen clamp tests
  only the end-of-tick position, the sweep finds the contact inside the tick.

## 2. The impact law (Cart, s 764.2): same law, steeper angle

Both sides use GDD 4.5 with the same constants: `t = clamp((angle - wall_impact_min_angle) / (wall_impact_max_angle -
wall_impact_min_angle))`, `speed *= 1 - wall_impact_max_speed_loss * t`, impact when `angle >= wall_impact_threshold_angle` and
the cooldown is clear (frozen `kart_sim.gd` `_wall_contact`; native `kart_body.cpp` `respond_to_wall`). Cart data: min 15,
max 85, threshold 25 degrees, max loss 0.6 (Bike 0.7). The only difference is the angle:

- frozen: `angle = asin(velocity . outward / |velocity|)`, outward = the **path normal** at the kart (`q.normal`);
- native: `angle = asin(v_into / |v_flat|)` with v_into along the **wall face normal** of the contact.

Values from `wall-lateral.md`; "golden lost" there is the largest loss within 3 m of the same s, measured from the row 3 m
before (it includes the rubbing after the hit). The golden hit tick itself is given in the bullet below.

| hit | speed in -> out | lost | incidence to the road (frozen angle) | law at it | wall taper | law at incidence + taper | golden lost (within 3 m) |
|---|---|---|---|---|---|---|---|
| Cart s 764.2 | 26.00 -> 17.12 | 34.2 % | 34.4 deg | 16.6 % | 10.6 deg | 25.7 % | 21.7 % |
| Bike s 725.9 | 33.70 -> 29.17 | 13.4 % | 15.1 deg (below 25: a scrape) | 0.1 % | 20.6 deg | 20.7 % | 0.6 % |

- The golden Cart's hit tick at s 764.1 (golden trace, story 001): 26.00 -> 21.38 m/s, 17.8 % lost, which is the frozen law at
  35.8 degrees; the road-relative incidence measured from the trace is 34.4 degrees (16.6 %). The frozen hit matches the
  road-relative angle. The rebuilt Cart lost 34.2 %: the law at about 55 degrees, roughly 20 degrees more than the road-relative
  incidence. The taper measured over the last 2 m of the frozen wall line is 10.6 degrees, steeper right at the face (story 008
  lists main 763.25 as a frozen notch: "a notch wall runs 8 mm from the ray"). So the 34 % vs 18 % comes from the **angle
  (geometry of the face the kart meets)**, not from the law or its constants.
- The Bike at s 725.9: the frozen wall offset closes from 12.16 m to 10.50 m between s 719.6 and 727.0 (a converging wall,
  about 13-21 degrees). The golden Bike meets it at 15 degrees to the road: below the 25-degree threshold, a scrape, no loss. The
  rebuilt Bike meets the converging face at about 35 degrees: an impact (13.4 % lost), a rebound and the turnback; it leaves the
  golden line by up to 5.0 m (sector7-diagnosis.md) and loses 0.37 s in the sector.

## 3. Why Dungeon Depths passes

Its rebuilt impacts are on walls whose offset does not taper there (taper 0.0 at every Dungeon impact): the face is parallel to
the road, both angles agree, and the losses match the golden ones (Cart s 532.1: 18.9 % vs golden 23.5 %; Bike s 519.1: 32.3 %
vs 38.2 %). Castle Circuit has the notches and converging walls at s 725 and 764 inside one sector. (The rebuilt karts also
have a few extra glancing impacts with no taper where the golden kart passed 0.0x m inside the limit, e.g. Castle Bike s 495.3
and 609.2, Dungeon Bike s 500.9 and 753.7: the pilot's cross-track, rms 0.09-0.51 m, puts the kart a few centimetres further
out; none of those sectors fails.)

## Fix options (the owner picks)

**A. Accept the rebuilt response as correct; judge the Castle sector 7 split at story 027 (recommended).**
- What: no code change. Record the divergence as explained: the rebuilt kart answers the real wall face; the frozen 2.5D clamp
  could not see a face. This is the owner's rule of 2026-11-24 (story 008: "the old game is a reference only and frozen
  artefacts are not copied"). The owner decides at story 027 (D3) whether sector 7 is waived, or the sector tolerance moves,
  or the course art changes (option C applies to real courses later).
- Files: none now (parity_config.json only if the owner moves a tolerance at 027).
- Golden hash / traces: unchanged. Other stories/tests: none.

**B. Native law: measure the impact angle against the road direction, as the frozen game did.**
- What: `respond_to_wall` takes the incidence against an along-road tangent instead of the face normal. KartBody has no course
  data, so the tangent has to come with the wall: a per-wall-triangle "along" vector baked into TrackCollisionData (or a
  CourseProgress tangent handed to the body each tick).
- Files: `native/src/kart/kart_body.cpp/.h` (respond_to_wall, its inputs), `native/src/collision/*` (a tangent per wall hit),
  `tools/legacy_test_bake.gd` and the CourseBuilder path (story 034) to bake the tangent, GDD 4.4 and an ADR-0003 amendment
  (the angle definition).
- Golden traces: unchanged (frozen). Golden hash: story 024's recorded determinism streams change wherever a bench kart hits a
  wall (the 024 fixture has walls). Tests: the story 013/014 wall-response unit tests and the 024 determinism evidence need
  updating; story 027 feel sign-off would see softer notch hits.
- Not recommended: it copies a 2.5D artefact into the 3D model and makes a kart that hits a notch head-on lose too little.

**C. Bake: soften the frozen notches and converging walls.**
- What: in `tools/legacy_test_bake.gd`, spread each wall-offset taper over a longer distance (cap the taper angle), so the face
  meets the kart at nearly the road's angle.
- Files: `tools/legacy_test_bake.gd`, `tools/spline_mesh_equivalence_allow.json` (the wall then leaves the 0.05 m equivalence
  tolerance at those spots), story 008 evidence re-run.
- Golden traces / hash: unchanged. Tests: story 008's `generator_bake_test.gd` and the equivalence gate (new allow-list rows),
  story 034 (generator course equivalence) inherits the moved walls; the mesh hash recorded by story 008 changes.
- Possible, but it moves the test mesh away from the frozen geometry only to hide a response difference; for real courses the
  same softening belongs to the course art (Blender, stories 037+), not to the kart.

**Recommendation: A.** The diagnosis shows the rebuilt kart is consistent (same wall line, same law, same constants) and
differs only where the frozen model was blind to the wall's direction. If the owner prefers the frozen feel at notches, C
(course geometry) is safer than B (physics law).
