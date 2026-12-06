# Proposal: ADR-0005 §5 I9, the wall-to-route distance on wide legacy openings

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-06; coordinator decision D7 of story 042)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §5, row **I9 Wall normals**. The ADR is not edited by this proposal.
**Affects:** story 042 (Castle Circuit bootstrap; AC2 blocked on this), story 061 (Dungeon Depths bootstrap; not measured, it may hit the same); `assets/data/core/track_import_limits.tres` (`wall_route_max_dist_m = 30.0`); `src/pipeline/track_checks_bake.gd` I9.

## Problem

`tools/track_build.sh castle_circuit` refuses the bootstrapped Castle Circuit with **1511 I9 FAIL lines**, all on `walls_standard`, for example:

> `TRACK_IMPORT FAIL I9 Wall normals: walls_standard surface 0 triangle 1219 at (30.695, -34.046, 1.277) (Blender) faces away from every route (no route sample within 30.0 m and 5.0 m height in front of it; flip its normal)`

Diagnosis (story 042, `production/qa/evidence/core-rebuild-story-042/diagnosis/`; Python replica of I9 on the bake input, 1502 FAILs against the importer's 1511, the difference being route densification detail):

- **Not a conversion fault.** The walls are the generator's own triangles, bit-identical in the package (`compare.geometry 87351 ground + wall triangles identical to the blend source`), and the replica on the generator data gives the same FAILs.
- **The faces are correct.** Every FAIL triangle has a route sample **in front** of it (|Δy| ≤ 5 m) at 30-71 m: 1151 at 30-50 m, 351 at 50-71 m; the largest is 70.51 m. None has one within 30 m. These are the walls of the frozen track's wide openings: the extractor's main-path wall offsets reach 69.0 m (`wall_pos`) and 70.5 m (`wall_neg`) from the centre line.
- **Flipping is wrong.** Flipped, 553 of them would PASS, but they would then face away from the road they bound, and walls are one-sided at run time (`native/src/collision/collision_query.cpp:351` concave shapes `backface_collision = false`; `query_cursor.cpp:49` rays `hit_back_faces = false`): karts would drive through them.

So the frozen geometry is right and the 30 m limit is too short for it. Story 042 changed neither the faces nor the limit.

## Current text (ADR-0005 §5, row I9, quoted)

> | I9 | Wall normals face the route (runs **after** the `CourseAuthoring` parse, which supplies the route polylines) | A wall triangle whose **front** half-space holds no route sample (all routes, densified to ADR-0004's `sample_spacing_m`, \|Δy\| ≤ `wall_route_max_dy_m`) within `wall_route_max_dist_m`: "wall faces away from every route" (G9) | The nearest route sample is in its **back** half-space (a possibly flipped median face); \|normal.y\| > `wall_flat_normal_y` (ground rays do not see walls, ADR-0002) |

## Measurements behind the options (Castle Circuit, 27 202 wall triangles)

"Caught" = the share of walls that I9 would FAIL if that wall were flipped (no route sample in its new front within the limit): the check's power against the fault it exists for.

| Limit | FAIL as authored | A flipped wall caught |
|---|---|---|
| 30 m (today) | 1502 | 12 182 (44.8%) |
| 50 m | 351 | 8 162 (30.0%) |
| 70 m | 290 | 5 908 (21.7%) |
| 71 m (covers 70.51) | 0 | 5 837 (21.5%) |
| 75 m | 0 | 5 567 (20.5%) |

Option 3's metric (nearest **ground** triangle in front instead of a route sample, 30 m, |Δy| ≤ 5 m): 677 of the 1502 still FAIL, and 22 092 of all 27 202 walls have ground **behind** them within 30 m, so a flipped wall would be caught about 18.8% of the time.

Scripts and outputs: `production/qa/evidence/core-rebuild-story-042/diagnosis/` (`i9power.txt`, `i9ground.txt`, `i9front.py.txt`, and the scripts beside them).

## Proposed text (ready to paste, option 1)

> | I9 | ... within `wall_route_max_dist_m` (**per track:** a frozen legacy track may raise it in `assets/data/core/legacy_track_waivers.tres` to its measured largest wall-to-route distance rounded **up** to 1 m; amended v1.x, owner decision YYYY-MM-DD, story 042): "wall faces away from every route" (G9) | (unchanged) |

and in §5's opening paragraph: "Per-track waivers apply to the frozen legacy tracks only (ADR-0004 §15); each records the measured value and the reason, is hashed into `bake_key`, and can only loosen the named field. Values: `castle_circuit` `wall_route_max_dist_m` 71.0 (largest 70.51 m in the replica; take the importer's own figure when it is built)."

## Consequences

- **Code:** I9 reads the per-track value when present (same waiver file and loader as `adr-0004-per-track-first-corner.md`); unit tests for listed / unlisted / raising-only. A pipeline story owns it.
- **Power:** unchanged on every authored track (still 30 m). On Castle, I9 catches a flipped wall 21.5% of the time instead of 44.8%; the I9 WARN (nearest sample behind) still runs at any distance.
- **`bake_key`:** changes once (new hashed file). **Golden hash:** unaffected.
- **Unverified:** the importer's exact largest distance (the replica gives 70.51 m; the importer reports 9 more FAILs, so its figure may differ slightly); Dungeon Depths has not been measured.

## Alternatives considered

1. **Per-track limit for the legacy tracks (option 1).** Keeps the check at full strength for authored tracks; one reviewed file shared with the first-corner waiver.
2. **Raise the shared limit to 71 m (or 75 m).** One-line data change, but it weakens I9 on every track to fit one frozen track (on Castle's geometry it halves the power, 44.8% to 21.5%; other tracks not measured).
3. **Measure to the nearest road triangle instead of the route.** Still FAILs 677 Castle walls at 30 m and loses most of its power (ground lies behind 81% of the walls). Rejected.
4. **Flip the faces.** Breaks the walls at run time (one-sided). Rejected.

## Owner choices

1. **Per-track limit for the frozen legacy tracks (Recommended):** no effect on authored tracks; Castle passes with 71 m.
2. **Raise the shared limit to 71 m:** simplest; weaker I9 everywhere.
3. **Keep 30 m:** Castle cannot pass the pipeline; story 042 stays Blocked.
