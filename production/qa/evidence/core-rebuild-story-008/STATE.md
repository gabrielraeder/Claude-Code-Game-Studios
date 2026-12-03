# Story 008 working state

- [x] Step 1: read story, ADR-0004 s15, ADR-0002 schema/mirror, core collision scripts, registries (2026-11-22)
- [x] Step 2: read frozen TrackModel (Path arrays, query/_to_query, zones, pads, ramps, walls, openings) and HazardManager (pose_at, progress_at, distance_at). Castle/Dungeon load via TrackLibrary.load_track(id) -> TrackModel.new(data).
- [x] Step 3: `tools/legacy_track_export.gd` written and run (headless, exit 0):
  - output `build/legacy_tracks/{castle_circuit,dungeon_depths}.json` + `.gdignore` (build/ is already gitignored)
  - castle: 4 paths (main 1145.3 m, 916 samples), 1 ramp, 4 pads, 4 zones, 3 hazards, 5 movers (2 gates, 3 barrels)
  - dungeon: 5 paths (main 1095.6 m), 1 ramp, 3 pads, 4 zones, 4 hazards, 4 movers (3 bursts, 1 cart)
  - `grep -c src/legacy` on both JSON files: 0 (the extractor also refuses to write output containing src/legacy, res://, .gd, .tres)
- [x] Step 4: `tools/legacy_test_bake.gd` written and run: both tracks bake, checked_query passes (normal and mirrored). Evidence `bake_run.txt`, `extract_run.txt`. 
- [x] Step 5: `tools/spline_mesh_equivalence.gd` run on Castle (100000 height/surface + 11328 wall samples). Report `equivalence_report.md`, log `equivalence_run.txt` (exit 1). Held out of tolerance: height 146/98120 (max 0.221 m, p99.9 0.056), surface 1/97033 (a deck-edge miss), wall 146/9234 (max 0.515 m, p99 0.070). NOT all within tolerance: see report worst rows.
- [x] Step 6: core_greps rule added; real tree PASS (`core_greps_real.txt`), planted scratch copy FAIL on the preload and the class name, string literal ignored (`core_greps_planted.txt`). Scratch tree deleted.
- [x] Step 7: story 065 "Retire at A3" subsection added under Implementation Notes.
- [x] Step 8: `tests/integration/collision/generator_bake_test.gd` (8 tests) run with gdUnit4 after `build_native.sh --check` CHECK PASS: 8/8 passed (`gdunit_generator_bake_test.txt`).
- Fixture test written; extractor JSON v1 now also carries road_keep_band and branch_switch_margin.

## Bake design (decided, step 4)
- Decks per path: cells from the frozen samples (miter normals, lerp between), subdivided to ~1 m along / ~1 m across, heights from the frozen formula y + clamp(lat) * tan(bank).
- Surface per deck triangle: exact 2D clip (Geometry2D.intersect/clip_polygons) against pads (7) then zones in data order (zone kind -> core id); rest road (0).
- Ramps: separate wedge (trick_ramp 8) on top of the deck, lifted RAMP_LIFT.
- Off-road zones: their own triangles (frozen vertex heights). Floor: one quad at ground_y (road id, neutral).
- Walls: per path side at wall_at, skipped in wall openings and where inside another road's corridor at the same level; fence edges of zones as walls. Branch wall_drag_mult 2.0 -> rough (1), else standard (0).
- Movers: drawbridge deck = solid BOX rotating about the hinge (static deck removed there); portcullis = solid BOX grille; barrels, bursts = non-solid cylinders; cart = solid BOX. Keys = frozen pose at every tick.

## Round 2 (coordinator: fix the bake to meet the unchanged tolerances)
- [x] Bake: deck heights and edge fits from each cell's own segment (keeps the frozen inside-of-turn step at the mitre line); EDGE_SKIRT 0.03 m under walled edges; overlapping decks cut on the frozen ownership line (bisection, `_cut_tri`, `_owner_of`).
- [x] Equivalence: walled-edge band removed (held again); wall truth = frozen barrier along the ray (`_frozen_barrier`); BASELINE before/after table; worst list 10.
- [ ] First round-2 bake run is slow (seam bisection used whole-path searches; machine shared with story 067's build). Patched to a windowed owner search (`_owner_of` with only/hint) while it runs. Cannot kill it (classifier denied). Wait, then re-run bake, equivalence, gdUnit.
- The slow round-2 run (pids 12972 / 13452, old whole-path seam search) was ended by the owner: NOT a result. Its partial log showed Castle baking (574 seam cuts) and then the load check failing to compile because story 067 had swapped `CollisionQuery` to native mid-run, so checked_query could not run either way.
- HOLD: no Godot process until the coordinator sends "008 go" (story 067 has the machine).
- To do on "008 go": parse-check the 3 tools + test; run bake (`bake_run.txt`), equivalence (`equivalence_report.md`, `equivalence_run.txt`), gdUnit for `generator_bake_test.gd` only (after `build_native.sh --check`).
- Review during HOLD (no Godot):
  - `_cut_tri`: when no owner is found at a flagged vertex (float edge case) the whole edge is kept, so no hole can open. Fixed.
  - Ownership is complementary between two decks (`_frozen_prefers` with main as the hint-free current road), and a point is given away only to a road whose deck holds it, so no double deck and no gap at the seam.
  - Story 067's native port: the GroundHit / WallHit properties (point, normal, surface_id, wall_attr, started_inside, collider_id) and the CollisionQuery methods the tools use (cast_ground, sweep_walls) are all bound in native/src/collision. The tools build only through checked_query and use no-argument `.new()` for hits and cursors.
  - `generator_bake_test.gd` now preloads `tests/unit/native/native_test_guard.gd` and asserts `problem()` is empty in `before()`, so a stale DLL is refused.

## Round 2 run ("008 go")
- [x] Parse check: all 4 files ok.
- [x] Export exit 0; JSON has 0 `src/legacy`, 0 `res://` (`extract_run.txt`).
- [x] Bake exit 0; checked_query (native CollisionQuery) PASS, normal and mirrored, on both tracks (`bake_run.txt`).
- [x] Equivalence exit 1 (`equivalence_report.md`, `equivalence_run.txt`). Held rows: height 146 -> 44 out (max 0.221 -> 0.181), surface 1 -> 3, wall 146 -> 99 out (max 0.515 -> 0.353).
- [x] Shared vertex against native: at the exact vertex the cast goes through the deck to the floor (y -0.05, id 0); 1-2 cm off it hits pad 7 / slick 6 (`shared_vertex_native.txt`). So it is a pinhole along a cross-section row, not a face_index mix-up.
- [ ] Next, not done yet:
  - share each boundary row's XZ between the two segments either side of it;
  - set WALL_PROBE_RADIUS to 0.01;
  - drawbridge seam hole at path 1 along 12.4-13.0;
  - secret-passage fold walls;
  - main 1073-1076 on the inside of the turn.
- gdUnit not run (waiting for "008 gdunit").

## Round 3 (coordinator items 1-5)
- [x] Boundary rows are computed once per sample and shared, and lerp endpoints are exact, so continuous boundary vertices are bit-identical.
  - Frozen steps (height difference > 1e-4 m) keep both heights. The step vertex reaches 2 mm into the neighbouring cell, so the two cells overlap rather than meeting on a zero-width line.
- [x] Watertightness check over each deck's base cell grid: 0 unexpected open edges on both tracks.
  - Castle open edges: 4984 outer, 58 at path ends or gate decks, 13230 frozen steps. Dungeon: 5360 / 68 / 10752.
  - Step-vertex cast check (bake runner): no fall-through; Castle 5867 casts, Dungeon 4830.
- [x] Walls follow the frozen barrier (`_barrier`, a root search with the query window), and chords that cut back into the road are clipped (`_clip_fraction`): 25 on Castle, 11 on Dungeon. The fold drop is removed.
- [x] Equivalence probe radius set to 0.01 m; the reason is written in the report.
- [x] Fixture tests added: `test_cast_exactly_on_a_shared_deck_vertex_hits_the_deck` and `test_deck_grid_is_watertight`. Not run; waiting for "008 gdunit".
- Equivalence (exit 1), held rows: height 44 out (max 0.181), surface 3, wall 32 out (max 0.138, p99 0.020).
- Open, not fixed yet:
  - drawbridge seam hole at path 1 along 12.4-13.0. The frozen game gives the point to the drawbridge, but the mesh falls to the floor;
  - deck misses at main along 519.9 (village-lane seam) and secret passage along 39.7-40.0;
  - main 1073-1076, inside of the turn: height +0.07 to +0.125, not yet diagnosed;
  - wall residue: 32 held samples out, max 0.138.

## Round 4 ("008 go")
- [x] Seam fix: cells that touch another road's ownership are split up to 5 levels (`_seam_tri`, `SEAM_DEPTH` 5, 3 cm leaves) before each leaf is cut or dropped. Wall pieces that run into a junction are clipped, not dropped (`_junction_fraction`): 33 on Castle, 32 on Dungeon.
- [x] Seam check on the cut mesh (`seam_cast_problem`, run by the bake): FAIL, Castle 8279 of 42363 probes, Dungeon 17572 of 93251 (`bake_run.txt`).
  - Not yet sorted into real gaps and probe-definition artefacts.
  - Dungeon has 1 step-vertex fall-through at (-1.47, 241.29).
- [x] Equivalence (exit 1). Held rows: height 24 out, 0 misses (max 0.125); surface 0; wall 29 out, 1 miss (max 0.117). Each worst entry carries a case-by-case verdict (frozen jump within 0.01 m) in `equivalence_report.md`.
- [x] `tools/legacy_bake_tri_dump.gd` added (debug helper; listed for retirement with the bake).
- [x] gdUnit, 10 test cases, all pass. The suite still FAILS: `before()` guard reports a stale native DLL (`gdunit_generator_bake_test.txt`).
  - `build_native.sh --check` printed CHECK PASS just before the run, then CHECK FAIL (3) right after (`build_native_check.txt`).
  - The native sources changed under the DLL; a rebuild is needed (not mine to run).

## Round 5 (started 18:58; report due 20:30)
- [x] Seam probes now target the deck the frozen game assigns at the exact xz (`_seam_probe`, the same `_frozen_prefers` rule). The other deck's height is accepted when it also holds the point. The owner search inside `_seam_tri` is windowed (`_owned_at`).
- [x] Adaptive deck cells (`_refine_tri`): split while the frozen height is more than 5 mm off the cell plane, up to 3 levels (12.5 cm).
- [x] Adaptive wall pieces (`_wall_refine`): split while the barrier is more than 5 mm off the chord, up to 4 levels. Junction and fold clips are applied per leaf (`_wall_piece`).
- [ ] Running: bake, equivalence. gdUnit waits for story 067's DLL rebuild.
- First round-5 bake (19:01, 238 s): seam check still FAIL. Castle 8006 of 41609, Dungeon 17524 of 93109. Cells refined: Castle 15454, Dungeon 7739. Wall pieces refined: Castle 1186, Dungeon 417.
- Diagnosis with `tools/legacy_bake_tri_dump.gd` at (28.216, 108.531): only drawbridge triangles are nearby, and only the floor contains the point. The frozen game gives the point to main, but main's cell there was dropped: all its corner, midpoint and centroid samples said "drawbridge", stepping over a thin wedge of main ownership.
  - Fix: `_seam_margin`. The ownership quantities change by at most 2 m per m, so a cell is split while the smallest of them at its centroid is under 2x the cell radius.
- RULE SLIP: two short Godot runs (the tri dump and one parse check) started while the other agent's 2 Godot processes were up. Each was a single headless script of a few seconds, and nothing was killed. Every later run waits for the process count to reach 0.
- Second round-5 bake (19:08-19:17, 534 s), with `_seam_margin`: seam check still FAIL, but the miss rate fell. Castle 9845 of 791789 probes (1.2%, was 19%); Dungeon 18285 of 2807477 (0.65%, was 19%).
  - The same clusters remain: Castle around (28.2, 108.5-108.95), where the frozen game says main at 0.0 and no deck triangle covers the point; Dungeon around (12.35-12.38, 176.3-177.1) and (20.9-21.0, 176.9-177.9).
  - Dungeon step fall-through: now 2, at (-1.51, 240.77) and (-1.47, 241.29).
  - The bake now takes about 9 min (millions of probes).
- Running: equivalence (background, waits for the Godot process count to reach 0).
- Equivalence after the round-5 bake (19:18-19:22, exit 1), held rows: height 2 out (max 0.125; the case proof calls it a frozen discontinuity), surface 0, wall 20 out with 0 misses (max 0.254 at main 763.25, a bake error).
  - The main 725 miss is gone.
  - The drawbridge 86.63 height sample (-0.073) lands on the floor: a deck hole.
- 19:22: HOLD again (story 067 benchmark). I stopped my own queued tri-dump loop (a bash loop, not Godot) before it started Godot. No Godot until "008 go".
- Prepared, not run: scratchpad `s008_diag.gd`. It prints a 5 cm ownership map around a gap point: the frozen road there and which decks the bake keeps.

## Round 6 ("008 go", 19:46; report due 20:40)
- [x] `s008_diag.gd` at the Castle gap (28.216, 108.531): ownership is consistent. Every point on the 5 cm map belongs to exactly one road, and the bake rule agrees with the frozen game.
  - The triangle dump shows main's refined leaves stopping right at the main/drawbridge boundary, with nothing covering the probe but the floor.
  - Diagnosis: the gaps are along cell edges, not ownership errors.
    - Refined cells and seam leaves meet unrefined neighbours at T-junctions. The mid vertex sits on the frozen surface while the neighbour edge is straight, so there is a vertical crack of zero XZ width.
    - The two decks' cut lines at a seam are not shared.
    - The seam and step probes sit exactly on such edges and vertices, so they slip through.
- [x] Fix:
  - `_fix_t_junctions`: inserts every vertex lying on another triangle's edge (1e-4 m in XZ, 7 mm in height) and re-fans that triangle around its centroid, keeping its facing.
  - `SEAM_OVERLAP` 2 mm: the kept side of a seam cut runs 2 mm past the cut line.
  - `RAMP_LIFT` raised 0.005 -> 0.01 so the repair never stitches a ramp foot into the deck.
- [ ] Running (background): bake, then equivalence. Then gdUnit.
- Round-6 bake (19:52-20:02): T-junction repair ran (Castle 31,984 triangles, Dungeon 62,487). Ground triangles: Castle 391,334, Dungeon 883,840.
  - Seam check still FAIL: Castle 9803 of 791789, Dungeon 18080 of 2807477. The same points as before, so the T-junction theory is NOT confirmed.
  - Step check got worse: Castle 9 fall-throughs, Dungeon 3.
  - Grid check: 0 unexpected open edges on both tracks.
- Round-6 equivalence (20:02-20:06, exit 1), held rows: height 2 out (max 0.125), surface 0, wall 20 out, 0 misses (max 0.254 at main 763.25).
- build_native --check: CHECK PASS. gdUnit `generator_bake_test.gd`: 10/10 PASS, exit 0 (20:07).
- Running: tri dump at the exact Castle probe point (r = 4 mm).
- Tri dump at the exact failing Castle probe (28.21585, 108.5312): main deck tri 26638 (y 0.0, sides about 1 cm, facing up) contains the point in XZ, yet the native cast from y 10 hits the floor.
  - The point lies on that triangle's edge (cross product about 0), and nothing on the deck's level lies across the edge.
  - A cast at the triangle's centroid (28.21461, 108.53503) hits it at y -0.000002.
  - So this probe sits exactly on the outer edge of main's kept region at the seam, and the neighbouring area across that edge is uncovered at deck level. Whether that area is a real sliver gap or just the edge of the cut is NOT resolved.
- Report delivered 20:15. Remaining gaps are listed in the report.

## Handoff (2026-11-22, end of round 6)

The code is left as it is at the end of round 6, with no reverts. No Godot is running. Nothing is committed.

### 1. Results to date

Held rows of `equivalence_report.md`. Tolerances never changed: height and wall offset 0.05 m, surface id exact outside a 0.25 m band.

| Held row | Round 1 (first report) | Round 5 (19:18-19:22) | Round 6 (20:02-20:06) |
|---|---|---|---|
| height: out / misses / max / p99 / p99.9 | 146 / 1 / 0.221 / - / - (98,120 samples) | 2 / 0 / 0.1252 / 0.0045 / 0.0067 (98,648) | 2 / 0 / 0.1252 / 0.0044 / 0.0103 (98,648) |
| surface: mismatches | 1 (97,033) | 0 (97,561) | 0 (97,561) |
| wall: out / misses / max / p99 / p99.9 | 146 / 10 / 0.515 / - / - (9,234) | 20 / 0 / 0.2544 / 0.0061 / 0.0644 (9,233) | 20 / 0 / 0.2544 / 0.0061 / 0.0644 (9,233) |

Bake self-checks (`bake_run.txt`):

| Check | Round 5 | Round 6 |
|---|---|---|
| seam probes missing, Castle | 9,845 of 791,789 | 9,803 of 791,789 |
| seam probes missing, Dungeon | 18,285 of 2,807,477 | 18,080 of 2,807,477 |
| step-vertex fall-throughs, Castle / Dungeon | 0 / 2 | 9 / 3 |
| base-grid unexpected open edges | 0 / 0 | 0 / 0 |
| ground triangles, Castle / Dungeon | not recorded (more than 101k / 103k) | 391,334 / 883,840 |
| bake time (both tracks, plus mirrored load checks) | 534 s | about 650 s |

Other results:
- `checked_query` and the story-006 load checks pass on both tracks, normal and mirrored, with the native `CollisionQuery` from story 067.
- gdUnit `tests/integration/collision/generator_bake_test.gd`: **10/10 PASS, exit 0** (20:07, after `build_native.sh --check` printed CHECK PASS; `gdunit_generator_bake_test.txt`).
- The extractor exports with exit 0, and both JSON files contain 0 `src/legacy` and 0 `res://`.
- `tools/core_greps.sh`: the story-008 rule passes on the real tree and fails on the planted scratch copy (round 1).
- The story 065 "Retire at A3" note lists the four tools and the test.

### 2. Every failing point (round 6)
- **Seam clusters** (the probe's holding deck, then "no hit" at that deck's level):
  - Castle, main/drawbridge seam: x 28.19-28.22, z 108.53-108.95, main at 0.0.
    - (28.21585, 108.5312) lies exactly on an edge of main triangle 26638, and nothing at deck level lies across that edge.
    - A cast at that triangle's centroid hits it (y -0.000002).
  - Dungeon: (12.35-12.38, 176.26-177.09) at about 1.12, and (20.91-20.99, 176.97-177.85) at 1.08-1.12.
  - The rest of the 9,803 / 18,080 misses: only the first 10 of each are listed (`EDGES_LISTED`).
- **Step fall-throughs:**
  - Castle: (130.83, 197.80) step 2.404-2.411; (137.35, 191.30) 3.346-3.352; (138.59, 186.74) 3.773-3.778; (138.56, 183.18) 4.093-4.098; (135.36, 175.61) 4.838-4.844; (129.82, 171.26) 5.480-5.486; (119.65, 171.45) 6.232-6.238; (-55.90, 246.35) 4.685-4.690; (-62.54, 15.64) 2.268-2.273.
  - Dungeon: (27.09, 4.04) 6.398-6.404; (29.14, 4.01) 6.414-6.421; (36.86, 124.36) 3.520-3.526.
  - Round 5's Dungeon points (-1.51, 240.77) and (-1.47, 241.29) are no longer reported.
- **Drawbridge along 86.63, lateral 1.08** (86.74, 143.48): height -0.073 m, the cast lands on the floor. A real deck hole; the frozen surface is smooth there (jump 0.023 within 1 cm).
- **Main 763.25, side +1:** wall -0.254 m (frozen barrier 10.032, wall_at 9.780). The frozen barrier is smooth there (jump 0.004), so this is a bake error.
- **Other held failures:** 18 wall samples and 1 height sample. Each has its verdict in the report; most walls are on the drawbridge taper at along 17.75-23.5 and main 311.5 / 724.0, several of them frozen discontinuities. The remaining held height failure (+0.125 at main 1074.83) is a frozen discontinuity.

### 3. What each round tried, and what it did to the numbers

| Round | Change | Effect |
|---|---|---|
| 1 | First bake: per-path decks with mitre cross-sections; 1 m cells; global-nearest heights; pads and zones clipped exactly; ramp wedge; floor; walls at wall_at; fold and junction drops | height 146 out, wall 146 out (first report) |
| 2 | Own-segment heights (keeps the frozen inside-of-turn step); 3 cm skirt under walled edges; ownership cut on the frozen switch line (`_cut_tri`) | height 146 -> 44, wall 146 -> 99; seam holes appeared |
| 3 | Shared boundary rows plus exact-endpoint lerp; frozen-step vertices nudged 2 mm (`STEP_OVERLAP`); base-grid watertightness and step-cast checks; walls on the frozen barrier (`_barrier`) with clipped fold chords; probe radius 0.01 m | wall 99 -> 32; height stayed 44; step casts 0 fall-through on Castle |
| 4 | Seam cells split up to 5 levels (`_seam_tri`); junction walls clipped, not dropped; seam-cast check; case-by-case verdicts | height 44 -> 24, 0 misses; surface 0; wall 32 -> 29; seam check FAIL (8279 / 17572); bake about 5 min |
| 5 | Probes test the deck the frozen game assigns; windowed owner search; adaptive deck cells (`_refine_tri`) and wall pieces (`_wall_refine`); margin-based seam split (`_seam_margin`) | height 24 -> 2, wall 29 -> 20 (0 misses, main 725 fixed); seam miss rate 19% -> 1.2% / 0.65%; bake 9 min; triangle count jumped |
| 6 | T-junction repair (`_fix_t_junctions`), `SEAM_OVERLAP` 2 mm, `RAMP_LIFT` 0.005 -> 0.01 | **did not help; made step checks worse**: seam misses about the same (9,803 / 18,080), step fall-throughs 0/2 -> 9/3, triangles 391k / 884k |

### 4. Root-cause hypothesis and design alternatives

**Hypothesis.** Each road builds its deck on its own, and two overlapping decks are then cut on a computed ownership line. The decks have unrelated triangulations, so their cut chords, T-junctions and nudged step vertices never share vertices. Along the seam a ray can land on the open edge of one deck with the other deck already cut away. Every fix so far refined the cut (deeper splits, probes, overlap, T-junction repair) instead of removing it. That multiplied the triangles and made new open edges (the step fall-throughs in round 6). The frozen ownership rule itself is consistent: the 5 cm map in `s008_diag.gd` shows each point owned by exactly one road, matching the bake.

**Alternatives:**
- **A. One merged deck per level, built from a 2D union of the road footprints, with heights from the owning road.**
  - Each road's deck outline (offset of the centre line at reach, plus skirt) is unioned per level (`Geometry2D.merge_polygons`).
  - Triangulate the union once (constrained triangulation, or a grid clipped to the union), then set each vertex height from the road the frozen game gives it to.
  - Ownership steps (drawbridge 0.13 over main 0.0) become one shared cut polyline inserted into the single mesh, with duplicated vertices on both sides and the same XZ, so it is watertight by construction.
  - Triangles: about the round-3 base count, Castle about 101k and Dungeon about 103k including floor, zones and ramps, minus the doubled overlap. With adaptive refinement capped near tight turns, about 100-120k per track: near ADR-0005's 120k WARN, under the 160k FAIL.
  - Risk: a constrained triangulation in GDScript (Geometry2D offers none with holes); a clipped grid avoids it.
- **B. Extend one deck under the other, with no cut at all.**
  - Keep main whole. Trim each branch only to its own outline, overlapping main by a margin.
  - Triangles: about the base count, about 100k.
  - Fails the height tolerance wherever the lower deck owns the point. At the drawbridge (0.13 over main 0.0, a frozen step) the upper deck wins the ray, so the error is up to 0.13 m in the overlap. Acceptable only if the owner rule is changed to "upper deck wins", which is a design change for the owner, not a bake fix.
- **C. Sample the frozen support directly.**
  - The extractor exports `TrackModel.query(p).support` and road ownership on a per-level grid over the deck footprints (0.5 m, adaptive near steps).
  - The bake triangulates that grid as one mesh per level, splitting quads on frozen steps.
  - Triangles: Castle deck area about 12,000 m2 at 0.5 m is about 96k, about 50-70k with coarser cells where flat.
  - JSON grows by several MB per track.
  - Watertight by construction, and it carries the frozen discontinuities as data.

### 5. Bake time and triangle count against ADR-0005
- ADR-0005 import limits are 120k triangles WARN and 160k FAIL. Round 6 is 391,334 (Castle) and 883,840 (Dungeon): 2.4x and 5.5x the FAIL limit.
- Most of the growth is seam splits (round 5: 305k Castle and 1.1M Dungeon split operations) and T-junction fans (round 6).
- Bake time: 4 s (round 1) -> about 5 min (round 4) -> 9 min (round 5) -> about 11 min (round 6). This is GDScript nearest-segment searches inside the seam subdivision and probe generation (2.8M probes on Dungeon).
- The equivalence run itself takes about 3-4 min.
- Any redesign should hold the base count of about 100k and remove the seam probes as a bake-time cost.

### 6. Files and constants per round, and what to revert
- **Files** (all under story 008):
  - `tools/legacy_track_export.gd`; `tools/legacy_test_bake.gd`; `tools/spline_mesh_equivalence.gd`; `tools/legacy_bake_tri_dump.gd` (round 4);
  - `tests/integration/collision/generator_bake_test.gd`;
  - the `tools/core_greps.sh` rule; the story 065 note.
  - Scratch, not in the repo: `s008_diag.gd` in the session scratchpad.
- **Round 1:** ALONG_STEP 1.0, LAT_STEP 1.0, RAMP_STEP 0.5, RAMP_LIFT 0.005, WALL_HEIGHT 2.0, WALL_BELOW 0.5, WALL_STEP 1.0 (0.25 from round 1b), JUNCTION_EPS 0.05, OPEN_EPS 0.01, FLOOR_MARGIN 20, NEAREST_WINDOW 6, PROBE_LIFT 2.0, PROBE_MAX_DROP 4.0, MIN_GRILLE_HALF 0.1, AREA_EPS 1e-4, CLIP_AREA_REL 0.01, MIN_MITRE_COS 0.5; exporter KEY_DT 1/60, STATIC_PERIOD 1.0. **Keep.**
- **Round 2:** EDGE_SKIRT 0.03, CUT_ITERATIONS 10, `_cut_tri`, `_owner_of`, `_frozen_prefers`; the exporter's road_keep_band and branch_switch_margin. **Keep `_frozen_prefers` and the exports; replace the cut with the redesign.**
- **Round 3:**
  - STEP_EPS 1e-4, STEP_OVERLAP 0.002, ROOT_MARCH 0.1, ROOT_BISECT 24, ROOT_SPAN 2.0, STEP_CAST_START 0.5, STEP_CAST_EPS 0.001, EDGES_LISTED 10;
  - `_barrier`, `_boundary_row`, `_check_edges`, `step_cast_problem`, `_clip_fraction`; exporter `query_window`;
  - equivalence WALL_PROBE_RADIUS 0.01, `_frozen_barrier`, WALL_MARCH 0.25, WALL_BISECT 16.
  - **Keep.** Re-check STEP_OVERLAP under the redesign.
- **Round 4:**
  - SEAM_DEPTH 5, SEAM_PROBE_IN 0.005, SEAM_CAST_TOL 0.02, `_seam_tri`, `seam_cast_problem`, `_junction_fraction`;
  - equivalence CASE_PROBE 0.01 and the case verdicts.
  - **Revert the seam subdivision** (`_seam_tri` and SEAM_DEPTH). Keep the case verdicts, the junction wall clip, and a seam-check idea redesigned for the new deck.
- **Round 5:**
  - REFINE_TOL 0.005, REFINE_DEPTH 3, WALL_REFINE_TOL 0.005, WALL_REFINE_DEPTH 4;
  - `_refine_tri`, `_wall_refine`, `_wall_piece`, `_seam_probe`, `_owned_at`, `_seam_margin`.
  - **Keep** `_wall_refine` / `_wall_piece`, and `_refine_tri` with a triangle budget. **Revert** `_seam_margin`, `_owned_at`, `_seam_probe` together with the seam subdivision.
- **Round 6:** TJ_EPS 1e-4, TJ_HEIGHT_TOL 0.007, TJ_CELL 0.5, TJ_MAX_EDGE 2.0, SEAM_OVERLAP 0.002, `_fix_t_junctions`, RAMP_LIFT 0.01. **Revert all of it** (RAMP_LIFT back to 0.005): it did not help and made the step checks worse.
- **Open items carried:**
  - The shared-vertex surface id is a logged open item; the coordinator will write the rule into the collision GDD.
  - Dungeon's `mine_rail` `floor_drag_mult` 1.25 is baked as plain road (story 026).

## Round 7 (2026-11-24, new agent; takes over from the handoff)

Design chosen: **A, built as "cover, never cut away"** (A's goal of one surface with shared vertices, reached without a 2D union or a constrained triangulation, neither of which exists in Geometry2D):
1. No deck cell is ever dropped. Each road's deck covers its whole footprint, so the union of the decks covers every point by construction. Holes come only from removed area, and none is removed.
2. Every deck vertex gets the frozen support height at its XZ: the owning road's height under `_frozen_prefers` (`_sample_at`), else its own. In an overlap the two decks describe the same function, so a ray hitting either deck gets the frozen height.
3. Refinement is conforming: the split decision and midpoint vertex of each edge, and its ownership cut point, are cached per edge (`DeckCtx.split` / `cuts`). Two cells sharing an edge always get bit-identical vertices, so there are no T-junctions by construction and `_fix_t_junctions` is gone.
4. A leaf with two owners is split on the bisected ownership chord into two polygons. Both keep the same chord XZ, each with its own owner's height. Nothing is removed, so an ownership step is a fold, never a gap.
5. Checks: the base-grid check is kept. A new final-mesh check confirms every emitted deck edge has its expected partner count in XZ (0 unexpected = watertight). The seam probes are now 3 per cut chord (at the chord and 2 mm each side; a hit on either side's height counts), and the step casts are kept.
6. Why not C: it needs extractor and JSON changes (MB per track), and a grid smears the frozen steps that the held rows include (truth is `query(p, -1, y_ref)`; ownership and mitre steps are NOT banded).
7. Triangle budget: the deck height is affine across a cross-section inside a segment, so the base cells go to ALONG_STEP 1.5 / LAT_STEP 2.5, and the conforming refinement (REFINE_DEPTH 4) adds cells only where the frozen surface bends or steps. I12 counts ground + walls against 120k WARN / 160k FAIL; the runner prints it and FAILs over 160k.
8. Reverted: `_seam_tri`, `_seam_margin`, `_owned_at`, `_seam_probe`, `_cut_tri`, `_owner_of`, `_fix_t_junctions`, TJ_*, SEAM_OVERLAP, SEAM_DEPTH, SEAM_PROBE_IN, SEAM_CAST_TOL; `RAMP_LIFT` back to 0.005. Kept: walls, `_wall_refine`, shared boundary rows, STEP_OVERLAP, the step casts, `_frozen_prefers`.
9. Main 763.25 wall (Python replica of `_barrier` / `_wall_refine` from the JSON): the bake's main side +1 wall crosses the probe ray at 10.0316, matching the frozen 10.032. The 9.78 face is not main's wall there; to be re-measured after the rebuild.
10. Exact whole-path nearest search sped up by 16-segment chunk boxes (branch and bound; same result, same tie order).

- [x] Step 1: code written (no Godot needed).
  - `tools/legacy_test_bake.gd`: round 4-6 seam code removed; new `DeckCtx`, `_sample_at`, `_owner_height`, `_row_samples`, `_bake_deck`, `_boundary_row` (owners), `_deck_tri` (conforming), `_deck_leaf`, `_cut_point`, `_deck_poly`, `_check_final`; chunked exact `BakePath.nearest`; `_lift_snap` (clip pieces keep exact corners); I12 budget line (`budget_problem`, TRI_WARN 120000 / TRI_FAIL 160000); new stats.
  - `tests/integration/collision/generator_bake_test.gd`: two-road seam fixture (`_seam_fixture_doc`), `test_two_road_seam_has_no_hole_and_each_side_has_its_owner_height` (7k casts over 5 lines across the seam; owner heights), `test_two_road_seam_bake_checks_pass`.
- [x] Step 2: bake run 01:59-02:03 (`bake_run.txt`, exit 1 on the seam probes only). Parse clean.
  - Castle: 109.5 s; ground 47,889 (decks 47,143, ramps 402, zones 342, floor 2) + walls 24,990 = 72,879 (I12 PASS). Base grid 0 unexpected; emitted deck edges 73,794, 0 unexpected. Step casts 0 of 2,023 fall through. Seam probes 4 of 6,726 fail: 2 hit 2.5 cm ABOVE both sides at (83.04, 143.27) (the drawbridge gate span end, where the mover box is at t = 0); 2 get no hit: (24.165, 112.799), which is 0.68 m inside main's deck and 0.61 m inside the drawbridge's, and (23.874, 114.171), exactly on the corner where both open deck edges meet.
  - Dungeon: 120.1 s; ground 51,699 + walls 21,942 = 73,641 (I12 PASS). Watertight 0 / 0 unexpected. Step casts 0 of 1,989. Seam probes 4 of 12,081 with no hit: 3 at (12.60, 187.56), 1 at (-70.22, 346.14).
  - Was (round 6): Castle 391,334 / Dungeon 883,840 ground; about 650 s; step 9 / 3; seam 9,803 / 18,080.
- [x] Step 3: scratch diagnostic `diag.gd` (scratchpad, 02:04-02:06). For every ground triangle within 1 mm of each no-hit probe it lists the height there, then casts at the probe and 1 mm around it.
  - Castle (24.165, 112.799), Dungeon (12.599, 187.559) and (-70.224, 346.141): exactly a FOLD vertex (a cut point where the two owners' heights differ: 0 / 0.128, 1.0007 / 1.1136, 1.0243 / 1.0371). The exact cast falls to the floor; casts 1 mm away in all 4 directions hit a deck. The low and high polygons meet there at 2 vertices of one XZ, so neither is a full fan: the same pinhole round 3 fixed at mitre steps with STEP_OVERLAP.
  - Castle (23.874, 114.171): under 1 mm outside the drawbridge's open outer edge (frozen distance 2.4999 against reach 2.5); the probe sat on the deck's outer boundary, which is the deck-edge band.
  - Castle (83.04, 143.27): the hit is 2.5 cm ABOVE both sides, at the drawbridge gate span end (the mover box at t = 0). Not a fall-through.
- [x] Fixes:
  - at a fold, the cut point of the side with the higher owner code moves STEP_OVERLAP (at most half the way) into the other side, so the two polygons overlap by a 2 mm sliver (the kept STEP_OVERLAP mechanism). Fold chords carry FOLD_TAG (seen once each in the final check);
  - seam probes move inside the leaf (the chord middle, and each cut point 2 mm toward the leaf centroid);
  - the seam check uses the step check's rule: a fall-through is a miss or a hit under the lower side. Hits above are counted and printed (`seam_cast_report`), not hidden.
- [x] Step 4: bake 02:21-02:24 + equivalence 02:24-02:26 (fold overlap in).
  - Seam probes got worse: Castle 12 of 6,633, Dungeon 30 of 11,949. One emitted edge was seen 3 times (an edge under 0.1 mm long).
  - Equivalence held rows: height 9 out (max 0.1256), surface 0, wall 20 out (max 0.2544, unchanged: the walls are untouched).
  - The probe expected heights mixed the two sides at the chord middle (my bug): fixed, side picked per owner and heights computed at the probe XZ.
- [x] Step 5: combined diagnostic (02:29-02:33).
  - Main 763.25 wall: the bake's main wall crosses the probe ray at 10.0286 (frozen 10.032). The 0.254 error is from something within the 0.01 m probe sphere near s 9.78 that does not cross the ray. OPEN.
  - Castle (23.67, 112.02) and the Dungeon seam points: the hit is an UNCUT leaf spanning an ownership step (tri 3372: 0.0 / 0.1285 / 0.1285 over 0.85 m). Causes: (a) a wedge of one owner inside a leaf whose 3 corners have another owner (refinement split on height only); (b) `_sample_at` took the first other road that beat this one pairwise, not the frozen single best (Dungeon has 2 halls overlapping main).
  - Fixes: `_sample_at` replicates TrackModel.query exactly (best by `_better` over all roads at the level, then main's keep rules through `_frozen_prefers`, then the winner's deck test, else the highest deck holding p); edges and centroids are also split when the sampled owner is none of their corners' owners. Edges under 0.1 mm are counted on their own (`degenerate_under_0.1mm`).
  - Main 1071-1076 (held 0.051-0.06, frozen smooth): main next to its own other leg (a 1.94 m frozen jump within 1 cm). Not yet diagnosed.
- [x] Step 6: bake 02:32-02:35, equivalence 02:35-02:37, gdUnit 02:37.
  - Seam probes 0 fall-throughs on both tracks (Castle 6,750, 1 hits a mover above; Dungeon 12,483). Step casts 0 / 0. Dungeon watertight. Castle: 1 emitted edge seen 4 times (want 2) on the drawbridge at (83.52, 143.81), the gate span end; 1 degenerate edge (0.02 mm).
  - Equivalence unchanged (height 9 out, max 0.1256; wall 20).
  - gdUnit: `test_two_road_seam_has_no_hole_and_each_side_has_its_owner_height` FAILED, with casts at (33.45-33.465, -3.1) returning 0.053-0.078. This is the new regression test failing against the bug (seen failing before the fix). 9 test cases reported.
- [x] Step 7: fixture triangle dump (`diag_fx.gd`): tri 1947 of main's deck had a cut vertex at x 33.49999 with the BRANCH height 0.13. BUG in `_cut_point`: `at_q` was a copy of `at_p`, so when the p side was the shifted one, the q side kept the p side's height. Fixed (`at_q` = (cp, hq) at a fold). Fixture dump after the fix: 0.0000 at both failing points.
- [x] Step 8 (final evidence, all from the current code): bake 02:40-02:44 (`bake_run.txt`, exit 1), equivalence 02:54-02:56 (`equivalence_report.md`, `equivalence_run.txt`, exit 1), `build_native.sh --check` CHECK PASS, gdUnit 02:57 (`gdunit_generator_bake_test.txt`) **12/12 PASS, exit 0**.
  - Castle: 109.9 s; ground 48,040 + walls 24,990 = 73,030 (I12 PASS). Dungeon: 124.5 s; ground 52,391 + walls 21,942 = 74,333 (I12 PASS).
  - Seam probes: 0 of 6,750 / 0 of 12,483 fall through (1 Castle probe hits a mover above). Step casts: 0 of 2,023 / 0 of 1,989. Base grid: 0 / 0 unexpected.
  - Emitted-deck check: Dungeon 0 of 86,245. Castle 1 edge seen 4x (want 2) on the drawbridge at (83.52, 143.81)-(83.63, 143.69), the gate span end, plus 1 degenerate edge (0.02 mm, counted on its own). This one edge is why the bake exits 1. OPEN.
  - Equivalence held rows: height 5 out / 0 misses / max 0.1256 (main 1074.83 and 1075.12 FROZEN DISCONTINUITY; main 1075.09, 1076.42 and 1071.66 bake errors of 0.060, 0.052 and 0.051 beside a 1.94 m frozen jump where main overlaps its own other leg: OPEN); surface 0; wall 20 / 0 / 0.2544 (unchanged, walls untouched; 763.25 OPEN, see step 5).
  - The round 6 main/drawbridge seam errors (0.115 at main 170.93) and the drawbridge 86.63 hole are gone.

### Round 7 remaining items
1. Castle drawbridge emitted edge seen 4x at the gate span end (83.5, 143.8): not diagnosed.
2. Main 1071-1076: 3 held heights 1-1.2 cm over tolerance; the bake gives no ownership between legs of the same road (main against main).
3. Wall main 763.25 (0.254): the bake wall is at 10.0286. The probe sphere touches something near s 9.78 that does not cross the ray; next, list the wall triangles within 0.02 m of that ray.
4. Kart contact on the doubled layers in deck overlaps (same heights within REFINE_TOL): ray casts are covered; sphere and shape contact are not tested (story 026).
5. Carried: E-25 shared-vertex surface id; mine_rail floor_drag_mult (story 026); 3 deck triangles classified by centroid on each track.

## Round 8 (2026-11-24; coordinator items 1-3)

- [x] Diagnostic `diag8.gd` (scratchpad), Castle, on the round 7 code:
  - Item 3, wall main 763.25: the baked wall follows a real frozen notch (barrier along the perpendiculars: 9.71 at 762.75, 10.13 at 763.0, 10.03 at 763.25, 9.71 at 763.5). The notch's side wall (tris 11992-11997) runs within 8 mm of the 763.25 probe ray, almost parallel to it, and the 0.01 m probe sphere touches it at 9.7772. The same sweep with a 0.001 m sphere hits at 10.0300 (frozen 10.032: 2 mm). PROBE ARTEFACT, not the mesh. Equivalence WALL_PROBE_RADIUS 0.01 -> 0.001, with the reason in the report text (the same reason round 3 gave for 0.1 -> 0.01).
  - Item 1, the drawbridge edge seen 4x: the ground triangles there have cut points within 1e-5 m of one vertex (83.51833 / 83.51834 / 83.51835, 143.813): the ownership line passes within float noise of a leaf corner, so near-coincident cut points make sliver fan polygons. Fix: a cut point stays CUT_END_GAP (1 mm, at most a quarter of the edge) from its edge's ends.
- [x] Item 2, main 1071-1076: `_sample_at` adds the road's own other leg. The whole-path levelled nearest (`BakePath.nearest(..., exclude = seg)` skips the own leg's window) becomes this road's hit when it is nearer than the own leg, with owner code OTHER_LEG (-3). That leg and the own leg (-1) are distinct owners, so the leaf split cuts between them. `_owner_height` handles OTHER_LEG; boundary rows share every owner other than -1. In the off-deck fallback the own leg still counts as a holder (its deck is in the mesh).
- [x] Final run (REFINE_DEPTH 4; these are the evidence files): bake 03:03-03:06 **exit 0**, equivalence 03:06-03:08 (exit 1), gdUnit 03:09.
  - Castle: 104.5 s; ground 48,237 + walls 24,990 = 73,227 (I12 PASS). Watertight: base grid 0, emitted deck edges 0 of 76,486 unexpected, no degenerate edge (item 1 FIXED). Seam probes 0 of 7,008 fall through (1 hits a mover above); step casts 0 of 2,023.
  - Dungeon: 101.9 s; ground 52,401 + walls 21,942 = 74,343 (I12 PASS). Watertight 0 of 86,245. Seam probes 0 of 12,483; step casts 0 of 1,989.
  - Equivalence held rows: height 5 out / 0 misses / max 0.1256 (unchanged: main 1074.83 and 1075.12 FROZEN DISCONTINUITY; main 1075.09 0.0602, 1076.42 0.0518, 1071.66 0.0507 bake errors); surface 0; **wall 20 -> 3 out**, max 0.2544 -> 0.0616 (drawbridge 17.75 0.0616 and 18.25 0.0565 bake errors; 22.50 0.0551 FROZEN DISCONTINUITY). 763.25 is now within tolerance (item 3 FIXED as a probe artefact).
  - `build_native.sh --check`: CHECK FAIL (3), stale DLL. The other stories changed the native sources; not mine to build. gdUnit: all 12 test cases PASSED; the suite reports FAILED (exit 100) only because the story-066 `before()` guard refuses the stale DLL. Re-run after a rebuild.
- [x] Item 2 result: OTHER_LEG changed nothing at main 1071-1076 (same 3 values), so the residues are not leg ownership. Experiment REFINE_DEPTH 5 (8 cm leaves; ground 59,103 / 64,285): height 5 -> 3 out (1075.09 and 1076.42 under tolerance; 1071.66 0.0566 remains), so they are mainly RESOLUTION at a steep, tight inside turn (a 1.94 m frozen mitre jump right beside them). But depth 5 made the seam check FAIL (Castle 21 of 11,259, Dungeon 16 of 19,788 fall through at fold seams), so the fold / CUT_END_GAP logic is fragile at 8 cm leaves. REVERTED to 4; evidence files restored from the depth-4 run (same code as now).

### Round 8 remaining items
1. Main 1071-1076: 3 held heights 0.051-0.060. Next: make the fold overlap robust at small leaves (seam fall-throughs at depth 5), then refine deeper only where the frozen surface steps (steep, tight inside turns).
2. Drawbridge walls 17.75 / 18.25 (0.062 / 0.057, frozen smooth): the taper; not diagnosed.
3. gdUnit needs a run on a fresh DLL (the 12 cases pass; the guard fails).
4. Carried: kart contact on the doubled overlap layers (story 026); E-25; mine_rail floor_drag_mult (story 026); 3 centroid-classified triangles per track.

## Round 9 (2026-11-24; coordinator items 1-3, last bake round before review)

- [x] Diagnostic `diag9.gd` (scratchpad; REFINE_DEPTH set to 5 only for this run, then put back to 4):
  - Item 2, drawbridge walls 17.75 / 18.25 side -1: BAKE ERROR, not the probe. Sweeps at r 0.01 / 0.001 / 0.0001 hit at 4.9797 / 4.9948 / 4.9970 and 5.4315 / 5.4485 / 5.4508, against frozen 5.057 / 5.504. The wall piece crossing the ray is ONE unrefined chord over segment 71 (0.33 m, a fast taper), from (31.0938, 112.2424) to (31.4124, 112.3127). `_wall_refine` tests only the middle cross-section, which lies on the chord within 5 mm, while the barrier between the cross-sections bulges 6 cm out (the frozen jump within 1 cm is 0.009: a steep notch side, not a discontinuity).
  - Item 1, depth-5 seam fall-throughs: 1-2 mm GAPS between the two polygons of a fold. Castle (23.782, 112.376): tri 3415 (0.128) and tri 3581 (0.0) leave the probe just outside both (barycentric -0.006 / -0.001), and the leaves there are about 25 cm (refinement stopped before depth 5 on height). Not reproduced on the two-road fixture at depth 5 (0 fall-throughs, `diag_fx2.gd`). Root cause not found; the cut code reads correct (the higher-code side reaches over).
- [x] Fixes:
  - refinement: any split (height or ownership) still stops at REFINE_DEPTH 4, the setting proven at 0 fall-throughs. New REFINE_DEPTH_SMOOTH 6: an edge whose two ends and midpoint have one owner, or a centroid whose cell has one owner, is still split while the frozen height bends beyond REFINE_TOL. So the extra depth goes only where the surface bends, and ownership cuts stay at the validated leaf size;
  - walls: `_wall_refine` also tests the 1/4 and 3/4 cross-sections of each piece, so a notch between cross-sections splits the piece.
- [x] Bake 03:36-03:42 (`bake_run.txt`) **exit 0**; equivalence 03:42-03:45 (`equivalence_report.md`, `equivalence_run.txt`) exit 1.
  - Castle: 168.4 s; ground 58,402 + walls 25,394 = 83,796 (I12 PASS); 5,052 one-owner splits past depth 4; watertight 0 of 91,735 unexpected; seam probes 0 of 7,008 fall through (1 hits a mover above); step casts 0 of 2,023.
  - Dungeon: 163.2 s; ground 55,554 + walls 22,100 = 77,654 (I12 PASS); watertight 0 of 90,976; seam 0 of 12,483; step 0 of 1,989.
  - Equivalence held rows: **height 2 out** / 0 misses / max 0.1256 (main 1074.83 FROZEN DISCONTINUITY; main 1071.66 -0.0636 bake error); surface 0; **wall 1 out** / 0 / 0.0551 (drawbridge 22.50 FROZEN DISCONTINUITY). Drawbridge 17.75 / 18.25 FIXED by the quarter-point wall refinement. Main 1075.09 / 1076.42 FIXED by the one-owner deep refinement.
  - `build_native.sh --check` at 03:45: CHECK FAIL (3), stale DLL (the other stories have not rebuilt yet). gdUnit is waiting for that.
- [ ] Main 1071.66: frozen = segment 856 at distance 7.617 (3.1176); segment 855 at t = 1 is only 2 mm farther (3.1788): the point is about 2 cm on segment 856's side of a 6 cm inside-of-turn mitre step (the case probe's +/-1 cm does not cross it). The mesh gives about 3.054, lower than both. Triangle dump (`diag.gd`): ONE leaf covers it, tri 41912, about 1.7 m long, corners 3.179 / 2.777 / 2.774. The frozen height bends sharply near one end of its edges (the segment projection clamps at t = 0 / 1 on the inside of this tight turn); the plane gives 3.062. The midpoint and centroid samples miss a bend near an edge end.
- [x] Fix: a deck edge also tests its 1/4 and 3/4 points (one owner required for splits past depth 4; mixed-owner splits still stop at 4).
- [x] Bake 03:52-04:03 exit 0, equivalence 04:03-04:08 (copies in scratchpad `bake_r9b.txt` / `equiv_r9b.md`):
  - Castle 326.1 s: ground 58,969 + walls 25,394 = 84,363 (I12 PASS); watertight 0 of 93,352; seam 0 of 7,107 fall through; step 0 of 2,023.
  - Dungeon 332.1 s: ground 58,896 + walls 22,100 = 80,996 (I12 PASS); watertight 0 of 96,473; seam 0 of 12,795; step 0 of 1,989.
  - **Held rows: height 1 out (main 1074.83, FROZEN DISCONTINUITY), surface 0, wall 1 out (drawbridge 22.50, FROZEN DISCONTINUITY). Every held residue is a proven frozen discontinuity.**
  - Bake time back up to about 11 min for both tracks: the round-8 other-leg search scans the whole path for every sample.
- [x] Speed-up, same results by construction: the other-leg search gets the own leg's distance as an exact pruning bound (`BakePath.nearest(..., max_dist)`; only a nearer leg is ever used), and edges already split by their midpoint at depth < 4 skip the quarter samples (same decision).
- [x] FINAL evidence (current code): bake 04:09-04:17 **exit 0** (`bake_run.txt`); equivalence 04:25-04:28 (`equivalence_report.md`, `equivalence_run.txt`; exit 1 only on the 2 proven frozen discontinuities); `build_native.sh --check` CHECK PASS 04:28 (`build_native_check.txt`); gdUnit 04:30 **12/12 PASS, exit 0** (`gdunit_generator_bake_test.txt`).
  - Castle 211.2 s: ground 58,969 + walls 25,394 = 84,363 (I12 PASS); watertight 0 of 93,352; seam probes 0 of 7,107 fall through (1 hits a mover above); step casts 0 of 2,023.
  - Dungeon 249.4 s: ground 58,896 + walls 22,100 = 80,996 (I12 PASS); watertight 0 of 96,473; seam probes 0 of 12,795; step casts 0 of 1,989.
  - Triangle counts are identical to the run before the speed-up (results unchanged; time 326 / 332 s -> 211 / 249 s).
  - Held rows: height 1 out (main 1074.83 +0.1256, FROZEN DISCONTINUITY: frozen jump 0.1253 within 1 cm); surface 0; wall 1 out (drawbridge 22.50 -0.0551, FROZEN DISCONTINUITY: frozen jump 0.0643 within 1 cm).

### Round 9 remaining items
1. Depth-5 fold gaps (all leaves at 8 cm): root cause not found. Avoided by design: ownership cuts stay at depth-4 leaves, and only one-owner splits go deeper. Not reproduced on the fixture.
2. Carried: kart contact on the doubled overlap layers (story 026); E-25 shared-vertex surface id; mine_rail floor_drag_mult (story 026); 3 centroid-classified deck triangles per track.

## Round 10 (2026-11-24; review fixes from review-lp.md, items 1-4 and 6-10; item 5 is tech debt)

Plan:
1. Equivalence gating (items 1-3): every wall row gets a frozen truth and is gated. Opening row = min(own frozen barrier, first frozen zone-fence crossing); junction and no-barrier rows = closure: where the ray leaves every corridor at the level. The held rows keep the tolerances and the 0.001 m probe.
2. Held residues are labelled "step-position residue", with the jump, the step-line offset (bisected) and the local leaf size. They pass only through `tools/spline_mesh_equivalence_allow.json` (id, jump, offset, reason). A stale entry FAILS. Non-gating rows: kart radius (VehicleStats.radius) and `wall_at`.
3. Bake (item 4): a dense per-level footprint ray sweep (staggered lattice per deck, cast from just above the level; slow path recasts from the highest candidate owner) and a wall-chord closure probe (1 mm past the chord line) at every joint and chord middle. Both report in bake_run.txt and FAIL the bake on any miss.
4. Item 9: the BAKED line has no time; the time goes on its own `TIME` line.
5. Items 6, 7, 10: `legacy_bake_tri_dump` goes into legacy_paths, plus a project.godot [autoload] check. Re-capture the real and planted-fail evidence.
6. Item 8 and test gaps: determinism on the mover and seam fixtures; a mesh-hash line for the real tracks; portcullis, drawbridge and cart mover conversion; wall openings; surface counts.
7. Runs: `--check`, then bake, equivalence, gdUnit (port 24690), core_greps, each when no Godot or scons process is running.

- [x] Batch 1 (items 1-3): `tools/spline_mesh_equivalence.gd` rewritten for gating. Truth per wall row (`_wall_truth`): held = own barrier; opening = min(own barrier, first frozen zone fence on the ray when the own segment is in the opening), else closure; junction and no-barrier = closure exit (`_closure`: the ray leaves every corridor at the level, from the own barrier or wall_at + 1 m, up to 40 m). New rows: kart radius (VehicleStats.radius from armored_cart.tres, not gated) and mesh vs wall_at (not gated). Case analysis (`_case`): frozen jump within 0.01 m, step-line offset (20 bisections), leaf size (ground: longest XZ edge of the hit triangle; wall: XZ chord). The label is "step-position residue" (was FROZEN DISCONTINUITY). Gate (`_gate`) against `tools/spline_mesh_equivalence_allow.json` (created empty; filled after the first run). `--plant=no-walls` mode for the planted fail. Sample ids `height|deck main#k`, `wall|path|along|side`.
- [x] Batch 2 (items 4, 8, 9): bake. `footprint_report` (dense per-level lattice, 0.5 m x 0.25 m, 1 cm inside the frozen deck edge, cast from 0.5 m over the own height; recast from the highest frozen candidate on a miss; fall-through = miss, > 0.25 m under the lowest candidate, or the floor). `wall_closure_report` (every unclipped chord's middle and every joint, 1 mm sphere along the chord normal, open when > 1 mm past the chord line). Both print PASS/FAIL in bake_run.txt and add to failures. `BAKED` lines carry no time; a `TIME` line per track; a `MESH HASH` line per track (`mesh_hash`, SHA-256 over faces, ids, walls and mover keys). `_wall_piece` returns bool and records unclipped chords.
- [x] Batch 3 (items 6, 7): `core_greps.sh`: `legacy_bake_tri_dump` is in legacy_paths (now defined once above the rule); a new rule for the project.godot [autoload] section.
- [x] Batch 4 (item 8, test gaps): `generator_bake_test.gd`: determinism over 4 fixtures by `mesh_hash` (movers included); a mover fixture (portcullis lift, drawbridge angle and its deck left out, cart, burst); a wall opening (no wall in the opening, the other side kept); pad and slick area and centroid; a levels fixture (a branch 3.4 m over a banked loop: casts from just over each level); a ramp on the bank; footprint and closure PASS on 3 fixtures; planted deck hole and wall hole each FAIL their check. Not done: an extractor test (the suite loads no frozen game by design). Extractor determinism is evidenced by a run instead (two exports, same hash).
- [x] Fix: line 561 `else:` was one tab too deep (my dedent script's first line); fixed, `--check-only` parse clean on the bake, equivalence and test files. `build_native.sh --check`: 1 CHECK PASS (06:05).
- [x] core_greps (items 6, 7, 10) re-captured 06:05: `core_greps_real.txt`: 18 PASS, exit 0 (the new autoload rule: 0 entries). `core_greps_planted.txt`: the scratch copy (src, tests, native/src, project.godot) plus a planted file that preloads `legacy_bake_tri_dump.gd` and names TrackModel, and an autoload `LegacyBake="*res://tools/legacy_test_bake.gd"`. Both story-008 rules FAIL on exactly those lines; the string-only mention is not matched. The story-009 autoload rule also FAILs there (the planted autoload's script does not exist in the copy, which has no tools/), exit 1.
- [ ] Bake started 06:0x (background).
- [x] Bake 06:05-06:10 (first run of the new checks), exit 1. Triangle counts are unchanged (84,363 / 80,996). Castle footprint 0 of 160,055 fall through. Dungeon footprint: 6 of 167,165 fall through, all on main's +1 side at s 444-453 near (-20, 373). Diagnostic `diag10.gd` (scratchpad): at a tight turn the deck's outer boundary is a straight chord between base rows (up to 1.5 m apart, never refined), while the frozen deck edge (= the wall line, wall offset = reach) bulges outside it. That leaves a deckless sliver up to about 0.12 m wide between the deck and the wall; the samples are 1 cm inside the frozen edge, 0.001-0.12 m from the nearest deck triangle. A REAL bake gap, unreachable by a kart centre (radius >= 0.85 m from the wall) but a footprint miss. Not fixed: outer-edge refinement is a bake-geometry change (own call for the coordinator/owner). Wall closure: 6,004 / 5,129 probes "past 0.0010" exactly = the probe radius. The native sweep's reported point comes from a rest query at the unsafe position (`write_blocked_hit`), up to a radius past the surface, so the probe now measures from the safe fraction (centre at the stop, plus r).
- [x] Bake 06:15-06:20 (closure fix): exit 1 on the 6 Dungeon footprint misses only. Wall closure PASS on both (Castle 23,233 probes, 234 in front; Dungeon 21,127, 33 in front; max past -0.00055 m). MESH HASH identical to the 06:05 run on both tracks. TIME: Castle bake 152.0 s + sweep 5.7 s + closure 0.2 s; Dungeon 158.9 + 5.8 + 0.2 s.
- [x] Equivalence 06:20-06:24 (allow-list empty): exit 1. Held rows: height 1 out (main 1074.83 +0.1256, jump 0.1253, offset 2.2 mm, leaf 1.96 m), surface 0, wall 1 out (drawbridge 22.50 -0.0551, jump 0.0643, offset 1.0 mm, leaf 0.06 m): both step-position residues and now allow-listed. Newly gated closure rows: opening 308 of 912 fail (all misses: no mesh wall at the frozen clamp, e.g. main 173.75-177.5 side -1 at 13.5 m), junction 222 of 1,181 (98 misses; mesh hits about 15.5 m where the union truth says 42 m, e.g. main 167.75 side -1 and branch 1 39-41 side +1), no-barrier 2 of 2. These are NOT step residues (mostly 'bake error (frozen smooth here)') and are not allow-listed: they need triage (closure truth model vs bake opening/junction walls).
- [x] gdUnit 06:28-06:32: 22/22 PASS, exit 0 (`gdunit_generator_bake_test.txt`). The 06:27 run failed 1 case (my fixture bug: Dictionary.merge without overwrite kept burst solid_body true) and the runner then stopped the suite at 15 cases.
- [x] FINAL equivalence 06:32-06:35 (`equivalence_report.md`, `equivalence_run.txt`), exit 1. Allow-list: 2 entries, 2 reproduced, 0 stale. Held rows: only the 2 allow-listed residues fail. Exit 1 comes from the 532 unlisted closure-row failures (opening 308, junction 222, no-barrier 2).
- [x] Planted fail 06:35-06:38 (`equivalence_planted_no_walls.txt`): every wall replaced by one far triangle. Every wall sample is a miss (held 9,233, opening 912, junction 1,181, no-barrier 2), 11,327 unlisted, and 1 stale entry (the height entry: deck rows are not sampled in plant mode, so it no longer fails). Exit 1. So the wall check fails when walls are absent, and a listed entry that no longer fails is stale.
- Open-edge band (not gated), now with the case analysis: worst 0.1330 at zone tourney_turf (58.01, 53.29) is a step-position residue (jump 0.1332, offset 6.8 mm). The other 0.06-0.11 entries are at main 96.9-104.3, lateral about 8.9, beside the tourney_turf zone, classed "bake error (frozen smooth here)", with leaves of 9.2 m and 42.3 m (coarse zone triangles next to the open deck edge). Lead, not diagnosed.

### Round 10 remaining items
1. Dungeon footprint: 6 fall-throughs in the sliver between the unrefined outer deck chord and the frozen edge (main s 444-453, side +1). Fix option: refine outer deck edges against the frozen edge (a bake-geometry change; needs a decision). The bake exits 1 until then.
2. Closure rows: 532 gated failures, not triaged. Opening: no mesh wall at the frozen clamp (the opening's widened offset), where the frozen game clamps but the mesh has only fences. Junction: the mesh hits about 15.5 m out where the union truth says 42 m. Decide whether the truth model (union of corridors, fence rule) or the bake (opening / junction walls) is wrong.
3. Not done: an extractor re-run test, a JSON byte-identity check over two exports, and a mover-keys check (AC1 test gap).
4. Item 5 (split the file, REFINE_DEPTH canary): tech debt, as instructed.

## Round 11 (2026-11-24; coordinator decisions: fix the Dungeon gap, triage the 532 closure failures, open-edge band if time allows)

Plan:
1. Deck outer edges: adaptive rows per segment. Each row interval is split while the frozen deck edge (`_barrier`, both sides) at its 1/4, 1/2 or 3/4 cross-section is more than DECK_EDGE_TOL off the chord (as `_wall_refine` does). Bake: footprint 0 on both tracks, under 120k triangles, hash stable across two runs.
2. Closure triage: trace the frozen kart's lateral clamp (kart_sim) at 2-3 opening and junction samples; put the frozen stop rule in the truth (or fix the bake), case by case.
3. Open-edge band at main 97-104, if time allows.
- [x] Frozen trace `diag11.gd` (frozen model only; note: 2 Godot processes from another story were up at launch, my mistake; it was a few-second run): kart_sim clamps |lateral| > wall_offset - radius on the road TrackModel.query returns, before zone_escape.
  - Main 167.75 / 168.0 side -1 (junction): the query hands the kart to the drawbridge at about 6 m and never clamps it up to 42 m, so the round-10 closure truth (42 m) matched; the bake's wall at 15.5 m is suspect.
  - Main 175.0 side -1 (opening): the clamp is the widened 13.5 m, but at about 13 m the query switches to the drawbridge, so the ray is not stopped. Own-barrier truth was WRONG for openings.
  - Main 25.0 side +1 (no barrier): the clamp is at 40.5 m (the query leaves the opening's segments).
- [x] Code: equivalence truth of the opening, junction and no-barrier rows is now `_frozen_stop` (the hinted TrackModel.query march, clamp at |lateral| > wall_offset, or a zone fence in an opening off the deck); `_closure` / `_union_excess` removed. Bake: walls in openings stand at the widened offset (the frozen clamp; stat `wall_pieces_at_opening_offset`); adaptive deck rows (`_deck_row_refine`, DECK_EDGE_TOL 0.005, DECK_EDGE_DEPTH 4; stat `deck_rows_refined`); `_barrier` march adaptive (step = max(0.1, half the negative excess)) for the widened offsets. Test: the opening test now expects the wall at the widened offset. Parse clean.
- [x] Bake 06:45-06:50 with adaptive rows: footprint 0 / 0, closure PASS, I12 Castle 114,592 / Dungeon 92,818. But seam probes FAIL: Castle 11 of 12,081 (the drawbridge gate end, 83.3, 143.7), Dungeon 2 of 13,176 (-69.58, 348.71). Full-width extra rows make thin cells (9 cm x 2.5 m) where ownership is cut, the same fold fragility as depth 5. REPLACED by edge fans (`_edge_fan`): the bulge between each outer deck chord and the frozen edge is filled by a fan polygon (chord ends moved 2 mm into the cell, frozen edge points at their support height). Interior cells are untouched, as in round 10. Stats `deck_edge_fans`, `deck_edge_fan_triangles`, `deck_edge_fans_failed`.
- [x] Bake 06:54-06:59 with edge fans: EXIT 0. Castle 86,939 (ground 60,097 + walls 26,842), Dungeon 82,764 (59,546 + 23,218), I12 PASS. Watertight 0 / 0; seam 0 of 7,155 / 0 of 12,795; step 0 / 0; footprint 0 of 160,055 / 0 of 167,165; closure 0 of 24,040 / 0 of 22,206. Edge fans 299 (1,170 triangles) / 177 (654), 0 failed; opening wall pieces 993 / 602. TIME: bake 138.1 s + 8.3 + 0.2 / 145.0 s + 8.9 + 0.3.
- [x] Equivalence 06:59-07:02 (frozen-stop truth, fans and opening walls in): exit 1. Held: height 1 (allow-listed, reproduced), surface 0, **wall 0** (max 0.0390; the drawbridge 22.50 residue is gone, so its allow-list entry is stale and now removed). Gated frozen-stop rows: opening 281 of 912 fail (279 misses), junction 297 of 1,181 (296 misses), no-barrier 2 of 2. Tool bug: a sample where nothing stops the frozen kart within the search (truth INF) and the mesh has no wall either was counted as a failure. Fixed (agree on a miss, or on a hit past the search). Added `--dump=` for triage.
- [x] Equivalence 07:02-07:06 (INF-agree fix): 527 unlisted gated failures in about 15 clusters. Opening: main side -1 s 199-260 (244, frozen stop about 56 m). Junction: drawbridge side +1 s 20-74 (214), secret_passage side -1 s 0-6.5 and 37-42 (47), main side -1 s 167-173.5 (18). Plus small clusters at main 25-27 / 106-107 side +1 (the opening's flared ends, step-position residues by the tool rule), main 174-174.75, main 1090.75, and no-barrier 2.
- [x] Trace `diag11b.gd` (frozen only, machine free): the drawbridge leaves main through main's side -1 opening over the moat. Past the drawbridge's offset the query gives main, in_opening and off deck, so kart_sim runs zone_escape. Off every zone over a hazard, zone_escape does nothing (the hazard takes the kart); my march wrongly went on to a far clamp (29-56 m). Fix in `_frozen_stop`: in an opening, off the deck and off every zone, a hazard returns its entry (negative: no wall expected before it; the mesh agrees on a miss or a hit at or past it), else, with a ground zone at the level, the put-back point (a stop).
- [x] Equivalence 07:07-07:10 (hazard rule): 343 unlisted. Junction 263 -> 48; the moat cluster (main side -1 s 199-260) is resolved. A new opening cluster, main side +1 s 32-100 (273), was "put back" at 9.0 m: my zone test used the centre-line height, but kart_sim gives zone_escape the kart's height (its support). Fixed to q.support.
- [x] FINAL runs (current code):
  - Bake 07:13-07:17 `bake_run.txt` **exit 0**. Castle 86,939 / Dungeon 82,764 (I12 PASS, < 120k). Footprint 0 of 160,055 / 0 of 167,165. Seam, step, watertight and closure all 0. MESH HASH identical to the 06:54 run on both tracks (dc5238d5... / 636cd4ee...).
  - Equivalence 07:10-07:13 `equivalence_report.md` exit 1. Held: height 1 (allow-listed, reproduced), surface 0, wall 0 (max 0.0390). Gated frozen-stop rows: opening 21 of 912, junction 48 of 1,181, no-barrier 1 of 2, so **70 unlisted** (from 532).
  - gdUnit 07:17-07:19: 22/22 cases PASSED. The suite reports FAILED (exit 100) only because the story-066 before() guard refuses a stale DLL (another story's uncommitted native/src/kart edits; `--check` CHECK FAIL (3) at 07:20). Re-run after their rebuild.

### Round 11 remaining items (the 70 unlisted)
1. Secret_passage side -1, s 0-6.5 and 37-41.75 (47 misses): the frozen stop is 34-37 m out and the mesh has no wall before it. Branch ends inside main: not traced yet.
2. Main side +1, s 25-27 and 106-107 (13): the opening's flared ends. Most are step-position residues (frozen jump 0.2-25 m within 1 cm), a few are "frozen smooth". Allow-list candidates after a check entry by entry.
3. Main side -1, s 1090-1091 and 1120.5-1121.25 (7, opening, misses): not traced.
4. Main 199.5 side -1 (mesh wall 0.216 m before the hazard entry) and main 167.75 side -1 (mesh wall at about 13.5 m, the frozen kart goes on to the moat at 42.75): 1 each.
5. No-barrier main 25.0 side +1 (truth 23.5 m, mesh miss).
6. Open-edge band at main 97-104: not diagnosed (no time).

## Round 12 (2026-11-24 07:22; the 70 unlisted failures of round 11; report by about 08:40)

Plan:
1. Trace the frozen clamp (diag12.gd, frozen model only) at secret_passage s 3.0 / 39.0 side -1, main 1090.5 / 1121.0 side -1, main 199.5 / 167.75 side -1 and main 25.0 side +1; fix the bake or the tool's truth per case.
2. Main +1 flared ends (13): prove each from the case analysis (jump, offset, leaf, what the mesh does); allow-list only real step-position residues.
3. Re-run the bake and the equivalence; gdUnit once `--check` passes (story 013 is rebuilding the DLL).
- [x] Trace `diag12.gd` 07:28 (frozen only, machine free):
  - Secret_passage s 3.0 / 39.0 side -1: the passage is at y 8 and joins main. The query hands the kart to main (deck at 8.0), whose clamp stops it 34.5-39 m out, where main is lower (off deck). The equivalence sweep was ONE horizontal ray at the passage height + 0.5, so it flew over main's lower wall. TOOL artefact (the frozen clamp is 2.5D). Fix: frozen-stop rows sweep piecewise (1 m pieces at the queried road's surface height + 0.5).
  - Main 1090.5 / 1121.0 side -1, main 25.0 / 106.5 side +1: off deck in an opening, off every zone at the kart's height, zone_escape moves the kart 0.22-0.75 m onto the nearest zone edge (fences hold it there). My round-11 "put back = stop" rule was WRONG and is removed (only a hazard ends the march there).
  - Main 199.5 side -1: zone 2 from 7.5 to 19.25 m, then the moat (hazard); main 167.75 side -1: drawbridge, then the moat at 42.75. To be re-checked with the piecewise sweep.
- [x] Equivalence 07:22-07:26 (piecewise sweep, no put-back stop): **17 unlisted** (from 70). Secret_passage 47 -> 0 and main 1121 -> 0. Left: 14 on main side +1 at the opening's flared ends (s 25-27, 106-107, incl. no-barrier 25.0), main 199.5 (mesh wall 0.215 m before the moat entry), main 1090.75 (frozen fence at 10.38 m on the deck edge), main 167.75 (mesh wall at 13.54 m; the frozen kart goes down the drawbridge to the moat at 42.75).
- [x] Flare proofs: 10 of the 13 flagged "step" have a step-line offset of exactly 0.0050 m = CASE_PROBE / 2, the signature of a linear RAMP (the opening's wall offset climbs 12 m per 0.25 m sample, so about 0.5 m per cm), not a step. The tool's step test is tightened: the frozen value must also change by more than the tolerance across 0.2 mm (STEP_WIDTH) around the located line. Re-run to see which are real steps.
- [x] Equivalence 07:27-07:31 (tightened proof): 17 unlisted. Real steps (the frozen stop jumps 15-31 m across 0.2 mm): main +1 at 25.00 (31.32 m, offset 2.6 mm), 26.25 (14.92, 2.4 mm), 26.75 (25.78, 4.7 mm), 106.00 (23.50, 1.2 mm). Steep ramps, not steps (change across 0.2 mm 0.004-0.013 m): 25.25, 25.50, 25.75, 26.50, 106.25, 107.00, 107.25. Smooth: 26.00, 106.50, 106.75, 199.50, 1090.75, 167.75.
- [x] Bake change: `_wall_piece` no longer clips a chord whose middle cuts back into the corridor on an opening or transition segment (`_near_opening`). At a flared end the frozen barrier itself runs almost radially, so the clip left gaps. Re-bake and equivalence next.
- [x] Bake 07:33-07:39 (no clip at openings) **exit 0**: Castle 87,457 / Dungeon 83,070, all checks 0 (footprint, seam, step, watertight, closure). Hash Castle 8afa73b4..., Dungeon 49e85884... Equivalence 07:39-07:42: still 17 unlisted, but 5 flare ramps now HIT the flare wall, 1.4-6.6 m early along the ray. At the flare the frozen barrier is about 1 degree off the ray (the offset climbs about 48 m/m), so the along-ray error is about 48x the perpendicular gap, which is about 3-14 cm. The along-ray measure is ill-conditioned there; not fixed in this round.
- [x] Allow-list: the 4 proved steps added (main +1 at 25.00, 26.25, 26.75, 106.00) with the measured jump, offset and reason.
- [x] FINAL (07:43-07:51, current code):
  - `--check` CHECK PASS at 07:43 (`build_native_check.txt`).
  - Equivalence 07:43-07:45 exit 1: allow-list 5 entries, 5 reproduced, 0 stale. Held rows: height 1 (listed), surface 0, wall 0. **13 unlisted**: 9 at the main +1 opening flares (ramps 25.25, 25.50, 25.75, 26.50, 106.25, 107.00, 107.25; smooth 26.00, 106.50, 106.75, minus the listed steps; see below), main 199.50, 1090.75, 167.75.
  - Bake 07:46-07:49 **exit 0**; MESH HASH identical to the 07:33 run (Castle 8afa73b4..., Dungeon 49e85884...), Castle 87,457 / Dungeon 83,070.
  - gdUnit 07:49-07:51: 22/22 cases PASSED. The suite reports FAILED only on the before() stale-DLL guard: `--check` passed at 07:49, then other stories' native edits (kart_body, race_sim, register_types) made the DLL stale before the run (CHECK FAIL (3) at 07:52). Re-run after their rebuild.

### Round 12 remaining items (13 unlisted)
1. Opening flares on main +1 (s 25.25-26.50 and 106.25-107.25; 9 samples + 26.00 / 106.50 / 106.75): the frozen wall offset ramps about 48 m per metre, so the along-ray error is ill-conditioned. Hits are 1.4-6.6 m early along the ray, about 3-14 cm perpendicular to the wall. Misses at 25.75, 26.00, 106.50, 106.75. Next: measure flare samples perpendicular to the frozen barrier, or refine the flare walls; then decide.
2. Main 199.50 side -1: mesh wall 0.215 m before the moat entry (zone 2 boundary); main 1090.75 side -1: frozen fence at 10.38 m on the deck edge, mesh miss; main 167.75 side -1: a mesh wall at 13.54 m inside the drawbridge corridor (the frozen kart reaches the moat at 42.75). Not traced further.

## Round 13 (2026-11-24 07:55; no Godot: story 012 benchmarks; code reading + diag12.txt / unlisted7.txt only)

### Singles (diagnosis from code and traces; nothing applied)
- **Main 167.75 side -1** (mesh wall at 13.539 m, leaf 0.055 m = a REFINED road-wall piece, so not a fence; fences are unrefined 0.25 m pieces). diag12: the ray runs nearly along the drawbridge (lateral -2.5 to -3.0) through its narrow notch (wall offset 5.15 / 4.92 / 3.48 / 5.95 at 10 / 12 / 14 / 16 m), only about 0.5 m inside its -1 wall. `_frozen_stop` marches the clamp in fixed 0.25 m steps (`s += WALL_MARCH`), so a notch tip narrower than a step (where |lateral| > wall_offset for under 0.25 m) is stepped over. The mesh wall is the drawbridge's own -1 notch wall (`_bake_walls` -> `_wall_refine` follows `_barrier` to 5 mm). Verdict: **TOOL ARTEFACT (likely)**. Verify with a 1 cm march at s 13.3-13.8. Fix: diff T2 (adaptive march step).
- **Main 199.50 side -1** (mesh wall at 19.035 m, 0.215 m before the moat entry at 19.25; leaf 0.213 m = an unrefined 0.25 m-class piece, i.e. a fence piece from `_bake_fence`). diag12: the kart is in zone 2 from 7.5 m to about 19.2 m (in opening, off deck), then off every zone over the hazard. In zone 2, zone_escape pushes the kart off zone 2's fence edges, so the fence at the zone-2 boundary holds it before the moat. `_fence_crossing` filters edges by |zone_height_at(zi, x) - yc| <= sep / 2, an approximation that zone_escape does not make (it uses the edges of the zone the kart is in); a moat-bank zone sloping down can fail that filter. Verdict: **TOOL ARTEFACT (likely)**. Fix: diff T1 (accept a fence crossing when the kart is inside that fence's zone just before it; no height filter).
- **Main 1090.75 side -1** (truth 10.382 = a frozen fence crossing just past the deck edge; the mesh has no wall within 11.4 m). Frozen fence edges (`TrackModel._fence_edges`) are whole polygon edges whose MIDDLE lies more than reach + surface_edge_tolerance (0.4 m) from main, so an edge can run to within centimetres of the deck at its end. `_bake_fence` cuts the edge into 0.25 m pieces and drops a whole piece when its middle is on a deck (`deck_excess(mid) <= 0`). A piece straddling the deck edge is dropped, and so is its off-deck part. But diag12 at 1090.5 shows the kart there is in NO zone at its support (-0.05), so zone_escape takes the off-zone branch (moved 0.27 m onto the nearest zone edge), not the fence branch: the truth's fence rule may not apply either. Verdict: **UNDECIDED, bake bug or tool**. Verify the dropped piece (fence pieces dropped within 0.5 m of (-45.8, -10.4)) when the machine is free. Diff T1 likely changes the truth here too; diff B1 fixes the bake if the piece is the cause.

### Flare samples (main +1, opening ends; owner decision: the gate metric is NOT changed)
Grazing angle = atan(1 / slope), slope = the frozen stop's change per metre along the road (case analysis: jump within 1 cm x 100). Perpendicular gap is about |along-ray miss| x sin(angle), assuming the mesh flare wall runs parallel to the frozen one.

| Sample | Truth (m) | Mesh stop (m) | Along-ray miss (m) | Slope (m/m) | Grazing angle | Est. perpendicular gap (m) |
|---|---|---|---|---|---|---|
| main 25.25 +1 | 12.914 | 11.238 | -1.676 | 52.3 | 1.10 deg | 0.032 |
| main 25.50 +1 | 25.958 | 20.500 | -5.458 | 52.4 | 1.09 deg | 0.104 |
| main 25.75 +1 | 37.151 | none within 38.15 | >= +1.0 | 45.8 | 1.25 deg | >= 0.022 |
| main 26.00 +1 | 40.250 | none within 41.25 | >= +1.0 | smooth (jump 0) | n/a | n/a (see note) |
| main 26.50 +1 | 30.155 | 28.383 | -1.772 | 20.2 | 2.84 deg | 0.088 |
| main 106.25 +1 | 27.945 | 25.352 | -2.594 | 18.6 | 3.08 deg | 0.139 |
| main 106.50 +1 | 40.250 | none within 41.25 | >= +1.0 | smooth | n/a | n/a (see note) |
| main 106.75 +1 | 40.250 | none within 41.25 | >= +1.0 | smooth | n/a | n/a (see note) |
| main 107.00 +1 | 36.015 | 34.594 | -1.421 | 48.0 | 1.19 deg | 0.030 |
| main 107.25 +1 | 22.772 | 16.194 | -6.578 | 72.2 | 0.79 deg | 0.091 |

Note (26.00, 106.50, 106.75): truth 40.250 is on the 0.25 m march grid. diag12 (main 106.5 / 25.0): the frozen kart is not stopped until about 40 m out, where the hinted query leaves the opening's segments and the clamp (wall offset 9.2) snaps it back about 30 m in one tick. The bisection uses the previous hint, which never clamps, so it cannot localise the stop. That is a hint-switch snap (frozen teleport), not a wall. The mesh has no wall there either, so these 3 would pass if a snap counted as "no frozen stop". Owner/lead decision, as the perpendicular metric is.
Owner choices: (a) keep the along-ray gate (10 failures stay); (b) measure flare samples perpendicular to the frozen barrier: of the 6 hits, 2 would pass at 0.05 m (25.25 0.032, 107.00 0.030) and 4 would not (25.50 0.104, 26.50 0.088, 106.25 0.139, 107.25 0.091); the miss at 25.75 is unknown (gap >= 0.022); (c) treat a hint-switch snap as no stop (26.00, 106.50, 106.75 pass).

### Open-edge band, main 97-104 (hypothesis from code only)
The worst entries (+0.06 to +0.13 m, lateral 8.85-8.99, just inside reach) hit triangles of 9.2 m and 42.3 m: zone ground triangles (tourney_turf), not deck leaves (<= 2.5 m). `_bake_zone_ground` emits the frozen zone triangulation unclipped, so where the zone polygon overlaps the deck strip at the open edge, its large planar triangles sit 6-13 cm ABOVE the deck, and a cast from above hits the zone first. The frozen query gives the deck there (on_deck, support = deck height). Verdict: **BAKE BUG (likely)**. Fix B2: clip zone ground triangles by the decks at the level (subtract each road's deck strip, or drop zone pieces where a deck holds the point). Not gated (band row); it also explains the 0.133 step residue at zone tourney_turf#4588 (the deck-to-zone step at the edge).
- [x] Machine free 08:00. Checks `diag13.gd` 08:03 (frozen model plus the bake's helpers on the JSON paths, no bake):
  - (a) main 167.75 -1: at 1 cm steps the frozen kart IS clamped at 13.54 m (drawbridge notch tip, lateral 2.951 > wall offset 2.949, about 1 cm wide). The mesh wall at 13.539 is RIGHT; the 0.25 m march stepped over it. TOOL. T2 applied (step = clamp(half the room to the wall offset, 0.005, 0.25)).
  - (b) main 199.50 -1: zone 2 (moat_shallows) has two fence edges on the ray, at 7.339 m (kart on the deck: ignored) and 19.035 m (kart in zone 2, off the deck: zone_escape holds it). `_fence_crossing` returned only the FIRST crossing, so 19.035 was never considered. The mesh fence at 19.035 is RIGHT. TOOL. T1 applied (`_fence_crossings`: all crossings in order; a crossing counts when the kart is in that zone 1 cm before it at its support; no height filter).
  - (c) main 1090.75 -1: the kart is in zone 1 (kennel_yard) just before the fence edge at 10.382 m, so the frozen fence holds it. The bake DROPPED the fence piece because its middle is 3.5 cm onto main's deck (deck_excess -0.035). BAKE BUG, confirmed. B1 applied (`_fence_drop`: a piece straddling a deck edge keeps its off-deck part, found by bisection; stat `fence_pieces_clipped_at_deck`).
- [x] Bake 08:06-08:11 (T1, T2, B1) **exit 0**: Castle 87,461 / Dungeon 83,080, every check 0; fence pieces clipped at a deck edge 2 / 5; hash Castle 8ba73271..., Dungeon cc634a84... Equivalence 08:11-08:15: 199.50 and 1090.75 FIXED. 106.00 no longer fails (its entry is stale and removed). 167.75 still fails, and 3 NEW at main +1 s 100.00 / 100.25 / 101.00 (truth 36-40 m vs a mesh fence at about 14 m).
  - Cause of the new 3: my T1 tested zone membership with the support AT the fence point (just outside the zone polygon there: floor support), so the real tourney_turf fence was rejected. diag13 used the support 1 cm BEFORE the fence, which is right. Fixed.
  - 167.75: the clamp region at the notch tip is narrower than T2's 5 mm minimum step (peak excess 2 mm). MIN_MARCH 0.005 -> 0.0005 (the step is still bounded by half the lateral room).
- [x] gdUnit 08:16-08:19 on a FRESH DLL (`--check` CHECK PASS 08:16, `build_native_check.txt`): **22/22 PASSED, exit 0** (`gdunit_generator_bake_test.txt`).
- [x] FINAL equivalence 08:20-08:22 (`equivalence_report.md`, `equivalence_run.txt`), exit 1: allow-list 4 entries, 4 reproduced, 0 stale. Held rows: height 1 (listed), surface 0, wall 0. **11 unlisted**: the 10 flare samples (owner decision, table above; unchanged) + main 167.75 -1.
  - Main 167.75 -1: diag13 shows the frozen kart IS clamped at 13.54 m, where the mesh wall is (13.539). The tool's march still steps over the 1 cm clamp region: the room bound assumes the wall offset changes slowly along the ray, but at the notch it drops about 1.4 m over 2 m. TOOL artefact, confirmed; not fixed. Proposed: bound the step by room / (1 + |d wall_offset / ds|) using the previous step, or re-march at 1 cm within 1 m of a mesh hit the truth contradicts.
  - Bake evidence: `bake_run.txt` 08:06-08:11 exit 0 (one run with B1; a second run for the hash was not repeated in this round; the fixtures' determinism test passes).

### Round 13 remaining items
1. Flares (10): owner decision, options (a) / (b) / (c) above.
2. Main 167.75 -1: tool march fix (above).
3. B2 zone ground over the deck (open-edge band 97-104): diagnosis only, not applied.

## Round 14 (2026-11-24 08:24; last short task, report by 08:50)
- [x] Tool: `_clamp_near`: when the mesh stops before the frozen truth (frozen-stop rows), the clamp is re-checked at 1 cm steps (RECHECK_STEP) within 1 m (RECHECK_SPAN) of the mesh hit; a clamp found there becomes the truth (main 167.75: the 1 cm clamp at the drawbridge notch tip).
- [x] Equivalence 08:24-08:26 (`equivalence_report.md`, `equivalence_run.txt`), exit 1: main 167.75 FIXED (the junction row is now 0 of 1,181, max 0.0172). Allow-list 4 entries, 4 reproduced, 0 stale. Held rows: height 1 (listed), surface 0, wall 0. **10 unlisted = exactly the 10 flare samples** (main +1 at 25.25, 25.50, 25.75, 26.00, 26.50, 106.25, 106.50, 106.75, 107.00, 107.25): owner decision.
- [x] Bake, second run with B1, 08:27-08:30 (`bake_run.txt`) **exit 0**: MESH HASH Castle 8ba73271... and Dungeon cc634a84..., IDENTICAL to the 08:06 run (B1 is deterministic). 87,461 / 83,080 triangles, every check 0.

## Round 15 (2026-11-24 10:25; owner decision: option (c) + flare refinement; along-ray gate (a) everywhere else)
- [x] Diagnostic `diag15.gd`: at the flares the bake's adaptive `_barrier` steps over thin positive-excess slivers (the nearest segment's wall offset jumps 9 <-> 69 m): seg 20 f 1.0 adaptive 69.008 vs fixed 0.1 m march 35.42; 0.1 vs 0.01 m marches also pick different slivers by 2 cm. The mitred cross-sections cannot follow this boundary.
- [x] Code. Tool: named rule "hint-switch snap" (SNAP_JUMP 5 m: a first clamp that exists only under the new hint and would move the kart more than 5 m is a frozen teleport: no stop, no wall before it); snap counts in the report; `--plant=snap-wall` planted negative (a wall 15 m out on the ray of snap sample main 106.50 +1 must fail). Bake: flare segments (`_is_flare`: wall offset changes by more than FLARE_DW 1 m across the segment or a neighbour) get walls from segment-normal rays every FLARE_STEP 0.01 m (`_flare_point`: first positive frozen excess, FLARE_MARCH 0.01 m + bisection), with joint chords to the neighbours. Parse clean.
- [x] Bake 10:30-10:40 **exit 0**: Castle 91,763 (walls 31,666), Dungeon 103,102 (walls 43,556; under 120k), every check 0. Flare wall points 5,280 / 10,532 (open-edge reach transitions count as flares at FLARE_DW 1 m too). Bake time 294 s / 348 s (was 155 / 171).
- [x] Equivalence 10:40-10:46 exit 1: held rows clean (height 1 listed, surface 0, wall 0); junction 0 of 1,181; flare failures 10 -> 3 (25.50, 25.75, 26.50, 106.25, 106.50, 106.75, 107.00 now pass; the snap rule covers 106.50 / 106.75). **4 unlisted**:
  - main 25.25 +1: truth 12.914, mesh 9.003 (the flare point uses the bake's window-nearest excess, which picks the neighbouring segment's 9.0 m offset at this sample; the frozen hinted query does not: a nearest-segment tie or hint difference, not diagnosed);
  - main 26.00 +1 (snap at 40.25): a mesh flare wall at 39.96, 0.13 m before the snap;
  - main 107.25 +1: 0.070 off (along-ray tolerance 0.05);
  - main 1090.00 -1 (NEW): truth 70.37, mesh 59.78 (a flare wall at the 1090 opening).
  - Plus 1 stale allow-list entry, main 26.25: its case jump now spans the snap sentinel (65.58 vs 14.92 listed, offset unchanged). Left as is (not hand-edited).
- [x] gdUnit 10:57-11:06: 22/22 PASSED, exit 0. Bake (second run) 11:06-11:16 exit 0: MESH HASH reproduced, Castle 37e15788..., Dungeon d922cb4a...
- Not done: the planted `--plant=snap-wall` run, B2 (zone ground clipping). The story is NOT done: the equivalence still exits 1 (4 unlisted + 1 stale).

## Round 16 (2026-11-24 11:18; last round before the owner's stop)
- [x] Root causes (code reading + diag15): TrackModel.Path.nearest has the same tie rule as BakePath.nearest (strict <, -window..window), so the 25.25 mismatch is the HINT: the frozen kart (and the tool's truth) carry the segment hint step to step, which moves the query window; the bake's `_flare_point` kept the window fixed at the sample's segment and found a stale nearest segment (9.0 m). 26.00: the bake put a flare wall where the frozen march snaps (hint switch, >5 m), which the owner's rule says is no wall.
- [x] Code: `_flare_point` marches with the frozen hint chain (`_excess_hinted`) and returns no point on a snap ray (FLARE_SNAP_JUMP 5 m, the tool's SNAP_JUMP rule); no chord to or from a snap ray. `_is_flare` now also requires `_near_opening` (opening flares only, not open-edge reach transitions). Tool: the case analysis uses stop magnitudes (a hazard or snap's negative sentinel no longer counts as a jump). Parse clean.
- [x] Chain 11:19-12:05 (lock held throughout): bake 11:20-11:33 exit 0; equivalence 11:33-11:40; snap-wall planted 11:40-11:47; bake again 11:47-12:02 exit 0; gdUnit 12:02-12:05.
  - **Hashes reproduce**: Castle 5ffebcc0b6f4940e9cb9ba0a7e311faddebe55565dae90396d1cb141d20308cc, Dungeon f7201e7d74091d7b66c135ba0f2f0b5740e7a72e0526f5620e674207a2f13c0b. Castle 91,331 (walls 31,234), Dungeon 98,108 (walls 38,562), I12 PASS, every bake check 0.
  - **Bake time**: Castle 377 / 392 s, Dungeon 452 / 512 s (round 13: 155 / 171 s). The 1 cm hinted flare march costs about 4 min per track.
  - **Planted negative** `equivalence_planted_snap_wall.txt`: a wall 15 m out on the ray of snap sample main 106.50 +1 -> that sample FAILS (true), exit 1. As required.
  - **gdUnit**: 22/22 PASSED, exit 0.
  - **Allow-list**: 4 entries, 4 reproduced, 0 stale (26.25 reproduces with the magnitude fix, no edit).
  - **Rows outside the flares unchanged** from round 13/14: height held 1 (listed, 0.1256, p99 0.0043); surface 0; wall held 0 (max 0.0390, p99 0.0031); junction 0 of 1,181 (max 0.0172); deck-edge band 15 / 0.1330; drawbridge rows as before.
  - **Equivalence exit 1: 10 unlisted, all flares** (main +1 at 25.50, 25.75, 26.00 (snap), 26.50, 106.25, 106.50 (snap), 106.75 (snap), 107.00, 107.25; main -1 at 1090.00). 25.25 is FIXED by the hint chain; the others regressed from round 15 (4 left): the mesh now stops 0.5-11 m EARLY.
- **BLOCKER (diagnosis)**: at an opening's flared end the frozen clamp is not a function of position. It depends on the segment-hint HISTORY, i.e. the step sequence of the march: the hint moves the query window, and the nearest segment, whose wall offset jumps between 9 and 69 m, depends on where the window is. The tool's truth marches with adaptive steps (half the room, 0.5 mm-0.25 m); the bake's flare points march at 1 cm from the smallest window offset; diag15 already showed 0.1 m and 0.01 m fixed marches finding different slivers. The two hinted chains reach different first clamps by 0.5-11 m. The frozen game's own result there depends on the kart's per-tick positions (speed), so no single mesh wall can match "the" frozen stop at these rays. To close, the owner or lead must define the flare reference (for example: the frozen clamp for a kart crossing at a stated speed and the 60 Hz tick, used by both the bake and the tool), or accept these samples as a measured frozen artefact (path-dependent clamp) on the allow-list. Not decided here; tolerance unchanged, nothing allow-listed.
- B2 (zone ground over the deck, main 97-104): skipped this round as instructed; still open.

## Round 17 (2026-11-24 12:14; owner decision: the old game is a reference only; frozen artefacts are not copied)
- [x] Code. Bake: the hinted 1 cm flare search (`_excess_hinted`, FLARE_STEP / FLARE_MARCH / FLARE_SNAP_JUMP) removed. Opening flare segments (`_is_flare`: at an opening, wall offset changes > 1 m across the segment or a neighbour) get `_flare_point` = the frozen wall offset blended along the segment, out along the lerped mitre direction (position only; neighbouring flare segments share end points), FLARE_PIECES 4 pieces per segment; joint chords to the neighbours as before. The runner writes `build/legacy_tracks/<id>_flare_walls.csv` (flare chords, for the parity check). Tool: named rule and row "wall: opening flare zone (mesh differs on purpose)" (`_in_flare_zone`, the bake's rule on the frozen arrays); the report lists each zone sample (frozen stop, mesh stop, reason) and the zone extent; `--plant=flare-edge` (a wall 1 m into the road on the ray of the main +1 sample just before the first zone must fail); the decision paragraph. Allow-list: the 3 flare entries (25.00, 26.25, 26.75) removed (now in the zone); the height entry stays.
- [x] First run 12:15-12:29: bake 93 / 100 s, hash reproduced (b3d168fe / afd8fc35), gdUnit 22/22, equivalence exit 1 on ONE sample (main 25.00 +1, outside the zone: the listed frozen step whose entry I had removed). The zone was too wide: 170 samples (FLARE_DW 1 m flags gentle opening transitions too). The planted flare-edge sample was 25.00, which fails anyway, so it proved nothing.
- [x] Fixes: FLARE_DW 1 -> 5 m (steep opening flares only: about 12 m per segment); the 25.00 entry restored with its round 15-16 measurement; the planted sample is 2 samples before the zone (PLANT_EDGE_BACK).
- [x] FINAL chain 12:30-12:45 (lock held throughout):
  - Bake 12:30-12:33 exit 0 and 12:38-12:42 exit 0: **hashes reproduce**, Castle d5a5c4c40b45c7693e8af0f68b4d395642202a90ed468ed000e311ba0abb860d, Dungeon 67de48c2b6d6d3ade413c338eae04ef6b2a8caa8170a529e57d522c9ed0e21d6. **Bake time** Castle 96.1 / 106.3 s, Dungeon 101.7 / 117.8 s (below the round-13 155 / 171 s). Castle 87,299, Dungeon 82,912 triangles; every bake check 0.
  - **Equivalence 12:33-12:36 EXIT 0**: 0 unlisted, allow-list 2 entries (height main#58161; main 25.00 +1, restored), 2 reproduced, 0 stale. Held: height 1 (listed), surface 0, wall 0 (max 0.0390); opening 0 of 862 (max 0.0029); junction 0 of 1,181 (max 0.0172); no-barrier 1 (listed). Tolerances unchanged.
  - **Opening flare zone** (not gated, the mesh differs on purpose): 50 samples on 4 Castle flare ends, main +1 at 25.25-27.50 and 105.25-108.75, main -1 at 1089.00-1091.25 and 1119.25-1122.75 (rule: the segment or a neighbour at an opening, wall offset changing by more than 5 m across it or a neighbour). It holds the 10 known flare samples, the old listed flare steps 26.25 / 26.75, and their segments' neighbours (which agree to a few mm). Each sample with its frozen and mesh stop is listed in the report.
  - **Planted negatives**: `equivalence_planted_flare_edge.txt`: a wall 1 m into the road on the ray of main 24.75 +1 (outside every zone, and passing in the real run) -> that sample FAILS, exit 1. The snap-wall planted sample (106.50) is now inside the zone; the snap rule's 4 samples are all inside the zone, so the rule no longer affects any gated sample (kept, inert); not re-run.
  - gdUnit 12:42-12:45: **22/22 PASSED**, exit 0.
  - **Parity** (`flare_parity.txt`): no kart centre in any frozen-race trace (golden, full-run-2, harden, regression, repro: up to 35,316 positions each) comes within 1.0 m of a flare-zone wall. Closest 1.182 m (solo bike, Castle, near the main 25 flare; bike radius 0.85 m), then 1.924 m (Castle bots / cart) and 2.446 m (Dungeon bots). No kart touched a flare wall, so the flare walls cannot affect lap-time parity in these traces.
- B2 (zone ground over the deck at main 97-104): still open, not part of this round.

## Round 18 (2026-12-03 13:05-; B2: zone ground over the deck)
- [x] Cause (confirmed): `_bake_zone_ground` emitted the frozen zone triangulation unclipped. Where an off-road zone polygon overlaps a deck at its open edge (Castle main 97-104, tourney_turf, lateral 8.85-8.99 just inside reach 9.0), the zone's large planar triangles (9.2 m and 42.3 m) sat 6-13 cm ABOVE the deck, so a cast from above hit the zone. The frozen query gives a point on a deck that deck's height (`TrackModel._to_query`: support = height when on_deck; `_support_off_deck` and its zone height only off every deck), so the zone must not cover a deck.
- [x] Fix (bake): every deck base cell records its XZ outline (both row ends and the edge fans' frozen edge points; `_record_cell`), the outer side moved inward by STEP_OVERLAP (2 mm), plus EDGE_SKIRT on a walled edge (`_cell_inset`), so the zone ground and the deck overlap by that sliver instead of meeting on a zero-width line. `_bake_zone_ground` subtracts the cells at the zone's level (cell centre-line height within level_separation of the zone height) from each zone triangle (`_zone_subtract`: Geometry2D.clip_polygons; a hole, seen as an area mismatch, is removed by halving the piece through the cell centre, ZONE_HOLE_DEPTH 4; past that it is Clipper rounding on a sliver and the result inside the cell is dropped), triangulates the rest (convex-parts fallback) and lifts it onto the zone triangle's plane. Stats `zone_ground`: Castle 348 zone triangles, 110 clipped, 37.47 m^2 removed, 21 hole splits, 5 rounding slivers, 0 failed; Dungeon 45, 45 clipped, 30.78 m^2, 1 convex fallback, 0 failed.
- [x] First equivalence 13:17-13:20: deck-edge band 15 -> **1** out of tolerance. The one left, `deck drawbridge#850` at (24.39, 113.50), main 171.76 lateral -7.45 (+0.127), is NOT B2 (no zone there). Diagnosis (diag18b/c): the drawbridge deck leaf (0.86 m) has vertices owned drawbridge / main / drawbridge, and 795 of 861 grid points inside it are main's deck (support 0.0): the edge between its two drawbridge vertices crosses main's region (main keeps the point where its excess <= -keep_band 1.5 and it is within reach 7.5; the keep-band line and the reach line meet inside the leaf). The bake's vertex owners agree with the frozen query at every vertex; the leaf simply stopped refining at REFINE_DEPTH 4, so its straight cut chord could not follow the boundary.
- [x] Fix (bake): past REFINE_DEPTH, an edge whose middle belongs to a third road is still split (to REFINE_DEPTH_SMOOTH) when it is at least OWNER_SPLIT_MIN 0.25 m long and that road's height at the middle is more than OWNER_SPLIT_STEP 0.05 m off the edge. Two broader versions were tried and rejected: unbounded deep owner splits (also centroids) left 4 seam probes falling through sub-millimetre slivers (13:39-13:45); length-bounded ones still left 1 (Castle (84.90, 143.65), a 2.5 cm step; 14:07-14:15). Stat `owner_splits_past_refine_depth`: Castle 4, Dungeon 0.
- [x] Equivalence (gate): the deck-edge band row is now GATED at the height tolerance 0.05 m (tolerance unchanged). Final run 14:17-14:21 (`equivalence_run.txt`, `equivalence_report.md`): **exit 0**; band **0 of 906** (max 0.0322, was 15 / 0.1330); held height 1 (listed), surface 0, wall 0 (max 0.0390); opening 0 of 862; junction 0 of 1,181; allow-list 2 of 2 reproduced, 0 stale; 0 unlisted.
- [x] Planted negative `--plant=zone-lift` (`equivalence_planted_zone_lift.txt`): the frozen tourney_turf triangle holding the band point main 101.60, side +1, 0.10 m inside the reach, put back so it sits 0.10 m over the deck there (it needed -0.003 m: that is the original bug) -> **6 band-row failures under it, the plant fails, exit 1**.
- [x] Bake 14:21-14:29, two full runs, exit 0 both, every check PASS (`bake_run.txt`): **hashes reproduce**, Castle 600aa0efd9d9849d7b5c60119e6981df014b6aa7c0c40c471a8a72be55dee9bd, Dungeon 797b0d15193c8e11890fabb4ed845ba093a03f5946e5439fad293b26549503e2. Castle 87,433 / Dungeon 83,053 collision triangles (I12 PASS). Bake time Castle 100.2 / 100.1 s, Dungeon 111.5 / 116.3 s.
- [x] Story file: `## Files` lists the story's code, tool and test files; `## Test Evidence` points at the retained evidence here. Status unchanged.
- [x] Planted negatives re-run on the final code 14:29-14:35: zone-lift exit 1 (6 band failures under the planted triangle); flare-edge exit 1 (main 24.75 +1 fails, outside every zone); no-walls exit 1 (9,233 held-wall misses). The snap-wall plant's sample lies inside the flare zone since round 17 (not re-run).
- [x] gdUnit 14:35-14:37 (port 24690): **22/22 PASSED**, exit 0 (`gdunit_generator_bake_test.txt`).
- B2 closed. Not run: build_native.sh (another agent holds the native slot; the bake and tools are GDScript only).
