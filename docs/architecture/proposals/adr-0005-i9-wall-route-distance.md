# Proposal: ADR-0005 §5 I9, the wall-to-route distance on wide legacy openings

**Status:** Accepted — the ADR accepted it 2026-12-10; the Castle import passes under it (story 069 AC9). (Originally written by Claude under delegation, 2026-12-06; coordinator decision D7 of story 042)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §5, row **I9 Wall normals**. The ADR is not edited by this proposal.
**Affects:** story 042 (Castle Circuit bootstrap; AC2 blocked on this), story 061 (Dungeon Depths bootstrap; not measured, it may hit the same); `assets/data/core/track_import_limits.tres` (`wall_route_max_dist_m = 30.0`); `src/pipeline/track_checks_bake.gd` I9.

## Problem

`tools/track_build.sh castle_circuit` refuses the bootstrapped Castle Circuit with **1511 I9 FAIL lines**, all on `walls_standard`, for example:

> `TRACK_IMPORT FAIL I9 Wall normals: walls_standard surface 0 triangle 1219 at (30.695, -34.046, 1.277) (Blender) faces away from every route (no route sample within 30.0 m and 5.0 m height in front of it; flip its normal)`

Diagnosis (story 042; figures from the **importer's own** I9 and route samples, story 042 revise 2026-12-06: `production/qa/evidence/core-rebuild-story-042/revise/diagnosis/diag_i9.gd.txt`, output `i9_importer.txt`; it runs `check_i9_wall_normals` on the `.glb` and measures over `route_samples` of the parsed authoring, 1 639 samples):

- **Not a conversion fault.** The walls are the generator's own triangles, bit-identical in the package (`compare.collision_vs_generator`: the generator bake's 87 433 triangles == the package's 87 351 + the 82 Visual faces).
- **The faces are correct.** The importer FAILs 1 511 of 27 202 wall triangles. Every one has a route sample **in front** of it (|Δy| ≤ 5 m); none within 30 m; the largest nearest-in-front distance is **70.511 m** (`walls_standard surface 0 triangle 20235` at (-21.506, 70.500, 1.150) Blender), and **0** have no in-front sample at any distance. These are the walls of the frozen track's wide openings: the extractor's main-path wall offsets reach 69.0 m (`wall_pos`) and 70.5 m (`wall_neg`) from the centre line.
- **Flipping is wrong.** Walls are one-sided at run time (`native/src/collision/collision_query.cpp:351` concave shapes `backface_collision = false`; `query_cursor.cpp:49` rays `hit_back_faces = false`): flipped, they would face away from the road they bound and karts would drive through them. And **950 of the 1 511 would still FAIL flipped** (no sample within 30 m on either side), so at 30 m the metric cannot classify those walls at all.
- **The earlier 1 502 vs 1 511 gap is explained.** The first diagnosis used a Python replica that densified the blend source's 922-point polyline; the importer samples the exporter's re-sampled curve (`curve_expand_spacing_m` 1.0, whose corners are cut). The 9 importer-only FAILs all sit just past the limit, at 30.009-30.242 m: `walls_standard surface 0` triangles 564, 565, 2114, 2440, 2441, 2442, 2443, 2460, 2461 (listed with positions in `i9_importer.txt`).

So the frozen geometry is right and the 30 m limit is too short for it. Story 042 changed neither the faces nor the limit.

## Current text (ADR-0005 §5, row I9, quoted)

> | I9 | Wall normals face the route (runs **after** the `CourseAuthoring` parse, which supplies the route polylines) | A wall triangle whose **front** half-space holds no route sample (all routes, densified to ADR-0004's `sample_spacing_m`, \|Δy\| ≤ `wall_route_max_dy_m`) within `wall_route_max_dist_m`: "wall faces away from every route" (G9) | The nearest route sample is in its **back** half-space (a possibly flipped median face); \|normal.y\| > `wall_flat_normal_y` (ground rays do not see walls, ADR-0002) |

## Measurements behind the options (Castle Circuit, importer samples, 27 202 wall triangles)

"Caught" = the walls that I9 would FAIL if that wall alone were flipped (its true face passes, its back fails): the check's power against the fault it exists for.

| Limit | FAIL as authored | A flipped wall caught |
|---|---|---|
| 30 m (today) | 1 511 | 11 261 (41.4%) |
| 50 m | 351 | not measured |
| 70 m | 290 | not measured |
| 70.6 m (covers 70.511) | 0 | about the 71 m figure |
| 71 m | 0 | 5 848 (21.5%) |

The first diagnosis's replica tables (`production/qa/evidence/core-rebuild-story-042/diagnosis/i9power.txt`, 1 502 FAILs, 44.8% / 21.5%) are superseded by these; the ground-triangle metric (`i9ground.txt`: 677 still FAIL at 30 m, a flipped wall caught about 18.8% of the time) was not re-measured.

## Proposed text (ready to paste, recommended option: a waiver scoped to one named wall mesh)

> | I9 | ... within `wall_route_max_dist_m` (**frozen legacy tracks only:** a waiver in `assets/data/core/legacy_track_waivers.tres` may raise it for one named wall mesh of the track, to that mesh's measured largest wall-to-route distance rounded **up** to 0.1 m; amended v1.x, owner decision YYYY-MM-DD, story 042): "wall faces away from every route" (G9) | (unchanged) |

The waiver file and its schema are the ones defined in `adr-0004-per-track-first-corner.md` ("The shared waiver schema"), with one extra optional field for this row: `mesh: StringName` (the wall mesh node name the value applies to; empty = the whole track). Values: `castle_circuit`, `wall_route_max_dist_m`, `mesh` `walls_standard_wide`, value **70.6**, measured 70.511 (importer, `i9_importer.txt`).

The bootstrap side (a story-042 follow-up once this is decided, not done now): `tools/legacy_blend_source.gd` puts the 1 511 importer-FAIL triangles in their own mesh `walls_standard_wide` (same `wall_standard` material, so the same wall attribute at run time; collision unchanged triangle for triangle, which `compare.collision_vs_generator` keeps proving).

## Consequences

- **Code:** I9 reads the per-track, per-mesh value when present (the loader of `adr-0004-per-track-first-corner.md`); unit tests for listed / unlisted track, listed / unlisted mesh, raise-only. A pipeline story owns it.
- **Power:** unchanged on every authored track (30 m). On Castle the other 25 691 walls stay at 30 m, so I9 still catches a flipped wall there 11 261 times in 27 202 (41.4%, all of them outside the wide mesh); within the 1 511 wide-opening triangles it has little power at any limit (950 cannot be classified even at 30 m). With a whole-track waiver (option 2) Castle would drop to 21.5%.
- **`bake_key`:** only the applied value is hashed into Castle's `bake_key` (shared schema rule); other packages unchanged. **Golden hash:** unaffected (import check only).
- **Dungeon Depths** (replica on the story-034 generator bake and course, `production/qa/evidence/core-rebuild-story-042/revise/diagnosis/dungeon_run.txt`): **0** of 23 366 wall triangles FAIL at 30 m; the largest nearest-in-front distance is 26.965 m (46 walls between 25 m and 30 m). So Dungeon needs no I9 waiver. Unverified: a replica, not the importer (on Castle the replica and the importer differed by 9 triangles, all within 0.25 m of the limit; Dungeon's margin is 3 m).

## Alternatives considered

1. **Waiver scoped to one named wall mesh (recommended).** Keeps full strength on Castle's other walls and on every authored track; the value lives in the one reviewed file, not in the `.blend` (an author cannot loosen it by renaming a mesh: the waiver names the mesh and the track id is fixed).
2. **Whole-track waiver (the first version of this proposal):** the same file, no mesh split; Castle's I9 power halves (41.4% to 21.5%) for the sake of 1 511 triangles.
3. **A limit scaled by the route's lateral extent** (the `CourseBuilder` already measures half widths and clearances per sample): principled for every track, but I9 runs before the course build and the clearances are capped by the lateral scan range, so it couples I9 to I15 and needs its own design. A later ADR candidate, not a story-042 unblocker.
4. **Raise the shared limit to 70.6 m:** one-line data change, weakens I9 on every track to fit one frozen track. Rejected.
5. **Measure to the nearest road triangle instead of the route:** still FAILs 677 Castle walls at 30 m and loses most of its power. Rejected.
6. **Flip the faces.** Breaks the walls at run time (one-sided), and 950 would still FAIL. Rejected.

## Owner choices

1. **Mesh-scoped waiver for the frozen legacy tracks (Recommended):** no effect on authored tracks or on Castle's other walls; Castle passes with 70.6 m on `walls_standard_wide`.
2. **Whole-track waiver at 70.6 m:** simpler (no mesh split), weaker I9 on all of Castle.
3. **Raise the shared limit:** simplest; weaker I9 everywhere.
4. **Keep 30 m:** Castle cannot pass the pipeline; story 042 stays Blocked.
