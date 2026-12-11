# Story 069 D12: I18 (a) edge samples count only on road ground

Coordinator decision D12 (Claude, under owner delegation; for owner review). Run 2026-12-11 by successor 10.

## 1. Measurement (before the change)

Tool: `i18_cast.gd.txt` (copy of the gitignored build/diag069/i18_cast.gd). For every I18 (a) FAIL sample at the
shared sector_outside_max_m 0.5 m (no legacy waiver), it casts ground straight down at the unlifted sample the
way I16 casts (from ground_cast_up_m above, ground_cast_up_m + ground_cast_down_m long, BAKE_T, static only)
and records the landing: road = a surface whose SurfaceType is neutral (the builder's road-ground rule that
ends half_left / half_right), other = non-neutral ground, nothing = no static ground.

| Track | (a) FAIL samples | road | other ground | nothing | Output |
|---|---|---|---|---|---|
| test_track | 110 (all main right edge) | 0 | 0 | 110 | cast_run1.txt (110 FAILSAMPLE lines with positions) |
| castle_circuit | 599 | 599 (same surface id as the baked route sample: all) | 0 | 0 | cast_castle.txt |
| dungeon_depths | 358 | 358 (same surface id: all) | 0 | 0 | cast_run1.txt |

Every failing test_track sample lands on nothing, so D12 step 2 applies. (Castle in cast_run1.txt had no
course: the first run did not apply its legacy waivers to the build; cast_castle.txt is the re-run with them.)
The 110 samples' outside distances run 0.549..8.293 m (cast_run1.txt); the importer log printed a subset.

## 2. Change

src/pipeline/track_checks_bake.gd check_i18_sector_metric gains an optional `query`; the baker passes the
import's CollisionQuery. An edge sample counts for (a) only where that cast lands on neutral ground (or a
mover); off-road edge samples are counted and printed in the PASS line and appended to the first FAIL line
("[I18 total: N edge samples off the road not tested for (a)]"). Centre samples, the metric and the edge
ratio WARN are unchanged. Without a query, SurfaceSet or CourseBuildSettings every edge sample is tested
(the PASS line says "edge road test off").

## 3. Verification (run_a.sh.txt, status a_status.txt)

- parse: a_parse.txt (exit 0, 4 files ok)
- tests/unit/pipeline/import_check_i18_test.gd 12/12 (a_i18.txt): new
  test_inner_corner_edge_samples_off_the_road_are_not_tested (fails without the road test: asserted in-test and
  by mutant 1) and test_edge_sample_on_the_road_outside_its_sector_still_fails
- mutants (mut.py.txt; each run exit 100, file restored byte for byte):
  1 never exclude (the old behaviour) -> kills test_inner_corner...; 2 exclude every edge sample -> kills
  test_edge_sample_on_the_road...; 3 every surface counts as road -> kills test_inner_corner...
- tests/unit/pipeline 195/195 (a_unit_pipeline.txt)
- tools/track_build.sh test_track --skip-export: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 62 warn
  (a_tt.txt); make_test_track.py and test_track.glb unchanged (no gate change)
- re-measure under the new rule (a_cast.txt, D12NEW lines):

| Track | off-road edge samples | outside max (m) | legacy waiver row | verdict as the bake |
|---|---|---|---|---|
| test_track | 146 | 0.0000 | none | PASS (WARN 62) |
| castle_circuit | 52 | 10.4785 (unchanged) | 10.5 | PASS (WARN 159) |
| dungeon_depths | 74 | 5.0510 (unchanged) | 5.1 | PASS (WARN 117) |

No waiver row needs to change; they stay as upper bounds.
