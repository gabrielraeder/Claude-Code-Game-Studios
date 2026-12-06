# Proposal: ADR-0005 §5 I16, a straight-down cast that lands on a shared mesh edge

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-06; coordinator decision D8 of story 042)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §5, row **I16 Climbable** (how the ground height of a route sample is measured). The ADR is not edited by this proposal.
**Affects:** story 042 (Castle Circuit bootstrap; AC2 blocked on this); `src/pipeline/track_checks_bake.gd` `check_i16_climbable`; possibly the kart ground probe (`native/src/kart/kart_body.cpp`), see "Run-time risk".

## Problem

`tools/track_build.sh castle_circuit` refuses the bootstrapped Castle Circuit with one I16 line:

> `TRACK_IMPORT FAIL I16 Climbable: route main sample 972 at (-20.070, -76.945, 5.777) (Blender): the ground rises 5.827 m within one sample (over max_step_up 0.5 m, ADR-0003 probe_lift); put the step on the wall layer`

Diagnosis (story 042, `production/qa/evidence/core-rebuild-story-042/diagnosis/diag_i16.gd.txt` and `diag_i16_run1.txt`, run on both the pipeline's and the generator's `CollisionQuery`):

- There is no step. Sample **971** (Godot (-20.152, 5.807, 77.941)) lies on the deck at y 5.807, but the straight-down cast from `ground_cast_up_m` above it misses the deck and hits the floor at y -0.050 below, so the pair 971 → 972 reads as a 5.827 m rise.
- The sample lies on the **shared edge** of road triangles 36223 and 36224 (barycentric coordinate 1.8e-5 from the edge): the generator built that deck with a vertex row on the route centre line, so densified route samples fall on mesh edges.
- Casts 1 mm off in +x, -x, +z and -z all hit the deck at 5.807.
- The **generator's** query (the same triangles) misses in the same way, so this is not a conversion fault; the package geometry is bit-identical to the generator's (`compare.geometry`).
- It is one sample in 1 639: main 1 of 1146, `drawbridge` 0 of 235, `village_lane` 0 of 205, `secret_passage` 0 of 53. Story 035's `mesh.step_up`, which reads the baked samples instead of casting, sees at most 0.145 m.

The query is Godot 4.8's Jolt (`project.godot` `3d/physics_engine="Jolt Physics"`), reached through `PhysicsDirectSpaceState3D` `intersect_ray_into` in `CollisionQuery::cast_ground` (`native/src/collision/collision_query.cpp:688-712`). Whether the miss is Jolt's ray-versus-mesh edge handling or the way the shape is built is **not verified**.

## Current text (ADR-0005 §5, row I16, quoted)

> | I16 Climbable | Kart step-up limit (ADR-0003): along every drivable route, ground that rises more than `max_step_up` (= ADR-0003 `probe_lift`, 0.5 m) within one sample, or is steeper than the ground slope limit, must be on the wall layer; ground rays cannot climb it and the wall sweep does not see ground triangles | FAIL names the route, sample and height |

## Run-time risk (from the code)

The kart uses the **same single ray**. `KartBody::cast_rays` (`native/src/kart/kart_body.cpp:571-588`) casts one `CollisionQuery::cast_ground` ray straight down (along `-up`) from each ground probe point, `probe_lift` above it, `probe_lift + air_takeoff_gap + ride_snap_margin` long; a miss leaves that probe without contact for the tick. `armored_cart` has 4 probe points at ±0.75 m; `war_bike` has 2, both at x = 0, on the kart's own centre line. The load probe (`CollisionQuery::probe_error`) and the `CourseBuilder` ground casts use the same call.

So a probe that crosses a shared edge at the wrong spot can lose contact for a tick, on legacy and authored tracks alike. How wide the miss band is (exactly on the edge only, or a tolerance band), and whether a one-tick loss of one probe is visible in play, is **not measured**. That is a question for an engine-programmer story, not for the pipeline.

## Proposed text (ready to paste, option 1)

> | I16 Climbable | ... (unchanged) ...; each sample's height is the **highest** hit of five straight-down casts, at the sample and 1 mm off in ±x and ±z (amended v1.x, owner decision YYYY-MM-DD, story 042: a single ray can miss on a shared triangle edge and read the floor below a deck as a step) | FAIL names the route, sample and height |

## Consequences

- **Code:** `check_i16_climbable` casts five rays per sample and keeps the highest hit (I16 casts about 1 600 samples on Castle, so 8 000 casts at import). One unit test with a two-triangle deck over a floor and a sample exactly on the shared edge. A pipeline story owns it.
- **False passes:** a 1 mm offset cannot cross a real step wider than 1 mm, so a genuine rise still FAILs.
- **`bake_key`:** unaffected unless `BAKER_VERSION` is bumped by the pipeline story. **Golden hash:** unaffected (import-time check only).
- **Follow-up (recommended, separate):** an engine-programmer story to measure the miss band of `cast_ground` on a shared edge (does a ray 1e-4, 1e-3 m off the edge miss?), and decide whether `cast_ground` needs a fallback. A change to `cast_ground` is a simulation change and must be checked against the golden hash.

## Alternatives considered

1. **I16 jitter, highest of five casts (option 1).** Fixes the check where it stands, cheap, deterministic, no run-time change.
2. **Fix `cast_ground` itself** (on a miss, or a hit far below the previous one, retry with a tiny offset). Fixes I16, the builder and the kart at once, but it changes the simulation, can move the golden hash, and is engine-programmer work; it should follow a measurement, not precede it.
3. **Skip a sample whose cast falls more than `max_step_up` below both neighbours.** Hides real holes. Rejected.
4. **Re-mesh the legacy deck so no edge lies on the route line.** The frozen geometry is the equivalence reference (story 034). Rejected.

## Owner choices

1. **Option 1 now, plus the engine-programmer measurement story (Recommended).**
2. **Option 2 instead:** wait for an engine-side fix; story 042 stays Blocked until it lands.
3. **Accept the FAIL as a known legacy line:** not possible today, since any FAIL refuses the file.
