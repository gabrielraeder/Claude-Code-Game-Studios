# Proposal: ADR-0005 §5 I16, a straight-down cast that lands on a shared mesh edge

**Status:** Accepted — the ADR accepted it 2026-12-10; the Castle import passes under it (story 069 AC9). (Originally written by Claude under delegation, 2026-12-06; coordinator decision D8 of story 042)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §5, row **I16 Climbable** (how the ground height of a route sample is measured). The ADR is not edited by this proposal.
**Affects:** story 042 (Castle Circuit bootstrap; AC2 blocked on this); `src/pipeline/track_checks_bake.gd` `check_i16_climbable`; possibly the kart ground probe (`native/src/kart/kart_body.cpp`), see "Run-time risk".

## Problem

`tools/track_build.sh castle_circuit` refuses the bootstrapped Castle Circuit with one I16 line:

> `TRACK_IMPORT FAIL I16 Climbable: route main sample 972 at (-20.070, -76.945, 5.777) (Blender): the ground rises 5.827 m within one sample (over max_step_up 0.5 m, ADR-0003 probe_lift); put the step on the wall layer`

Diagnosis (story 042, `production/qa/evidence/core-rebuild-story-042/diagnosis/diag_i16.gd.txt` and `diag_i16_run1.txt`, run on both the pipeline's and the generator's `CollisionQuery`):

- There is no step. Sample **971** (Godot (-20.152, 5.807, 77.941)) lies on the deck at y 5.807, but the straight-down cast from `ground_cast_up_m` above it misses the deck and hits the floor at y -0.050 below, so the pair 971 → 972 reads as a 5.827 m rise.
- The sample lies next to the **shared edge** of road triangles 36223 and 36224 (barycentric coordinate 1.8e-5 from the edge): the generator built that deck with a vertex row on the route centre line, so densified route samples fall near mesh edges. (Refined by the crack check below: welded edge, sample 35 µm inside one triangle, isolated float32-point miss.)
- Casts 1 mm off in +x, -x, +z and -z all hit the deck at 5.807.
- The **generator's** query (the same triangles) misses in the same way, so this is not a conversion fault; the package geometry is bit-identical to the generator's (`compare.geometry`).
- **Dungeon Depths** (replica on the story-034 generator bake, `production/qa/evidence/core-rebuild-story-042/revise/diagnosis/dungeon_run.txt`): 0 rises over 0.5 m with one straight-down cast on any route, and 0 with the highest of five casts. The point miss has not been seen there; the run-time exposure is the same in kind.
- It is one sample in 1 639: main 1 of 1146, `drawbridge` 0 of 235, `village_lane` 0 of 205, `secret_passage` 0 of 53. Story 035's `mesh.step_up`, which reads the baked samples instead of casting, sees at most 0.145 m.

The query is Godot 4.8's Jolt (`project.godot` `3d/physics_engine="Jolt Physics"`), reached through `PhysicsDirectSpaceState3D` `intersect_ray_into` in `CollisionQuery::cast_ground` (`native/src/collision/collision_query.cpp:688-712`). Whether the miss is Jolt's ray-versus-mesh edge handling or the way the shape is built is **not verified**.

### Crack check (story 042 revise, 2026-12-06; LP11)

Measured by `production/qa/evidence/core-rebuild-story-042/revise/diagnosis/diag_crack.gd.txt`, output `crack_run.txt`, on the package parse of the `.glb` and on the generator bake. Coordinates below are **Godot axes** (y up, Blender z up; the FAIL message prints Blender (x, -z, y)).

- **Not a crack.** The two triangles holding the sample (package 37098/37099, generator 36929/36930; the indices differ from the earlier 36223/36224 because the 82 vertical trick-ramp faces left Ground, decision D6) share **two bit-identical vertices** (float32 bytes equal) and have **no** vertex pair within 1 mm that is not identical. Within 0.5 m of the sample there is one distinct deck vertex and no unwelded duplicate. The generator's triangles are byte-for-byte the package's. So the deck is welded and watertight here: a weld or watertightness fix would change nothing.
- **Not exactly on the edge either.** The I16 sample (-20.1523933, 5.8073907, 77.9405746) lies **inside** triangle 37098, barycentric 1.9e-5 from the shared edge, about 35 µm.
- **The miss is a sparse set of float32 points, not a band.** Casting across the edge at the sample: offsets 0 and ±1e-7 m (the same float32 point) miss and read the floor at -0.05; ±1e-6 m (one float32 step in x) and every larger offset hit the deck at 5.807, in both queries. 201 casts on the edge line itself: 0 miss. 4001 casts on the line through the sample parallel to the edge (35 µm off it): 6 miss. A 41 × 41 grid of float32 neighbours around the sample: 4 of 1681 miss. The cause inside Jolt's ray-versus-mesh test is **not verified**.
- **The ground-derived CourseData near the sample is sound on both sides.** The builder's own main samples 970-972 (0.1-1.2 m from the I16 point; the builder samples the route at its own positions) hit the deck: `up` is the deck normal (-0.053, 0.998, -0.034 at sample 971), half widths L/R 8.000/9.000, clearances L/R 8.955/9.067, edge flags 17, identical in the generator course and the package course (waived settings). No span row other than the default road covers s 970-972. The nearest respawn (178) stands 2.0 m away at y 5.748, up (0, 1, 0), on the deck. So the miss affects the I16 check only; the compare could not have hidden a wrong field here.

So the recommendation stays option 1 for the check (a sub-micrometre point miss is what a 1 mm offset removes), and the run-time exposure goes to the engine-programmer as a measurement first.

## Current text (ADR-0005 §5, row I16, quoted)

> | I16 Climbable | Kart step-up limit (ADR-0003): along every drivable route, ground that rises more than `max_step_up` (= ADR-0003 `probe_lift`, 0.5 m) within one sample, or is steeper than the ground slope limit, must be on the wall layer; ground rays cannot climb it and the wall sweep does not see ground triangles | FAIL names the route, sample and height |

## Run-time risk (from the code)

The kart uses the **same single ray**. `KartBody::cast_rays` (`native/src/kart/kart_body.cpp:571-588`) casts one `CollisionQuery::cast_ground` ray straight down (along `-up`) from each ground probe point, `probe_lift` above it, `probe_lift + air_takeoff_gap + ride_snap_margin` long; a miss leaves that probe without contact for the tick. `armored_cart` has 4 probe points at ±0.75 m; `war_bike` has 2, both at x = 0, on the kart's own centre line. The load probe (`CollisionQuery::probe_error`) and the `CourseBuilder` ground casts use the same call.

So a probe that lands on one of the missing float32 points can lose contact for a tick, on legacy and authored tracks alike. The crack check above measured the points as sparse (6 in 4001 casts on a line 35 µm from the edge, none on the edge line) and each one float32 step wide. Exposure per the engine review: **medium**, because `war_bike`'s two probes sit at x = 0 and bots and the autopilot follow the route centre line, which on Castle runs along deck edges, so a probe can stay within micrometres of an edge for many ticks. Whether a one-tick loss of one probe is visible in play, and whether the deterministic simulation ever lands on such a point, is **not measured**. That is an engine-programmer follow-up (measurement first, then any `cast_ground` fallback against the golden hash), to be raised now and **not** ordered after the owner's decision on this proposal.

## Proposed text (ready to paste, option 1)

> | I16 Climbable | ... (unchanged) ...; each sample's height is the **highest** hit of five straight-down casts, at the sample and `TrackImportLimits.i16_cast_offset_m` (1 mm) off in ±x and ±z, Godot axes (amended v1.x, owner decision YYYY-MM-DD, story 042: a single ray can miss at an isolated float32 point beside a welded triangle edge and read the floor below a deck as a step) | FAIL names the route, sample and height |

New `TrackImportLimits` field (a shared-format change, proposed here, not made): `@export var i16_cast_offset_m: float = 0.001`, doc comment "I16: horizontal offset (m, Godot x and z) of the four extra ground casts per route sample; must be far above the float32 step at track coordinates (about 1e-5 m at 100 m) and far below a real step". It goes into `bake_key` with the other limits.

## Consequences

- **Code:** `check_i16_climbable` casts five rays per sample and keeps the highest hit (I16 casts about 1 600 samples on Castle, so 8 000 casts at import); the offset comes from the new limit, not a literal. Option from the engine review: cast the four offsets only when the centre cast misses or drops more than `max_step_up` below the previous sample (same fix, fewer casts). One unit test with a two-triangle deck over a floor and the Castle sample's float32 coordinates. A pipeline story owns it.
- **False passes:** a 1 mm offset cannot cross a real step wider than 1 mm, so a genuine rise still FAILs.
- **`bake_key`:** unaffected unless `BAKER_VERSION` is bumped by the pipeline story. **Golden hash:** unaffected (import-time check only).
- **Follow-up (recommended, separate, raise now):** an engine-programmer story to measure how often `cast_ground` misses near welded edges over a real drive (war_bike centre probes, bots on the centre line; the story-042 grid found 4 of 1681 float32 points, each one step wide), find the cause inside Jolt's ray-versus-mesh test, and decide whether `cast_ground` needs a fallback (the engine review suggests a retry only after a static miss that follows a tick with contact). A change to `cast_ground` is a simulation change and must be checked against the golden hash.
- **Not recommended:** a weld or watertightness fix. The crack check found the deck welded (bit-identical shared vertices), so there is nothing to weld.

## Alternatives considered

1. **I16 jitter, highest of five casts (option 1).** Fixes the check where it stands, cheap, deterministic, no run-time change.
2. **Fix `cast_ground` itself** (on a miss, or a hit far below the previous one, retry with a tiny offset). Fixes I16, the builder and the kart at once, but it changes the simulation, can move the golden hash, and is engine-programmer work; it should follow a measurement, not precede it.
3. **Skip a sample whose cast falls more than `max_step_up` below both neighbours.** Hides real holes. Rejected.
4. **Re-mesh the legacy deck so no edge lies on the route line.** The frozen geometry is the equivalence reference (story 034). Rejected.

## Owner choices

1. **Option 1 now, plus the engine-programmer measurement story (Recommended).**
2. **Option 2 instead:** wait for an engine-side fix; story 042 stays Blocked until it lands.
3. **Accept the FAIL as a known legacy line:** not possible today, since any FAIL refuses the file.
