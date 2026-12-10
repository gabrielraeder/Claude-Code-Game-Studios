# Proposal: ADR-0005 §5 I18, sector coverage and course-distance metric at import

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-10; story 050 deviation D6 and its "Note for the owner")
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §5 "Validation at import" (heading line 328), the check table (lines 332-350): one new row **I18** after row I17 (line 350). I17 is taken ("Probe and walls (from story 006)"), so the next free id is I18. Optional second change: §3 "Curves" bullet (line 255), see "How world distance is measured". The ADR is not edited by this proposal.
**Affects:** `src/pipeline/track_checks_bake.gd` (new check), `src/pipeline/track_import_limits.gd` and `assets/data/core/track_import_limits.tres` (six new fields, a shared-format change proposed here, not made); `tools/blender/export_track.py` `_resample` (only if the §3 change is accepted); `tools/track_sector_check.gd` (the manual tool this replaces as a gate; it stays as a diagnostic); every track's `bake_key` (§6); story 042 (Castle Circuit) and story 061 (Dungeon Depths), which must pass it or carry a waiver; ADR-0003 §7 (lines 402-414) and ADR-0004 §3 and §4 (lines 198-216, 243, 250), cited, not changed.

## Problem

ADR-0003 §7 keys the contact broadphase on course distance and pairs two karts when their keys differ by at most the window W_bp = 2 × max(`bump_half_length` + `bump_radius`) + `broadphase_margin`. With the shipped data that is 2 × 1.35 (armored_cart 0.5 + 0.85) + 2.0 (`kart_physics.tres`) = **4.7 m** (`KartContactSolver::configure`; ADR-0003 §7 step 3, line 412, still prints "(2.0 m)", a drift noted here, not edited). The window is in metres and the key is in units of `s`, so the broadphase is only correct when `s` advances about one unit per world metre where karts drive.

ADR-0004 gives that only under two conditions it does not check:

- **Coverage.** §3 (line 216) says gates "must cover every legal path", but no check bounds how far a drivable sample may lie outside every sector. A kart more than `lost_distance` (4.0 m, `course_tuning.tres`) outside is `off_course` and its `s` and `distance` are held (§4 step 3, line 243).
- **Metric.** `s` is `lerp(s_a, s_b, t)` across a sector (§4 step 4). When two gates are far apart and not close to parallel, t is far from proportional to world distance, and `s` stretches or compresses.

Measured in story 050 (`production/qa/evidence/core-rebuild-story-050/`, README D5 and D6):

- **Old test track, 4 gates, lap 682.26 m** (`test-track-gates/sector-check-before.txt`). Course distance per world metre along the centre line ran 0.47..2.58 in sector 0>1, and the totals line reads FAIL, metric [-59.95, 109.28]. The extremes are where the full search switches sectors between two samples 0.5 m apart, so they are jumps, not stretch. Outside distance reached 67.6 m on the centre line and 77.5 m on the left edge, 3562 samples were over `lost_distance`, and grid slots 2-11 lay 0.58-20.58 m outside their baked sector.
- **Missed contacts between two on-course karts** (`diag-contact-miss-after-d5.txt`, after D5 unkeyed the off-course karts). At tick 290 the broadphase found 5 hits and brute force found 6. The only keyed pair close enough to touch is slots 3 and 5: both at x 1.5, 2.69 m apart along z (the maximum reach is 2.7 m), keys -14.216 and -20.592. That is a key difference of 6.38 for 2.69 m, about **2.4 units of `s` per metre**, over the 4.7 m window.
- **Densified to 37 gates** (commit f81e54ae, `sector-check-after.txt`): metric **0.9087..1.0671** along the authored centre line, **0 m** outside on the centre line and both edges (half width 7 m), every grid pose 0 m outside. The brute-force cross-check in `race_tick_order_test.gd` then passes.
- **Measured along the baked route instead** (`sector-check-after-route.txt`), the same track reads metric 0.9395..**1.2583**, with the maximum at (0.17, 74.73), the authored corner at (0, 0, 75). The route's 1 m samples cut each sharp corner with a chord shorter than the path the sectors follow, so the ratio is inflated there by the measuring line, not by the sectors.
- **Nothing catches this today.** No I-check or ADR-0004 §13 bake line bounds coverage or metric. `tools/track_sector_check.gd` is a manual debug tool. `tools/track_check_mesh.gd` cannot run on a Blender-only track because it needs a legacy JSON (`test-track-gates/track_check_mesh.txt`). Castle Circuit (story 042) replaces the test track as the race track and must be held to the same bound.

## Current text (ADR-0005 §5, quoted)

Line 330:

> Thresholds live in `TrackImportLimits` (`assets/data/core/track_import_limits.tres`), shared with track_check. The ±2 km bound is ADR-0001's constant, not a tunable. ...

Lines 348-350 (I15 and I16 abridged):

> | I15 | Course | `CourseBuilder.build` (ADR-0004 §14) returns any FAIL or NOT_ASSESSED line: the ADR-0004 §13 bake checks (sector rule, key coverage, respawn and grid invariants, areas, routes inside the road). **Runs at every import**; ... Needs I11's `CollisionQuery`; NOT_ASSESSED when I5 or I11 failed | ADR-0004's WARN lines |
> | I16 Climbable | Kart step-up limit (ADR-0003): ... | FAIL names the route, sample and height |
> | I17 Probe and walls (from story 006) | The probe check runs `CollisionBootCheck.checked_query` / `load_error`: ... | FAIL names the id or the probe result |

Line 255 (§3, for the optional second change):

> - **Curves:** a Blender curve object in `Course` (...) is expanded by the exporter into in-memory `route_point` empties at `curve_expand_spacing_m` (...). The `.blend` is never changed (it never saves).

## Proposed text (ready to paste)

New row after I17:

> | I18 Sector coverage and metric (amended v-next, owner decision YYYY-MM-DD, story 050 D6) | Runs after I15, on the `CourseData` it built and the parsed `CourseAuthoring`; NOT_ASSESSED when I15 did not PASS. The contact broadphase (ADR-0003 §7) and progress (ADR-0004 §4) need sectors that cover the road and an `s` that advances about one unit per world metre. **Samples:** along the `main` route and every `branch` route (the legal lap paths, ADR-0004 §3), on the route line and on both road edges (the line offset by the baked `half_left` / `half_right`), every `sector_sample_step_m`, lifted `sector_sample_lift_m` above the route (a kart body, inside the gate boxes). Each sample takes the full-search sector (`CourseRuntime.sector_of`) and that sector's outside distance (ADR-0004 §3). **Metric:** along the `main` route line only, the ratio of the change in `s` (lap-wrapped) to the world distance between consecutive samples. World distance is measured **along the authored line with its corners kept** (the `CourseAuthoring` `main` polyline, §3 Curves), not along the baked `CourseRoute` samples, whose 1 m chords cut sharp corners and inflate the ratio there. Branch routes are exempt from the metric because a branch carries `s_main` and is longer or shorter than main by design | (a) a sample lies outside every sector, or more than `sector_outside_max_m` outside its sector; (b) a `main` ratio lies outside [`sector_metric_min`, `sector_metric_max`]; (c) a grid pose lies more than `sector_outside_max_m` outside its baked sector (`grid_sector_gate` / `grid_sector_link`). Each FAIL names the route, the line (centre / left / right), the sample's Blender position, its sector and the value; the PASS line prints the measured metric range and outside maximum | A ratio along either road edge of `main` over `sector_edge_metric_warn` (the inside of a tight turn: the inner edge is shorter than the centre line, so `s` runs faster there) |

New `TrackImportLimits` fields (a shared-format change, proposed here, not made; each `@export` with this `##` doc comment):

| Field | Value | Doc comment |
|---|---|---|
| `sector_sample_step_m` | 0.5 | I18: spacing (m) of the samples along each route line and road edge. |
| `sector_sample_lift_m` | 0.5 | I18: height (m) of a sample above the route, a kart body inside the gate box (gates stand on the road, ADR-0004 §3). |
| `sector_outside_max_m` | 0.5 | I18: largest outside distance (m) of a road sample or grid pose. Float and gate-edge slack only: it leaves `lost_distance` (4.0 m) minus this minus the 1 m width quantisation (ADR-0004 §6), about 2.5 m, for a kart beyond the sampled edge before it goes off course. |
| `sector_metric_min` | 0.9 | I18: least course distance per world metre along `main`. A ratio below 1 never causes a missed contact (it only adds candidates), but it lags `distance`, which drives ranking and `wrong_way_distance`. |
| `sector_metric_max` | 1.1 | I18: greatest course distance per world metre along `main`. Must satisfy `sector_metric_max` × 2 × max reach ≤ the contact window (ADR-0003 §7): 1.1 × 2.7 = 2.97 ≤ 4.7 m. |
| `sector_edge_metric_warn` | 1.7 | I18 WARN: greatest ratio along a road edge. The window allows at most 4.7 / 2.7 = 1.74 between two karts at full reach; above that, two touching karts on the inside of a turn can be missed. |

**How the band relates to the window.** Two karts can touch only when their centres are at most 2 × max reach = 2.7 m apart, so their key difference is at most ρ × 2.7, where ρ is the local course distance per metre. The broadphase misses nothing while ρ × 2.7 ≤ 4.7, that is ρ ≤ 1.74. At the band's top, 1.1, the key difference is at most 2.97 m. That leaves 1.73 m for what the centre-line band does not see:

- the inside edge of a turn, where ρ is the centre value times R / (R − offset), reported by the edge WARN;
- a kart that cuts a sharp corner on a chord, whose key excess is at most one sample spacing times (1 − chord / path): about 0.29 m at a sharp 90° corner and up to 1 m at a sharp hairpin.

The lower bound plays no part in contact. It protects progress: ADR-0004 §4 step 5 clamps each tick's change in `distance` to `progress_rate_cap` × moved + slack (1.95 × moved + 0.03 m). The old test track's sector 0>1, at 2.58, was over that cap, so `distance` lagged raw `s` there too.

**How world distance is measured (the optional §3 change).** The exporter resamples every route curve uniformly at `curve_expand_spacing_m` (1.0 m, `export_track.py` `_resample`), so a sharp corner already reaches `CourseAuthoring` as a chord unless a sample happens to land on the vertex. To measure along the authored corners, the §3 Curves bullet gains:

> ... expanded by the exporter into in-memory `route_point` empties at `curve_expand_spacing_m`, **with a point on every vertex of a `POLY` spline (a sharp corner), the spacing applied between vertices** (amended v-next, owner decision YYYY-MM-DD, story 050: I18 measures world distance along the authored corners). ...

Smooth Bezier and NURBS routes are not affected. Their 1 m chords differ from the arc by about c² / (24 R²): 0.2 % at R = 5 m.

**Not added to track_check P4** (line 388). The package keeps the baked route, not the authored polyline, so I18 is import-only, as I16 is. `bake_key` (§6) already ties a package to the import that ran it.

## Consequences

- **Schema / `bake_key`:** `TrackImportLimits` is hashed into `bake_key` as a whole instance (§6; the `adr-0005-s6-bake-key-vehiclestats.md` proposal leaves that unchanged and only adds the vehicle files). So the six new fields change every track's `bake_key` once, and `tools/track_build.sh` re-imports `test_track`. Castle has no package yet. No `BAKER_VERSION` or `BUILDER_VERSION` bump is needed: I18 refuses or passes a file but writes nothing into the package. If the §3 change is accepted, `test_track.glb` must be re-exported (its `main` is a closed POLY curve, `tools/blender/make_test_track.py`). The baked route then gains exact corner points, and the package changes through the `.glb` hash.
- **Golden hash:** unaffected. This is an import-time check, and `tools/regression.sh` has no course.
- **Legacy tracks: not measured.** Castle's `.glb` exists but is not imported (story 042 AC2 is blocked on the I9, I16 and first-corner proposals). Dungeon is not bootstrapped (story 061). Both must be measured before this rule is accepted for them: with `tools/track_sector_check.gd` once a package exists, or with a replica on the story-034 generator bake, as story 042 did for I9 and I16. Their gates come from the frozen spline (Castle has gate 7 at s 35.0 m, so gates are a few metres apart), so a near-metric centre line is likely. That is not verified, and the edge WARN on their hairpins is unknown.
  - **Waivers** use the shared schema of `adr-0004-per-track-first-corner.md` (`legacy_track_waivers.tres`, legacy ids only). Proposed allow-list rows:
    - `sector_outside_max_m`: raise only, `measured` rounded up to 0.1 m;
    - `sector_metric_max`: raise only, rounded up to 0.01, and **never above 1.74** (the window bound). A track over that needs ADR-0004's `self_crossing` flag (line 91, all pairs) instead of a waiver;
    - `sector_metric_min`: lower only, rounded down to 0.01, and above 0 (`s` must never run backward).
  - A Blender-authored track gets no waiver. It adds gates (the auto-gate generator of ADR-0004 §14 is the authoring tool for that).
- **Cost:** import only, zero at run time. The test track gives about 4 100 samples (centre 1 366, left 1 469, right 1 263 in the after run). Each is one full sector search over 37 gates in the native `CourseRuntime`, about 150 000 sector evaluations. Not timed; expected well under one second. A Castle with branches scales with total route length.
- **Code and tests (the pipeline story that takes it):**
  - `check_i18_sector_metric` in `track_checks_bake.gd`, with limits from the new fields and no literals. The core of `tools/track_sector_check.gd` can move into it; the tool then calls the check.
  - Unit tests on fixture courses:
    - a 4-gate stretched sector FAILs (b);
    - the densified course PASSes;
    - a road edge outside every sector FAILs (a);
    - a grid pose outside its sector FAILs (c);
    - a sharp 90° POLY corner measured along the authored line PASSes where the chord would read over 1.1;
    - a branch longer than main does not FAIL the metric.
  - One data test: `sector_metric_max` and `sector_edge_metric_warn` times 2 × max reach of the shipped vehicles stay ≤ W_bp from `kart_physics.tres`, so retuning bump sizes or the margin cannot silently break the bound.
  - Each test is proven by a named mutant.

## Alternatives considered

1. **Leave it a manual tool.** Costs nothing now. But the failure is silent (missed contacts and lagging `distance`, no error) and was found only by story 050's brute-force cross-check on one track. Castle and every authored track would rely on someone remembering to run the tool. Rejected.
2. **WARN instead of FAIL.** Keeps imports flowing, but §5 refuses a file only on FAIL, and a WARN on the old test track would have shipped 2.4 m of key per metre. Kept only for the edge ratio, where tight hairpins are a design choice and the window has slack.
3. **Scale the broadphase window by the local ratio** (an ADR-0003 §7 change: each kart carries its sector's ds/dworld, and the window per pair is W_bp × max(ρ_i, ρ_j)). This tolerates any metric, but:
   - it does nothing for coverage (off-course karts are D5's NaN case);
   - it widens the candidate set exactly where sectors are worst;
   - it moves the per-tick key computation;
   - it does not fix `distance` lag for ranking.

   It is the right fallback if a legacy track's inner edges WARN badly. Not now.
4. **Measure along the baked route.** No exporter change, but the good 37-gate track reads 1.2583 and FAILs. The band would have to widen to about 1.3, which hides a real stretch of the same size. Rejected.
5. **Restore corners heuristically on the authored or baked line** (the tool's `_restore_corners`). Works on the polyline test track, but on a smooth curve sampled every 1 m, every segment is under `CHAMFER_MAX_M` (1.5 m) and turns by more than `COLLINEAR_DEG` (0.5°) wherever R < 115 m. So it would fold real curves into false corners. Rejected for a gate.
6. **Make it an ADR-0004 §13 bake line** (`I15.sector_metric`, limits in `CourseBuildSettings`). Course Data owns sectors, and the builder already holds both the authoring polyline and the sectors, so this is a defensible owner. But it also runs on the story-034 generator-course oracle (`tools/legacy_test_bake.gd`), bumps `BUILDER_VERSION` and needs waivers in `course_equivalence.json` too. The pipeline placement has the smaller blast radius. This is an owner choice.

## Owner choices

1. **I18 as written, with the §3 POLY-vertex change, FAIL on coverage, the centre band and the grid, WARN on edges (Recommended).** Measure Castle and Dungeon before story 042 AC2 closes, and add waiver rows only if they need them.
2. **The same rule as an ADR-0004 §13 builder line** (alternative 6) instead of an ADR-0005 I-check.
3. **I18 without the §3 change:** measure along the `CourseAuthoring` line as exported, and accept that a POLY track's sharp corners read high (widen `sector_metric_max` to 1.3, which the window still allows: 1.3 × 2.7 = 3.51 ≤ 4.7).
4. **Reject:** keep `tools/track_sector_check.gd` manual, and add it to story 042's and every track story's checklist.
