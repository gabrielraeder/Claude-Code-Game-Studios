# Story 069 evidence: accepted import rules

Purpose: this folder proves story 069 (pipeline import rules: legacy waivers, I9 mesh waiver, I16 five casts and slope
clause, I18 sector coverage, lane separation, Castle through the pipeline). This README is the index.
Story: `production/epics/core-rebuild/story-069-pipeline-accepted-import-rules.md`. Run history: successors 1-11 and 12a/12b.

## Per acceptance criterion

| AC | What proves it | Evidence path | Commit |
|---|---|---|---|
| AC1 Waiver file and schema | `tests/unit/pipeline/legacy_track_waivers_test.gd` (refusals per entry, bake_key text, CRLF/LF, oracle data test) | `gates/unit.txt` (1629/1629) | 5d8f5144, 46ce4b19, 3fe9100a, 3f690442 (I18 rows) |
| AC2 First-corner waiver | `legacy_track_waivers_test.gd` `test_unlisted_track_with_a_30_m_first_corner_fails_first_corner_at_60_m`, `test_oracle_legacy_waivers_equal_the_shipped_first_corner_rows`; Castle first-corner PASS line in `castle_import_rules_test.gd` | `gates/unit.txt`, `ac9_castle_rules/` | 5d8f5144, 65053417, 15135d05 |
| AC3 I9 mesh-scoped waiver | `tests/unit/pipeline/import_checks_i9_i16_test.gd`; `tests/unit/pipeline/legacy_blend_source_test.gd` (split, compare accepts exactly the listed moved faces) | `castle_run/` (blend source wide_wall_tris=1502), `castle_run_d11/` (drop face added: 1503), `review_fixes/i9_wide_set.txt` (wide mesh = unwaived 30 m FAIL set, 1503); test `tests/integration/pipeline/castle_i9_wide_mesh_test.gd` | 5d8f5144, 58c458c4, 14a1dd1d, dbbd9961 |
| AC4 I16 five casts | `import_checks_i9_i16_test.gd` (story 069 section) | `gates/unit.txt` | 5d8f5144 |
| AC5 Slope limit | `import_checks_i9_i16_test.gd`; `tests/integration/course/mesh_track_check_test.gd` (mesh.slope on the shipped limit, height test) | `gates/unit.txt`, `gates/course.txt`, `d10_b3_mesh_slope_height/` | 5d8f5144, 65053417, 37d6d308, 41946154, 5a30d077 |
| AC6 I18 | `tests/unit/pipeline/import_check_i18_test.gd` (stadium, stretched, edge, grid, hairpin, square corner, corner window: square, nonagon, coverage, measurement; fork, road-edge, bound data test); `tests/integration/course/course_sector_coverage_test.gd` | `d9/`, `d12/`, `d13/`, `ac6_corner/`, `gates/unit.txt`, `gates/course.txt` | c26fb57c, 7e0da896, 0d420d35, 3f690442, 631a5005, ba18e19c, d621ef25 |
| AC7 POLY corners | `tests/integration/pipeline/exporter_round_trip_test.gd` (per-segment rule); `pipeline_pins_test.gd`; test_track re-exported, track_build PASS | `gates/pipeline.txt` | 615da59d |
| AC8 Lane key separation | `tests/unit/course/course_builder_lane_key_test.gd` (margin fixture, built fork_lanes WARN, fixture lane tables); real-track lane tables in `castle_import_rules_test.gd` | `ac10_ac8/`, `gates/unit.txt` | dc55cef3, 66766412 |
| AC9 Castle through the pipeline | `tests/integration/pipeline/castle_import_rules_test.gd` (stamped run of record); `castle_bootstrap_test.gd` AC2 PASS form; `tests/integration/race/castle_circuit_laps_test.gd` 3/3 | `ac9_castle_rules/`, `castle_run_d11/`, `ac9_d12/`, `../core-rebuild-story-042/run_of_record/`, `d10_b1_castle_laps/` | 58c458c4, 14a1dd1d, 15e35c02, e196f9d7, dbbd9961, 631a5005, 15135d05 |
| AC10 Legacy measurements | Castle and Dungeon I18 and lane figures; story-035 mesh track_check re-run; tripwires in `mesh_track_check_test.gd` | `ac10_i18/`, `ac10_ac8/`, `../core-rebuild-story-035/tool/` | 0ede6b83, 4c58587e, 66766412 |

Earlier runs kept for history: `castle_run/` (AC3 split, import FAIL 606 before D9), `castle_run_d9/`, `d10_b3_castle_face/`
(D10 first run, import FAIL I9), `fresh_clone_s7/` (FAIL: test_track before D12), `core_greps_after_guard.txt` (3fe9100a).
`i18/` is empty.

## Decisions

All decisions below were made by the coordinator: Claude, under owner delegation; for owner review.

- **D6 (story 034, as it touches 069).** What: 069's `lane_key_separation` (2.0 m) FAILed story 034's stadium fixture and
  Dungeon. The check and margin stayed; 034 moved its fixture key gate to the branch apex and its oracle relaxes the line.
  Dungeon still FAILs and goes to story 061. Why: the fixture is test data; Dungeon is 061's. Commit 485e6a91 (story 034).
- **D9.** What: I18 measures main samples in main's lane at a fork; `sector_outside_max_m` legacy rows (Castle 10.5 m,
  Dungeon 5.1 m); the I16 slope face (ground 29801, main 759) goes to the wall layer in the blend source. Why: Castle and
  Dungeon needed the rows (measured), and fork metric FAILs were a check defect, not a track defect.
  Commits 6ac48f6a (ADR), 3f690442, 37d6d308, 14a1dd1d.
- **D10.** What: ADR-0003 s5 states I16's height test; mesh.slope gets the same height test (a steep riser no taller than
  `max_step_up` is a kerb); the blend source moves the mesh.slope FAIL face; a Castle autopilot laps test. Why: the mesh
  check and I16 disagreed on short risers, and D9 needed a laps proof on Castle. Commits 41946154, 5a30d077, 15e35c02, e196f9d7.
- **D11(a).** What: the 9.62 m drop face (ground 30899, main 767) goes to `walls_standard_wide`, the mesh the I9 waiver
  names (nearest front sample 69.515 m, under the measured 70.511 m). Why: in `walls_standard_slope` it faced away from
  every route and FAILed I9. Commit dbbd9961.
- **D12.** What: I18 (a) tests a road-edge sample only where it lands on road ground. Why: test_track's 110 inner-corner
  FAILs landed on no ground; no gate layout fixed them. Commits 631a5005, e5621d9e (ADR-0005).
- **D13.** What: `tools/track_sector_check.gd` runs I18 with the import's inputs (query, SurfaceSet, settings, waivers)
  and takes `--limits`; coverage test rewritten (3 cases). Why: the test was stale since 7e0da896 and the tool's verdict
  must match the import's. Commit ba18e19c.

## Key numbers

- Castle import (run of record, `../core-rebuild-story-042/run_of_record/`): TRACK_IMPORT RESULT PASS, 0 fail, 0 not assessed, 2503 warn.
- test_track import: PASS, 0 fail, 62 warn (`d12/a_tt.txt`).
- Castle wall inventory (story-042 `run_of_record/audit.txt`): walls_standard 25014, walls_standard_wide 1503, walls_standard_slope 1.
- I18 samples more than 4.0 m (`lost_distance`) outside their sector: Castle 225, Dungeon 249; 0 outside every sector
  (`ac10_i18/i18_lost_measure4.txt`).
- Fresh clone of 631a5005: FRESH_CLONE RESULT PASS, both tracks (`ac9_d12/b_fresh.txt`). GitHub CI fresh-clone run
  48751352343 succeeded at e5621d9e (`../core-rebuild-story-041/ci/github_run_48751352343.log.txt`, commit 044193ca).

## Gates (at 66766412 / HEAD 044193ca, commit c4c97260)

From `gates/exits.txt`: parse 31 files ok; build_native --check 0; core_greps 0; native_exit_safety 0; unit 1629/1629;
integration race 54 (48 run, 6 skipped, 0 fail), kart 9/9, course 53/53, networking 27/27, drive_test 9/9, pipeline 153/153.

Regression (`gates/regression.txt`): 8/11 PASS, RESULT FAIL, attributed:
- track_check_mesh castle_circuit: FAIL mesh.slope main 767 on the frozen generator bake (the face moved by D11 is still
  ground there). Expected.
- track_check_mesh dungeon_depths: FAIL lane_key_separation (story 034 D6, goes to story 061). Expected.
- item_net_test: 1/2 clients agreed on hits. Re-run at c4c97260: run 1 PASS (`gates/item_net_rerun/run1.txt`, exit 0); run 2 killed by a session restart
  (partial `run2.txt`); run 3 PASS (`run3.txt`, exit 0). Story 069 changed no item or network code
  (`diff_stat_069.txt`: only story 034's d2b66f0e in `native/src/course/`, which the legacy game does not load), so the
  gates failure is an intermittent result of the check, not a 069 regression.
- trace compare vs golden PASS: golden 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged.

regression.sh was not loosened.

## Mutation

Every mutant was applied, the named suite run (gdunit exit 100), and the file restored.

| Folder | Mutants | Killed | Mutant -> killer |
|---|---|---|---|
| `d9/` | 3 | 3 | D9-1 no main-lane relocation and D9-2 farthest lane as main -> `test_fork_main_samples_are_measured_in_main_lane`; D9-3 outside limit ignores the waiver -> `test_i18_outside_limit_reads_the_waiver_of_the_baked_track` |
| `mutation_d9_slope/` | 4 | 4 | 1 compare accepts no moved face -> `test_compare_accepts_exactly_the_listed_moved_face` (+3); 2 compare skips the take check -> same + `test_compare_fails_a_listed_face_that_is_not_a_generator_ground_face`; 3 source keeps the face on the ground and 4 source moves every steep tall face -> `test_steep_tall_ground_face_in_a_route_corridor_moves_to_the_slope_wall_mesh` |
| `d10_b3_mesh_slope_height/` | 1 | 1 | no height test -> `test_steep_kerb_no_taller_than_probe_lift_passes_slope` (+ real-track retained-output tests) |
| `castle_run_d11/` | 1 | 1 | run faces back in walls_standard_slope -> `test_mesh_slope_run_moves_the_steep_face_it_hit_and_names_its_sample` |
| `d12/` | 3 | 3 | 1 never exclude and 3 every surface is road -> `test_inner_corner_edge_samples_off_the_road_are_not_tested`; 2 exclude every edge sample -> `test_edge_sample_on_the_road_outside_its_sector_still_fails` |
| `d13/` | 3 | 3 | 1 tool ignores --limits -> `test_track_sector_check_fails_a_band_the_track_cannot_meet`, `test_track_sector_check_refuses_limits_that_do_not_validate`; 2 no query and 3 baked routes not authored lines -> `test_test_track_sectors_cover_the_road_and_course_distance_is_near_metric` |
| `ac9_castle_rules/` | 2 | 2 | 1 planted I18 FAIL line -> `test_ac9_run_of_record_result_is_pass_with_no_fail_or_not_assessed`; 2 first-corner PASS reads 30.000 m -> `test_ac9_each_accepted_rule_has_its_pass_line` |
| `ac10_ac8/` | 2 | 2 | M1 margin ignored -> `test_branch_key_gate_clear_at_a_small_margin_fails_at_the_2_m_margin`; M2 fork_lanes never WARNs -> `test_fork_ending_at_two_line_gates_warns_fork_lanes_in_a_built_course` |
| `mutation_remaining/` (AC1, AC2, AC4, AC5, AC7) | 5 | 5 | AC1 empty reason accepted -> `test_bad_entries_each_refuse_with_a_line_naming_the_entry`; AC2 waivers not applied -> `test_first_corner_waiver_applies_only_that_field_to_its_track`; AC4 cast offset 0 -> `test_i16_five_casts_pass_a_single_point_miss_that_one_cast_fails`; AC5 slope limit +10 deg -> `test_i16_slope_30_deg_ramp_1_m_tall_in_the_corridor_fails`; AC7 POLY corners off -> `test_make_fixtures_reproduces_the_committed_fixtures`, `test_exporter_cli_exports_the_saved_blend_identically` (`mutants.txt`) |

Total: 24 mutants, 24 killed, every source file restored (`git diff --quiet` and `cmp`).

## Review fixes (successor 13, owner choice 2026-12-11)

Evidence: `review_fixes/`. Scripts: `run_b.sh.txt`, `run_c.sh.txt`, `run_d.sh.txt`; step exit codes: `exits.txt`.

### AC3: 1 503, not 1 511

`review_fixes/i9_wide_set.txt` (script `i9_wide_set.gd.txt`): the importer's own `check_i9_wall_normals` on the
committed `castle_circuit.glb` (sha256 6dcc8892...), legacy waiver off (every wall mesh at the shared 30 m):
- 1 503 FAIL. Each one is a triangle of `walls_standard_wide` (1 503 triangles). walls_standard (25 014), walls_rough
  (686) and walls_standard_slope (1) have 0 FAILs at 30 m. `I9_SET EQUAL`: the wide mesh is exactly the 30 m FAIL set.
  No wall passes at 30 m and is hidden by the waiver, and no 30 m FAIL is left outside the wide mesh. Nearest in-front
  route sample over the wide mesh: 30.017 m to 70.510 m.
- Waiver on (the import's own ctx): 0 FAIL, "legacy waiver wall_route_max_dist_m: walls_standard_wide 70.6 m".
- 1 503 = 1 502 (the blend source's selection with the importer's predicate on the generator bake: BLEND_SOURCE
  `wide_wall_tris=1502`) + 1 (the D11 mesh.slope drop face, main sample 767, which also FAILs at 30 m).
- Story 042's 1 511 (`../core-rebuild-story-042/revise/diagnosis/i9_importer.txt`) counted 9 more walls. That run
  ran on the .glb of that time. Its exporter re-sampled the routes, so the importer densified 1 639 samples, against
  the blend source's 2 569. Story 069 AC7's POLY exporter writes the authored route points: the importer now densifies
  2 569 samples from 1 661 .glb route points, the same counts as the blend source. The 9 walls (story 042: nearest
  front sample 30.009-30.242 m) now have one at 29.770-29.945 m. They pass at 30 m and stay in walls_standard
  (`I9_OLD_NINE` lines). The 9 came from route re-sampling, not from float32 against float64.
- Pinned by `tests/integration/pipeline/castle_i9_wide_mesh_test.gd`: unwaived FAIL count 1 503, every FAIL in
  `walls_standard_wide`, wide mesh 1 503 triangles. The waived check gives 0 FAIL and names the waiver. Mutant: I9
  reach +0.5 m, killed.

### New tests and their mutants (`mutants_new_tests/`; each exit 100, file restored)

| Mutant | Killed by |
|---|---|
| AC5 wall clause removed from `slope_limit_problem` | `test_slope_limit_above_acos_wall_flat_normal_y_is_not_assessed_under_i2`, `test_slope_limit_exactly_at_acos_wall_flat_normal_y_is_not_assessed_and_just_under_it_is_judged` |
| AC5 `>=` -> `>` on the wall bound | `test_slope_limit_exactly_at_acos_wall_flat_normal_y_is_not_assessed_and_just_under_it_is_judged` |
| AC8 builder WARN lines dropped | `test_fork_lanes_warn_arrives_as_an_i15_import_line_and_is_counted` |
| AC8 builder FAIL lines dropped | `test_lane_key_separation_fail_arrives_as_an_i15_import_line` (+ 2 older I15 tests) |
| AC3 I9 reach +0.5 m | `test_unwaived_i9_fail_set_is_exactly_the_wide_mesh` |

The AC8 tests use `track_scene_fixtures.gd` `scene_of()`, the good scene's nodes around any CourseAuthoring. The
fork_lanes WARN scene (`two_line_gates()`) also FAILs I10 (gate kk_index 50 breaks 0 ... n-1), and CourseRuntime
refuses it for I18. Neither of those is an I15 line, so the test asserts I15's verdict WARN and the counted WARN,
not a bake. The first unit run (`mutants_new_tests/mut_ac5_no_wall_clause.txt`) still shows the first AC8 test
versions. Their needle and bake claim were wrong, and they were fixed before both AC8 mutants ran.

### Refactor, behaviour identical

`track_checks_bake.gd`:
- `check_i16_climbable` split into `_i16_problem`, `_i16_heights`, `_i16_route_steps`.
- `check_i18_sector_metric` split into `_i18_main_line`, `_i18_problem`, `_i18_routes`, `_i18_grid`, `_i18_pass`.
- `_i18_line` split into `_i18_cover`, `_i18_metric`, `_i18_ratio`.
- Every function is now at most 30 lines, and each new helper has a doc comment.

`tools/legacy_blend_source.gd`: the wide_buckets doc comment now sits above wide_buckets.

Proof:
- A/B import of test_track, with HEAD's `track_checks_bake.gd` and then with the refactor, on the same .glb:
  - the 64 TRACK_IMPORT lines are identical (`ab_test_track_import_lines.diff` is empty);
  - RESULT PASS 0 fail, 0 not assessed, 62 warn.
- Castle run of record re-run (`../core-rebuild-story-042/run_of_record/`; HEAD 11241468, after story 034 D14
  7adae546; `run_of_record_head.txt`):
  - the 84 TRACK_IMPORT lines are identical to the committed run (`ab_castle_import_lines.diff` is empty);
  - RESULT PASS 0 fail, 0 not assessed, 2503 warn;
  - the .glb sha is unchanged, and the exit codes are unchanged (compare_shipped 1 and audit_planted 1, as before);
  - the .blend bytes changed only by Blender's re-save (5dacc704...), with no content change; 9e5fb821 committed that
    re-save of `art_src/tracks/castle_circuit.blend`. The .blend1 backup was deleted.
- unit/pipeline: 199/199.
- Mutants on the moved code:
  - `mut_d12_2_never_road`, `mut_d12_3_always_road`, `mut_d12_cover_centre_only`, `mut_d9_1_no_relocation` and
    `mut_i16_step_off_by_one` are all killed.
  - `mut_d9_3_outside_limit_shared` (the I18 (a) limit at its call site, not inside `i18_outside_limit()`)
    SURVIVED. This gap existed before the refactor: the call site did not move, and the earlier D9-3 mutated the
    function body. New test `import_check_i18_test.gd`
    `test_road_edge_outside_limit_is_the_waiver_row_of_the_baked_track` kills it
    (`mut_d9_3_outside_limit_shared_rerun.txt`).

### Gates (after D14, tree = HEAD 11241468 + these changes)

- parse ok (`parse.txt`, `parse_i18_test.txt`); core_greps 0.
- unit 1639/1639 (`unit_all.txt`).
- Integration: pipeline 155/155 (`integration_pipeline.txt`); course 55/55; race 54 (48 run, 6 skipped, 0 fail).

## AC6 corner window (owner decision)

Owner decision 2026-12-11 (option 1 of `docs/architecture/proposals/adr-0005-i18-corner-metric.md`; ADR-0005 s5 I18
v3.6 "Sharp corners"). Code and tests d621ef25; story-042 run of record re-run e842fdd1. Evidence `ac6_corner/`.

- **Rule**: a main metric step (b) whose either authored-line sample lies within one road half width (the larger of
  half_left / half_right at the baked main sample nearest the vertex) of a main polyline vertex turning more than
  `sector_corner_turn_deg` is skipped and counted in the I18 line ("N main steps skipped in M sharp-corner windows
  (turn over X deg)"); coverage (a) and grid (c) still run there. 180 disables the window (`validate()` bound).
- **Value**: `sector_corner_turn_deg = 45.0` (`assets/data/core/track_import_limits.tres`, pinned in
  `pipeline_pins_test.gd`). Measured (`ac6_corner/measurement.txt`, from
  `test_single_vertex_turn_measurement_brackets_the_shipped_corner_turn`): regular POLY polygons, 120 m sides, four
  gate layouts, window off. Best layout (side mids + 10 m legs + bisector) metric FAILs: 15/30/36/40/45 deg 0
  (45: 0.9274..1.0780); 51.4 deg 14 (0.9054..1.1039); 60 deg 72; 72 deg 100; 90 deg 112. Analytic bound
  cos(turn/2)..1/cos(turn/2) leaves [0.9, 1.1] past 49.2 deg. 45 is the largest measured passing turn.
- **Window on, best layout, turns over 45** (same file): 51.4 deg 14 FAILs (1.0000..1.1039), 60 deg 4
  (1.0000..1.1458), 72 deg 0, 90 deg 0. Between 45 and about 60 deg the distortion lies beyond one half width of
  the vertex, so the window does not clear it: see Open risks.
- **Tests** (`tests/unit/pipeline/import_check_i18_test.gd`, suite 15/15 `ac6_corner/i18_suite.txt`; pins 43/43
  `ac6_corner/pins_suite.txt`): `test_sharp_square_corner_passes_the_metric_with_the_corner_window_and_fails_without`,
  `test_corner_just_under_the_threshold_is_still_measured` (nonagon, 40 deg: 0 windows at 45, FAILs equal to window
  off; a 39 deg copy windows all 9 vertices, fewer FAILs), `test_coverage_still_fails_inside_a_corner_window`,
  `test_single_vertex_turn_measurement_brackets_the_shipped_corner_turn`.
- **Mutants** (`ac6_corner/mut_*.txt`, `run_b.sh.txt`; each exit 100, file restored, cmp ok):
  M1 window never applied (`if false and dw > ...` in `_i18_metric`): killed by the square test and the nonagon test.
  M2 window at every vertex (`> turn_deg` -> `>= 0.0`): killed by 7 tests, among them the square, nonagon, coverage,
  measurement and dense-stadium tests. M3 window radius 0 (`i18_half_width_at(...)` -> `0.0`): killed by the
  square test and the coverage test.
- **Real tracks, before (window off = HEAD behaviour) / after (45)**:
  - test_track: import `RESULT PASS 0 fail, 0 not assessed, 62 warn` before (`review_fixes/ab_test_track_new.import.log`)
    and after (`ac6_corner/test_track_after.import.log`); every I18 log line identical. track_sector_check: 4 windows
    (its four 90 deg corners), 322 main steps skipped; main metric 0.9251..1.0671 -> 0.9342..1.0618; 62 I18 WARN, 0 FAIL
    both (`sector_check_test_track_window_off.txt` / `_after.txt`).
  - Castle: story-042 run of record `RESULT PASS 0 fail, 0 not assessed, 2503 warn` before and after, every I18 log
    line identical, exit codes unchanged. track_sector_check: 0 windows, PASS text identical apart from the turn
    (metric 0.9847..1.0293, outside max 10.4785 m, 159 WARN, 0 FAIL).
  - Dungeon: not an imported package (`sector_check_dungeon_not_imported.txt`), so measured with the AC10 diagnostic
    copy `ac6_corner/i18_window.gd.txt` (`--turn=180` vs shipped): 0 main vertices over 45 deg, 0 windows, the 358
    FAIL and WARN lines identical apart from the turn in the total (`i18_window_off.txt` / `i18_window_on.txt`).
- **Gates** (tree = d621ef25 content before commit; `ac6_corner/gates/`): parse 4/4 ok; core_greps 0; unit
  1642/1642; integration pipeline 155/155 (after the run of record), course 55/55, race 54 (48 run, 6 skipped, 0 fail).
- **Re-import**: the .tres change re-keys every bake. Packages are not committed; the run of record re-imported Castle
  (committed e842fdd1; `run_info.txt` names HEAD c0a32a60 plus the then-uncommitted files that d621ef25 committed) and
  `track_build.sh test_track --skip-export` re-imported test_track. `castle_circuit.blend` re-saved by this run has the
  HEAD blob hash, so this round had nothing to commit for it. That HEAD blob is itself a Blender re-save with no content
  change, committed in 9e5fb821 (review fix 4). Blender's `castle_circuit.blend1` backup is left untracked.

## LP round 2 fixes (owner request 2026-12-11; `lp_round2/`)

Two lead-programmer findings, fixed with behaviour identical:
- `track_checks_bake.gd` `_i18_metric`: the corner-window test moved into a new helper, `_i18_in_corner_step(stats,
  walk, p)`, which has a doc comment. `_i18_metric` now tests `dw > I18_MIN_PIECE_M` once and then branches on the
  helper. Every function in the file is at most 40 lines (the longest is 38).
- The same file: the doc comments of `slope_problems`, `i18_road_probe` and `i18_corner_windows` now follow the
  previous function after two blank lines, the file's usual spacing.

Proof (`run_a.sh.txt`, `exits.txt`; HEAD 0099dd13 plus this change):
- **I18 suite**: 15/15 (`i18_suite.txt`).
- **Mutants on the new layout**, each run on the I18 suite, each killed (exit 100), and the file restored (cmp ok):
  - AC6 M1, the window is never applied (the helper returns false): `mut_ac6_m1_window_never_applied.txt`;
  - AC6 M2, a window at every vertex: `mut_ac6_m2_window_at_every_vertex.txt`;
  - AC6 M3, window radius 0: `mut_ac6_m3_window_radius_0.txt`;
  - D12 1-3, the `d12/mut.py.txt` edge road test mutants: `mut_d12_1.txt`, `mut_d12_2.txt` and `mut_d12_3.txt`.
- **test_track** (`track_build.sh test_track --skip-export`): the 64 TRACK_IMPORT lines are identical to the AC6
  run (`ac6_corner/test_track_after.import.log`, copied here as `before_test_track.import.log`).
  `test_track_import_lines.diff` is empty. RESULT is PASS 0 fail, 0 not assessed, 62 warn.
- **Castle run of record** re-run (`../core-rebuild-story-042/run_of_record/`; `run_of_record_stdout.txt`):
  - the 84 TRACK_IMPORT lines are identical to the committed run (`castle_import_lines.diff` is empty), and so is
    the committed `castle_circuit.import.log` byte for byte;
  - RESULT is PASS 0 fail, 0 not assessed, 2503 warn;
  - the exit codes and the .glb stamp are unchanged; only the inputs hash and HEAD changed.
  - Blender re-saved `castle_circuit.blend` again with no content change (the .glb is unchanged), so it is not
    committed. The re-save overwrote the untracked `castle_circuit.blend1` backup, which now holds the earlier
    tree copy.
- **Gates** (`gates/`): parse ok; core_greps 0; unit 1642/1642; integration pipeline 155/155, course 55/55, race 54
  (48 run, 6 skipped, 0 fail).

## Open risks

- Castle's 9.62 m drop face (main 767) points away from the road. It sits in `walls_standard_wide` under the I9 waiver.
  A kart driving off that edge is untested; the laps test drives past it on the road (main samples 750-775).
- Castle has 225 and Dungeon 249 I18 samples more than 4.0 m outside their sector. A kart there may read as lost at run time.
- Castle's gates should be widened in the .blend, and then the 10.5 m `sector_outside_max_m` row removed.
- Stamp scope: the story-035 retained-output stamp does not hash `track_import_limits.tres`, so a limits change does not
  mark those outputs stale. This story's `stamp.txt` hashes the story's files, the test .glb fixtures and the review-fix
  tests; it is re-written last after any change to them.
- AC6 corner window: a vertex turning 45-60 deg is not windowed-clear: with the best gate layout and the window on,
  51.4 deg keeps 14 metric FAILs and 60 deg 4 (`ac6_corner/measurement.txt`). An authored corner in that band needs
  a gentler turn (split it into two vertices) or the import FAILs. No shipped track has one (Castle, Dungeon: none
  over 45 deg; test_track: 90 deg only).
- track_check P4 (ADR-0005 s7 re-run on loaded data) is not implemented anywhere; not this story's scope.

## Own calls (for owner review)

- s1: the waiver text enters `bake_key` only when non-empty, so test_track's key is unchanged (5d8f5144; progress turn 15).
- s2: `mesh_track_check_test` expects mesh.slope PASS, not NOT_ASSESSED, once `ground_max_slope_deg` exists (65053417).
- s2: P4 waiver gap left alone: P4 does not exist; interface noted in progress.md (turn 17).
- s3: POLY rule is round(len / spacing), at least 1 step per segment; Bezier and NURBS untouched (615da59d).
- s3: `_sector_of` not refactored, to keep the golden float order; no `BUILDER_VERSION` bump (dc55cef3).
- s4: I18 choices: centre line is the authored polyline; edges are baked position +- half widths; lift is world up; grid
  pose not lifted; edge WARN on main only; NOT_ASSESSED text is course_blocked + I15 (7e0da896).
- s4: the square-corner PASS case has no passing layout; the test asserts the measured FAIL and
  `docs/architecture/proposals/adr-0005-i18-corner-metric.md` was written (0d420d35, 7e0da896).
- s4: scene fixtures: respawn moved to vertex 30 and wide I18 bounds in the fixture limits copy (`track_scene_fixtures.gd`).
- s5: wide wall triangles merged into one entry per wall attribute, to avoid `.001` mesh names (58c458c4).
- s5: AC9 held and the I18 rows proposal written instead of a code row (0ede6b83).
- s6: main lane at a fork = the lane whose end gates lie closest to the authored main line; relocated samples count for
  the metric only (3f690442).
- s6: I16 slope clause split into per-triangle predicates, behaviour identical (37d6d308).
- s7: the compare accepts exactly the listed moved faces, no more (14a1dd1d).
- s8: Castle laps test drop tolerance 0.001 m for the float32 progress buffer (e196f9d7, `d10_b1_castle_laps/README.md`).
- s9: test_track gate sweep showed no gate knob fixes its I18 edge FAILs; reported, led to D12 (progress.md s9).
- s10: track_sector_check reads the authored lines from the committed .glb (`d13/README.md`).
- s11: Castle mesh.slope and Dungeon story-061 FAILs kept as tripwires in `mesh_track_check_test.gd`; regression.sh not loosened (66766412).
- s14: `sector_corner_turn_deg` = 45, the largest measured passing turn (not the analytic 49.2); window radius one
  road half width (larger side) at the nearest baked sample; a step is skipped when either sample is in a window;
  the bisector-only square still FAILs with the window (its distortion spans the whole side-mid-to-corner sector),
  so that test asserts fewer FAILs, not PASS, for that layout; line text says "steps skipped" without "metric"
  (the fork test counts "metric").
- s15: the threshold test uses a nonagon (40 deg, just under) instead of a polygon at exactly 45 (float-fragile);
  window-on figures for turns over 45 are printed, not asserted (51.4 and 60 deg still FAIL, see Open risks);
  Dungeon before/after via the AC10 diagnostic copy since Dungeon has no package; before = window off (180) for the
  tool runs.

## Not sourced

- (Resolved by review fix 1, see "AC3: 1 503, not 1 511" above.) The AC3 text named 1 511 importer I9-FAIL triangles.
