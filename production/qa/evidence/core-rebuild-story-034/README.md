# Story 034 evidence: generator-course equivalence oracle

Run of record: `oracle/` and `three_laps/` (each with `run_header.txt`: HEAD 7de68282 and `git status`). Tools:
`tools/legacy_test_bake.gd` (course half), `tools/course_equivalence.gd` (oracle, AC10 modes), tolerance
`tools/parity/course_equivalence.json`. Suite: `tests/integration/course/generator_course_equivalence_test.gd`.

Oracle command (inside the Godot lock, about 4 minutes):
`godot --headless --path . -s res://tools/course_equivalence.gd -- --out=res://production/qa/evidence/core-rebuild-story-034/oracle --measure-despite=first_corner`

## AC1: CourseBuilder lines (`oracle/<track>_build.txt`)

The course is built from the extractor JSON with no NOT_ASSESSED line. Each track has exactly one FAIL line, both
from `first_corner`:

| Track | FAIL line | Measured (heading of the main line after the line) |
|---|---|---|
| Castle Circuit | `first_corner gate 7 turns 20.1 deg from gate 0 at s 35.015 m, under 60.000 m` | 0 deg to s 20, 4.5 at 25, 12 at 30, 19 at 35, 55 at 60 |
| Dungeon Depths | `first_corner gate 4 turns 17.9 deg from gate 0 at s 21.223 m, under 60.000 m` | 0 deg to s 10, 16 at 20, 45 at 30, 90 at 50 |

The frozen tracks' first corner is about 22 m after the line on Castle and about 15 m after it on Dungeon. GDD 3.5.5
rule 2 / AC9 asks for at least 60 m and already notes the frozen value as INTENT UNKNOWN. No authoring choice can
pass this without moving the line, which would shift s against the golden traces. **AC1 is not met; this needs an
owner decision** (for example, a legacy-track waiver of `first_corner`, or an oracle-only `first_corner_min_m`).
`--measure-despite=first_corner` rebuilds with `first_corner_min_m = 0.001` so that equivalence can still be
measured. The run still exits 1, and `summary.json` records `build_ok: false` and `measured_despite`.

Course counts (stats line):

| | Gates | Main | Branch | Key | Branch gates left out | Respawns | Shrunk sectors | Smallest half width | Areas |
|---|---|---|---|---|---|---|---|---|---|
| Castle Circuit | 253 | 203 | 50 | 11 | 1 | 229 | 9 | 1.41 m | 0 |
| Dungeon Depths | 263 | 188 | 75 | 14 | 2 | 232 | 0 | 4.65 m | 1 (the lava_gap speed-gated box) |

Gates on a main respawn: 24 on Castle (the drawbridge over the water, one water spot on main), 31 on Dungeon
(lava_gap, a min_speed branch). No native respawn repair was needed.

## AC2: equivalence (`oracle/*.json`, per-tick `*_ticks.csv`)

The normalised error rescales s to the frozen 2D lap: s x golden main length / built lap length (+0.608 m on Castle,
+0.320 m on Dungeon). The raw error is recorded too.

| Trace | Max normalised (m) | p99 (m) | Max raw (m) | Laps exact | Lap-change tick shift |
|---|---|---|---|---|---|
| solo_castle_circuit_bike | 2.308 | 1.227 | 2.701 | yes | 0, 0, 0 |
| solo_castle_circuit_cart | **2.713** | 1.016 | 3.107 | yes | 0, 0, 0 |
| solo_dungeon_depths_bike | 2.255 | 0.487 | 2.379 | yes | 0, 0, 0 |
| solo_dungeon_depths_cart | 0.709 | 0.279 | 0.883 | yes | 0, 0, 0 |
| bots_castle_circuit (reported) | 7.394 | 1.012 | 7.113 | yes | |
| bots_dungeon_depths (reported) | 22.271 | 10.927 | 22.121 | **no (kart 8)** | |

**Tolerance:** 3.22 m = 2.713 m (the measured solo maximum) + 0.5 m margin, rounded up. The derivation is in the
tolerance file. `analysis/solo_vs_geometry.txt`: on every solo tick with an error over 1 m, the new s lies within
0.49 m of the geometric nearest-point s, while the golden track_s is 1.9 to 3.0 m from it. The solo error is
therefore the golden's own windowed, hinted query, not the new progress.

## Branch diagnosis (bots; `analysis/bots_over_tolerance_by_run.txt`)

- **Castle village_lane** (all 93 ticks over the tolerance): the golden s equals the geometric linear branch s
  (0.00 m), and ours lags by 3.4 to 7.4 m. The cursor is in the main sector (gate 98 / 99 / 100, link 0) after the
  fork. It goes off course once the kart is more than lost_distance (4 m) outside the main gate, and s is held there.
  This is CourseProgress's fork rule: the choice is made once at the fork gate, both links give outside 0 at the
  mouth, the lowest link (main) wins, and the choice is not revisited.
- **Dungeon lava_gap:** karts on the branch stay in main sectors (gates 150, 151, 181, 182) for up to 290 ticks, with
  s up to 17 m off the geometry. **Kart 8's lap 2 is rejected** (`rejected_crossings` 1): it went off course at tick
  2284, just before the lava_gap key gate (s 876.5), so that key group was never credited and the line crossing at
  golden tick 2684 was refused. With gates at reach only (no 1 m margin), the off-course came 5 ticks earlier, the
  full search found the branch sector before the key gate, and the lap counted (`analysis/sensitivity_oracle7_summary.json`).
  A lap that counts or not depends on a few ticks of timing: a defect, not a tolerance question.
- **Dungeon mine_rail:** the same fork pattern (main gate 88, link 0, then off course with s held at 511 against a
  geometric 541). In addition, once the cursor is on the branch, ours equals the geometry (0.02 m) but the golden
  is 11 to 17 m off the linear branch mapping. That is a frozen-side difference (likely its progress limiter or
  hinted query), not this story's.
- **Dungeon main after the lava gap** (max 17.95 m): the golden track_s is stuck at 1005.3 for about 30 ticks, while
  ours equals the geometry (0.02 m). This is a golden-side quirk.

The candidate defect is in story 031 / 032's native CourseProgress (`native/src/course/course_tables.cpp` fork rule
and full-search tie-break). It is not changed here (coordinator call). AC2's "lap counts match exactly" fails on
bots_dungeon_depths kart 8 because of it. `tests/integration/course/generator_course_equivalence_test.gd`
`test_fixture_branch_drive_from_main_follows_the_linear_branch_s` reproduces it in-process: worst 2.9 m at 11 m off
main, gate link 0, off course.

Gate-width sensitivity (max normalised, laps exact):
- wall-based gates (wall or reach + 6 m, + 1 m), scratch run oracle6: Castle bots 7.394, Dungeon bots 22.271 / no.
- reach only, scratch run oracle7: Castle bots 5.695, Dungeon bots 17.946 / yes.
- reach + 1 m (run of record): identical to wall-based.

Solo results are the same in all three runs.

## AC10: three laps of the main line (`three_laps/`)

`main_line_<track>.csv` is a golden-format trace of the main centre line: 180 hold ticks, then 25 m/s from
s = L - 6. `run_<track>.csv` is the story-025 pilot (`tests/integration/parity/new_kart_adapter.gd --laps=4`, cart)
driving it on the rebuilt kart. `three_laps_<track>.json` is CourseProgress on the oracle's course over that run, up
to 120 ticks past the frozen lap 4. Both tracks give laps **1, 2, 3, 4** at the crossings (same ticks as the frozen
counter), `rejected_crossings` 0, and distance never decreasing. **AC10 PASS.**

## Update 2026-12-05 (coordinator decisions D1, D2; for owner review)

**D1, AC1 now met.** `tools/parity/course_equivalence.json` `legacy_waivers.first_corner_min_m` gives the frozen tracks 35.0 m (Castle) and 21.2 m (Dungeon), the measured first-corner s rounded down to 0.1 m (35.015, 21.223); the bake reads it (`Bake.legacy_settings`), the CourseBuilder default of 60 m is unchanged, and an unlisted track or a fixture gets 60 m (test `test_first_corner_waiver_applies_only_to_the_listed_legacy_tracks_and_the_builder_default_is_unchanged`). The run of record (`oracle/`, no `--measure-despite`) builds both courses with no FAIL / NOT_ASSESSED line (`oracle/*_build.txt`). Note: both tracks now report native respawn repairs in the stats line (Dungeon gates 228-231); the numbers below are unchanged from the earlier run.

**D2, fork fix: stopped, AC2 still open.** Evidence in `gates_fix/`:
- `oracle_nofix/` and `oracle_nofix.log`: baseline on unmodified native code, today's course: identical to the numbers above (solo 2.308 / 2.713 / 2.255 / 0.709 m; bots Castle 7.394, bots Dungeon 22.271 with laps not exact).
- Variant 1 (`proposed_fork_fix/course_tables_v1.cpp.txt`, sibling links of the current start gate, any outside): the 4 new native unit tests (`proposed_fork_fix/course_progress_tests.patch`) pass after it and 3 fail before it (`new_tests_before_fix.txt`), but the oracle's solo traces got worse: 5.530 / 14.306 / 7.942 m (`oracle_run.log` of job 1 was overwritten; numbers from that run: Castle cart 5.530, Dungeon bike 14.306, Dungeon cart 7.942), because a kart past its sector's end gate was moved to a sibling sector with a smaller along-axis excess.
- Variant 2 (`course_tables_v2.cpp.txt`, in-span sectors only): unit tests pass, solo traces back at the baseline, **bots numbers byte-identical to the baseline** (`oracle_run.log` of that run is overwritten by the final one): it never fires on the real tracks.
- Why: the cursor leaves the fork gate before the kart leaves the main corridor (the corridor is wide at the fork and step_forward accepts candidates up to lost_distance). `bots_castle_circuit_ticks.csv` shows the cursor on (98, 0), (99, 0), (100, 0) while the kart is on village_lane: sectors with no sibling. The fix needs the other lane of the fork (sectors between the fork and the merge on the other route) to be searched while the main sector's lateral outside grows, an ADR-0004 section 4 change, not a local sibling re-evaluation. Native code and the golden hash are untouched: the shipped native source is the HEAD version.
- Still failing by design: `test_fixture_branch_drive_from_main_follows_the_linear_branch_s` and `test_real_tracks_lap_counts_match_exactly` (bots Dungeon kart 8). Tolerance unchanged: 3.22 m (solo maximum 2.713 m + 0.5 m).

## Update 2026-12-11: fork lanes (ADR-0004 v3.5 step 2b), D3, D4, D5

Native lane derivation and step 2b landed in 7b78be2f; the oracle run of record in `oracle/` is from that code.
Bots, max normalised: Castle 7.394 -> 4.078 m, Dungeon 22.271 -> 18.528 m; laps exact on every trace (kart 8 fixed);
every kart's off-course ticks 0 (were 2 to 14). Solo unchanged (2.308 / 2.713 / 2.255 / 0.709 m).

Remaining bots ticks over the 3.22 m tolerance (old = the oracle before 7b78be2f, per kart and frozen road):
- **Castle kart 5, main, gates 138-140 (4.078 m):** lane 0 of fork 130, frozen road main, the same 4.078 m before and
  after step 2b, so not the lane change; frozen-side. Village_lane maxima fell on every kart (e.g. kart 11 7.394 -> 3.282).
- **Dungeon, fork-mouth overlap:** karts entering lava_gap or mine_rail stay on main's sector while main's corridor still
  contains them (outside 0, a tie keeps the current sector, ADR-0004 v3.5 step 2b), so the frozen road is the branch while
  the cursor is main. **lava_gap merge labelling:** past the merge the frozen trace still labels the kart lava_gap.
  Per kart, old -> new (m): lava_gap 1: 16.865 -> 16.865, 3: 17.073 -> 17.073, 4: 16.895 -> 16.895, 8: 15.813 -> 15.813,
  10: 17.010 -> 17.010 (unchanged); main after the lava gap 1: 17.517, 3: 17.946, 4: 17.643, 8: 17.455, 10: 17.515
  (unchanged; the golden track_s stuck at 1005.3); mine_rail 4: 22.271 -> 16.036, 6: 20.968 -> 15.785, 11: 18.787 -> 16.194.
- **mine_rail karts 2 and 3 (increase 15.980 -> 18.293 and 16.426 -> 18.528):** the maximum is the first tick after
  step 2b re-assigns the cursor to mine_rail (kart 2 tick 1405, kart 3 tick 1461, gate 222, on course): ours jumps from
  main's s (509.9 / 510.8) to the mine_rail s (533.8 / 535.0) while the golden reads 515.4 / 516.3. Cursor road and frozen
  road are both mine_rail there, the class already shown to be frozen-side (ours on the branch equals the geometry, the
  golden is 11-17 m off the linear branch mapping). The increase is earlier re-assignment (the old code went off course
  first), not an error on our side. The geometric check was not re-run for these two ticks.

**D3, D4, D5 (branch-drive test, TD-029).** D3 (c29b1cf8): the fixture branch drive follows step 2b: on main through the
67-tick overlap, switch at main outside 0.0615 m, then the linear branch s within 0.05 m. D3's third phase failed at
0.409 m in the merge sector (branch gate 80 to main gate 43, two non-parallel gates). D4 (61d5ab9d): merge-sector growth
bound (sector_metric_max - 1) x travelled; failed by 0.078 m because the reference itself advances 0.894 /m there
(`lanes/d4_merge_sector_diag.txt`). D5 (de904672): bound max(sector_metric_max - r, r - sector_metric_min) per metre, r the
reference's s per metre on each step, both bounds from TrackImportLimits.CORE_PATH: PASS, worst excess -0.0139 m. Mutants:
r = 1 KILLED (0.078 m), max() -> r - min KILLED (0.437 m), max() -> max - r equivalent on this fixture (`lanes/d5/`).
Suite 12/12 PASS on 61d5ab9d + D5 (`lanes/equivalence_suite_d5.txt`, run in a clean worktree).

**Blocker at HEAD (story 069's commit dc55cef3, not 034's code):** the CourseBuilder check lane_key_separation
(lane_key_margin_m 2.0) FAILs the shared fixture (fork 31, key gates 34 / 71) and Dungeon Depths (fork 36, key gates 38 / 188).
So at HEAD the oracle stops after Castle and writes no course files, AC10 cannot run, AC1 fails for Dungeon, and the
equivalence suite's fixture tests error in before-build (`lanes/three_laps/head_e6a3a937/`). Castle at HEAD: unchanged
numbers (bots 4.078 m, solo 2.308 / 2.713 m, laps exact).

## Fork lanes: D6, AC10, mutation, gates (2026-12-11, agent 5)

All runs below are in a clean worktree of HEAD aed2742d plus this commit's edits (story 069's uncommitted pipeline
edits in the main checkout are not in it), except the native mutants, which ran in the main checkout (native sources
there are HEAD's; the mutants only touch `native/src/course/course_tables.cpp`). Every Godot run and build was inside
the Godot lock; every gdUnit run used `--continue`.

**D6 (coordinator decision, lane_key_separation at HEAD).** Story 069's check (dc55cef3, lane_key_margin_m 2.0) is
unchanged.
- Fixture (b): the stadium's second checkpoint moved from 0.45 to 0.49 of the lap (main x 92 -> 74.5 m, the branch
  apex; the fork mouth is x 110). `lane_key_separation` PASSes on the fixture. Same key group (the key-group test
  passes), same branch geometry. The branch key gate no longer replaces a plain branch gate, so the branch has gates
  69-81 (was 69-80): `FIXTURE_STADIUM` in `tests/unit/course/fork_lane_fixtures.gd` gains (81, 0), and nothing else
  changed. D3 / D5 re-measured, identical: switch at tick 67, main outside 0.0615 m, 67 overlap ticks; merge sector
  29 ticks, r 0.8941 /m, worst excess -0.0139 m (tick 233, now gate 81). Equivalence suite **12/12 PASS**
  (`lanes/d6/equivalence_suite_d6b.txt`; the first pass, `equivalence_suite_d6.txt`, failed only the stadium lane table
  before it was updated).
- Oracle (c): `tools/course_equivalence.gd` RELAXABLE gains `lane_key_separation`; the measuring rebuild starts from
  the track's own settings (`Bake.legacy_settings(id)`, so the legacy first_corner waiver stays) and sets
  `lane_key_margin_m` to `MEASURE_LANE_KEY_MARGIN_M` 0.001 m, recorded in `measured_with`. Run with
  `--measure-despite=lane_key_separation` (`lanes/three_laps/oracle/`, exit 1): Castle builds and is unchanged (bots
  4.078 m, solo 2.308 / 2.713 m, laps exact); **Dungeon still FAILs at 0.001 m**
  (`lanes/d6/oracle_dungeon_lines.txt`), so the gates overlap the other lane's corridor outright and, per D6, nothing
  further was tried. Dungeon's equivalence of record stays the 61d5ab9d + D5 measurement
  (`lanes/equivalence_suite_d5.txt`, `oracle/`; superseded by D8 Q1, below): `git diff 61d5ab9d HEAD -- native/` was
  empty at aed2742d; since d2b66f0e it is comments only (two hunks in `course_tables.h`, one in `course_tables.cpp`, no
  code line: `lanes/native_diff_61d5ab9d_head.txt`, measured at f6f9716c) and `src/core/` changed
  only in dc55cef3's CourseBuilder check and its setting (`lanes/d6/native_runtime_diff_61d5ab9d_head.txt`).
- Dungeon gates for story 061 (d), lane_key_separation FAIL at 2.0 m and at 0.001 m:

| Key gate | Lane / fork | Overlaps (2.0 m) | Point (2.0 m) |
|---|---|---|---|
| 38 | lane 0 of fork 36 | sector 36 > 188 (lane 1) | (21.946, 1.551, 178.086) |
| 188 | lane 1 of fork 36 | sector 36 > 37 (lane 0) | (21.848, 0.619, 176.388) |
| 204 | lane 2 of fork 36 | sector 36 > 37 (lane 0) | (15.255, 0.619, 177.458) |
| 175 | lane 0 of fork 144 | sector 255 > 256 (lane 1) | (-102.561, 6.500, 10.900) |
| 260 | lane 1 of fork 144 | sector 178 > 179 (lane 0) | (-85.366, 6.500, -0.876) |

- TD-029 (e): the suite is green at HEAD + this commit (12/12), so TD-029 stays Resolved.

**AC10 at HEAD (`lanes/three_laps/`).** Castle Circuit: laps **1, 2, 3, 4** at ticks 240 / 3007 / 5760 / 8513 (the
frozen counter's ticks), rejected_crossings 0, distance never decreases, final distance 3489.583 m: **PASS**, identical
to the 2026-12-05 run (`three_laps/three_laps_castle_circuit.json`). Dungeon Depths: **not runnable at HEAD** (no
course: D6 above); its last AC10 is the 2026-12-05 run. The run traces `three_laps/run_<track>.csv` are gitignored
(`*.csv`), so they exist only in the main checkout; the worktree's first pass read 0 rows until they were copied in
(`lanes/d6/exits.txt`).

**Mutation (`lanes/mutation/`).** Each mutant is one edit of `native/src/course/course_tables.cpp`
(`<mutant>.diff`), built with `tools/build_native.sh` (exit 0 each) and run on `tests/unit/course/course_progress_test.gd`
(`<mutant>_unit.txt`, exit 100). Afterwards: source restored from the pre-run copy, rebuilt (exit 0), `--check` exit 0,
`git diff --quiet -- native/` exit 0, the suite 35/35 PASS (`restored_unit.txt`, `exits.txt`).

| Mutant | Edit | Killed by | Result |
|---|---|---|---|
| M1 no re-assignment | the step 2b trigger always returns false | `test_a_kart_driving_the_branch_is_reassigned_to_the_branch_lane_and_never_goes_off_course` (off course; main outside 4.07 m > 4.0 m at the switch) | KILLED |
| M2 cross_forward on re-assignment | `cross_forward(X.gate)` before the cursor moves to X | `test_lane_reassignment_credits_no_key`, `test_an_off_course_kart_inside_the_other_lane_is_recovered_by_reassignment_without_a_search` | KILLED |
| M3 no span condition | the trigger keeps only `outside > 0` | `test_a_kart_past_the_end_plane_is_a_crossing_not_a_lane_change` | KILLED |
| M4 lane table, merge off by one | derive_lanes uses `merge_of(...) + 1` | `test_ring_fork_lanes_match_the_shared_fixture` | KILLED |

Under M1 the key-credit and off-course-recovery tests still pass (the cursor reaches (2, 1) some other way; not
investigated), so M1's kill rests on the branch-drive test.

**Gates (`lanes/gates/`, `exits.txt`).**

| Gate | Result | File |
|---|---|---|
| parse check (5 story 034 scripts) | exit 0 | `parse.txt`, `parse_after.txt` |
| `tools/build_native.sh --check` | CHECK PASS, exit 0 | `build_native_check.txt` |
| `tools/core_greps.sh` | exit 1: native-suite rule lists `tests/unit/course/fork_lane_fixtures.gd` (034: the class named in two doc comments; reworded in this commit, no longer listed in `core_greps_after.txt`) and `tests/unit/pipeline/legacy_track_waivers_test.gd` (story 069, 65053417; not fixed here) | `core_greps.txt`, `core_greps_after.txt` |
| `tools/native_exit_safety.sh` | exit 0 | `native_exit_safety.txt` |
| unit (`res://tests/unit`) | 1600/1600 PASS, exit 0; golden-hash test PASSED | `unit_full.txt` |
| integration kart / networking / drive_test | 9/9, 27/27, 9/9 PASS | `integration_*.txt` |
| integration course | 48 cases, 35 failures in `course_sector_coverage_test` (stale test_track package), `mesh_track_check_cli_test` and `mesh_track_check_test` (corrected by D8 Q4: most are the shared stadium fixture failing `lane_key_separation`, fork 31, key gates 34 and 71, 15 lines each; the real-track cases fail as "stale evidence", builder changed since the story-035 run; not Castle mesh.slope); generator equivalence 12/12 and the course bench PASS | `integration_course.txt` |
| integration race | 51 cases, 6 skipped; every failure is `castle_laps_respawn_test` (no `assets/tracks/core/castle_circuit/castle_circuit.track.res`: the Castle import FAILs at HEAD, absent in the main checkout too) | `integration_race.txt` |
| `tools/regression.sh` | RESULT FAIL 4 of 11: core_greps (above), track_check_mesh Castle (mesh.slope, sample 767) and Dungeon (lane_key_separation, D6), native_negative `build_refused_while_dll_held` (exit 0, wanted 2: in the worktree, which has no godot-cpp or venv, the build ran its cold setup and built instead of refusing; a worktree effect, not a story 034 change: `git diff 61d5ab9d HEAD -- native/ tools/build_native.sh` touches no native file). Re-run in the main checkout (`CHECKS=native_negative`, `regression_native_negative_main.txt`, `native_negative_main_exits.txt`): `build_refused_while_dll_held` PASSES there; the only failing case is `classdb_fed_greps_on_the_real_tree_pass`, which is core_greps on the real tree (the story 069 files above); `--check` exit 0 and `git diff --quiet -- native/` exit 0 after it. PASS: native_check, native_exit, track_check x2, bot_race, item_net, bump, net_stress, trace capture, **trace compare IDENTICAL** (golden 49451054...6226 unchanged, never re-captured) | `regression.txt`, `regression/` |

None of the failing suites or checks reads a file this story changed since 61d5ab9d (`tools/course_equivalence.gd`,
the equivalence test, `fork_lane_fixtures.gd`); they are HEAD conditions owned by stories 069 / 061 / 041.

## D8 review fixes (2026-12-11, agent 6; coordinator decision D8, for owner review)

**L1, L2, tie (`lanes/mutation_d8/`, `exits.txt`).** `tests/unit/course/course_progress_test.gd` 37/37 PASS before the
mutants and after the restore (`base_unit.txt`, `restored_unit.txt`); restore build exit 0, `--check` exit 0, restored
source byte-identical.

- L1: the off-course recovery test now runs on `parallel_course` (fork gate 1, merge gate 10, branch 30 m to the side).
  The cursor is on main (6, 0); the branch sector beside it is 6 links away (6-5-4-3-2-1-branch), past
  `LOCAL_SEARCH_LINKS` (2), and the recovery tick is not the slot's full-search tick, so only step 2b can reach it.
- L2 finding: under M1 the old `test_lane_reassignment_credits_no_key` still reached (2, 1) because main (2, 0)'s
  outside passed lost_distance, the kart was held off course one tick, and step 3's local search (gate 2's own sectors)
  put the cursor on (2, 1) the next tick, crediting nothing. The walk cannot switch lanes there (the kart never leaves
  (2, 0)'s span). The test now asserts no held tick, no full search and main's outside within lost_distance on the
  switch tick, which only step 2b produces.
- Tie tests: `test_a_lane_reassignment_tie_with_the_current_sector_keeps_it` (mirror lanes at -20 m and +20 m, kart on
  the centre line: equal outsides, cursor stays) and `test_a_lane_reassignment_tie_between_other_lanes_goes_to_the_lowest_sector`
  (main at +60 m, lanes at -20 m and +20 m: the lower sector id wins).

| Mutant | Edit (`course_tables.cpp`) | Killed by | Result |
|---|---|---|---|
| M1 no re-assignment | trigger always returns false | `test_a_kart_driving_the_branch...`, `test_lane_reassignment_credits_no_key`, `test_an_off_course_kart_inside_the_other_lane...`, tie-order test (7 failures) | KILLED, unit exit 100 |
| M3 no span trigger | `if (!(r_e.outside > 0.0))` | `test_a_kart_past_the_end_plane_is_a_crossing_not_a_lane_change` | KILLED, unit exit 100 |
| M5 no off-course re-assignment | `if (false && lane_reassign(...)...)` in step_progress's off-course branch only | `test_an_off_course_kart_inside_the_other_lane_is_recovered_by_reassignment_without_a_search` | KILLED, unit exit 100 |
| M6 tie takes the later sector | `e.outside < best_outside` to `<=` in lane_reassign | both tie tests | KILLED, unit exit 100 |

**L5 performance.** The fork bench case (`tests/integration/course/course_progress_bench_test.gd`, 12 karts, 76-sector
other lane) measured p95 22 us per tick in the gate run (`lanes/gates/`) and 37 us in the first run; the race-logic,
lap/progress row of the architecture budget is 150 us p95 per tick, so the fork case uses at most 25% of that row
(113 us or more headroom). Step 2b's scan costs O(sectors in the other lanes of the enclosing forks), and only on a tick
where the kart is inside its sector's span with a nonzero outside; on the centre line it returns before the scan.

**Q5 worktree runs.** `M native/src/drive/surface_params.cpp` in the worktree run headers is a line-ending difference
only: the main checkout's CRLF copy was placed in the worktree because the stale-DLL hash is over file bytes, and with
the LF checkout `--check` refused the DLL. `git -C <wt> diff --stat -- native/` is empty apart from the CRLF warning.
The worktree loaded the dogworks_core DLL copied from the main checkout, built from the same native sources.

**Q3 (AC2 bots).** AC2's tolerance gate covers the solo traces only; bot traces are classified by diagnosis (branch
analysis above), not gated. The coordinator puts "solo-only tolerance" to the owner.

## D8 QA-lead items Q1-Q4 (2026-12-11, agent 7; coordinator decision D8, for owner review)

**Q1 freshness.** `tools/course_equivalence.gd` `stamp()` records the run's inputs as res:// path -> SHA-256 of the
file's text with carriage returns removed (so the CRLF main checkout and an LF worktree stamp alike): every `.h`/`.cpp`
in `native/src/course/`, every `.gd` in `src/core/course/`, `tools/course_equivalence.gd`, `tools/legacy_test_bake.gd`,
`tools/parity/course_equivalence.json` and `assets/data/core/course_build_settings.tres` (22 files). The oracle writes
it to `summary.json`, `--three-laps` to `three_laps_<track>.json`. In `generator_course_equivalence_test.gd`,
`_assert_fresh` fails "stale evidence" when the input set or any hash differs from the files now; every real-track
test reads the newest run per track (`RUN_DIR`, `THREE_LAPS_RUN_DIR`) through it.

- **Runs** (clean worktree at f6f9716c + the stamp edit; `run_header.txt` and `exits.txt` in each directory; logs kept
  as `*.log.txt` because `*.log` is gitignored):
  - `lanes/fresh_head/oracle/` (normal, exit 1): Castle builds, 27 lines, none FAIL; bots 4.078 m, solo 2.308 / 2.713 m,
    laps exact: the same numbers as the run of record. Dungeon's only bad line is `FAIL lane_key_separation` at the
    five D6 key gates, so no Dungeon course.
  - `lanes/fresh_head/oracle_measure/` (`--measure-despite=lane_key_separation`, exit 1): Castle the same; Dungeon's
    relaxed build (0.001 m) still FAILs, at the same five gates.
  - `lanes/fresh_head/three_laps/` (Castle AC10, exit 0): laps 1, 2, 3, 4; rejected_crossings 0; no distance decrease.
  - `lanes/fresh_dungeon_d6/` (D6): the same worktree with only `src/core/course/course_builder.gd`,
    `course_build_settings.gd` and `assets/data/core/course_build_settings.tres` checked out from 61d5ab9d (before
    dc55cef3), the current native and the current tools. The current tool parses and runs against the old
    CourseBuildSettings (`--import` then parse exit 0; the relaxed path is not reached because Dungeon builds there).
    Oracle `--tracks=dungeon_depths` exit 0: 25 lines, none FAIL; bots 18.528 m, solo 2.255 / 0.709 m, laps exact
    (the same numbers as the run of record).
- **Guard.** For Dungeon's run, `ACCEPTED` lists exactly those three files at their 61d5ab9d hashes (`D6_BUILDER_FILES`;
  the stamps the run wrote equal the hashes computed with `git show 61d5ab9d:<path> | tr -d '\r' | sha256sum`). Any
  other difference, or those files at any other content, is "stale evidence". Castle accepts nothing.
- **Story-061 tripwire.** `test_real_tracks_at_head_dungeon_fails_only_lane_key_separation_at_the_story_061_gates`
  reads the HEAD run (fresh, nothing accepted): Castle builds, Dungeon does not, Dungeon has exactly one FAIL /
  NOT_ASSESSED line, it is `lane_key_separation`, and its [fork, key gate] pairs are exactly
  [36, 38], [36, 188], [36, 204], [144, 175], [144, 260]. When story 061 changes them the test goes red.
- **Native since 61d5ab9d:** comments only (`lanes/native_diff_61d5ab9d_head.txt`: two hunks in `course_tables.h`,
  one in `course_tables.cpp`, from d2b66f0e). The earlier "`git diff 61d5ab9d HEAD -- native/` is empty" sentence
  (D6 section) is corrected to say so.
- **Mutants** (`lanes/mutation_q1/`, `exits.txt`): MQ1 a stamp input changes after the runs (a comment appended to
  `src/core/course/course_data.gd`); MQ2 a wrong accepted D6 hash for `course_builder.gd`; MQ3 the tripwire list
  without [144, 260]. All three KILLED, each run exit 100: MQ1 fails all six real-track stamp tests (11 failures);
  MQ2 fails the five that read the Dungeon D6 run; MQ3 fails only the story-061 tripwire test. Restored: 13/13 PASS.

**Q2 AC10 Dungeon.** `lanes/fresh_dungeon_d6/three_laps/three_laps_dungeon_depths.json` (exit 0): laps 1, 2, 3, 4 at
the crossings, rejected_crossings 0, distance never decreases; stamp and `run_header.txt` retained.
`test_real_tracks_three_main_line_laps_give_laps_one_to_four` now reads Castle from `lanes/fresh_head/three_laps/` and
Dungeon from `lanes/fresh_dungeon_d6/three_laps/`, each through `_assert_fresh`.

**Q3 mine_rail maxima** (`analysis/q3_geo.py` on the fresh Dungeon ticks, `lanes/q3/q3_geo.txt`). Kart 2 tick 1405 at
(-73.173, 1.067, 341.754): the nearest road is mine_rail (0.121 m away), geometric s 533.638; ours 533.658 (0.020 m from
it), golden 515.365 (18.273 m from it). Kart 3 tick 1461: nearest mine_rail (1.179 m), geometric s 534.801; ours 534.820
(0.019 m), golden 516.292 (18.509 m). On main the kart is 8.2 to 8.5 m from the line. Both maxima are frozen-side.

**Q4 fixture.** `tests/integration/course/course_fixture_docs.gd` `CHECKPOINT_FRACTIONS` is [0.2, 0.49, 0.8] (D6), and
the equivalence suite uses that file instead of its own copy (the copy was identical apart from 0.45 / 0.49). Same
numbers, re-measured in the gate run: suite 13/13 PASS (`lanes/gates_d8/equivalence_suite.txt`).
`mesh_track_check_test.gd` (`lanes/gates_d8/mesh_track_check_test.txt`): 25 of 27 PASS, every fixture case included;
the two failures are the real-track cases `test_real_tracks_pass_with_every_builder_line_pass_in_fresh_retained_outputs`
and `test_real_track_broken_copies_fail_on_the_named_line_in_fresh_retained_outputs`, both "stale evidence: builder
changed since the run of record" (story 035's retained outputs predate dc55cef3; owned by 069 / 035).

**Gates** (`lanes/gates_d8/`, worktree at f6f9716c + this change; `exits.txt`): parse 0; equivalence suite 0 (13/13);
`tests/unit/course` 0; course bench 0; `build_native.sh --check` 0; `core_greps.sh` 0; mesh_track_check_test 100 (above);
`regression.sh` 1: RESULT FAIL 2 of 11, track_check_mesh Castle (mesh.slope, route main sample 767) and Dungeon
(builder.lane_key_separation, D6 / story 061); every other check PASS, trace compare IDENTICAL on every golden trace
(not re-captured). `tests/unit/race/race_sim_drive_wiring_test.gd` 39/39 PASS, including
`test_scripted_run_matches_the_golden_hash_of_this_machine` (golden
49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged, `golden_hash_test.txt`). The suite also
passes 13/13 in the main checkout, with story 069's uncommitted files present (none is a stamp input):
`equivalence_suite_main_checkout.txt`.

## Review round 2 and close-out notes (2026-12-11, coordinator)

- LP-CODE-REVIEW round 2: **APPROVE**. QL-TEST-COVERAGE round 2: **ADEQUATE**. Both reviewed d2b66f0e, f6f9716c, 244e9c1e and 67e3637c.
- **Stamp scope (QL A1, LP B).** The freshness stamp covers `native/src/course/`, `src/core/course/`, `tools/course_equivalence.gd`, `tools/legacy_test_bake.gd`, `tools/parity/course_equivalence.json` and `assets/data/core/course_build_settings.tres`. It does not cover `src/core/collision/` and `native/src/collision/` (the builder and the oracle's `CollisionBootCheck.checked_query` use them), the extracted track JSONs in `build/legacy_tracks/` (gitignored), the frozen golden CSVs, or the built DLL (guarded separately by `native_test_guard`). A change there leaves the retained runs green while out of date. Follow-up: add the two collision folders and the input JSONs to `STAMP_DIRS` / `STAMP_FILES` the next time the oracle runs are re-made (adding them now would itself stale every retained run).
- **Doc comments in `tools/course_equivalence.gd` (LP A, low).** `## True when every id ... is in RELAXABLE.` sits above `stamp()` and `## Percentiles reported.` above the `STAMP_DIRS` comment. Not moved now: the file is a stamp input, so any edit stales every retained run. Fix with the same follow-up.
- **Castle `mesh.slope` in regression.sh (QL A3).** `track_check_mesh` on Castle FAILs `mesh.slope` at route main sample 767, lateral -/+9 m, 85 deg. Owner: story 069 AC10 (the story 035 mesh track_check re-run now that `ground_max_slope_deg` exists). Not a story 034 criterion; trace compare IDENTICAL on every golden.
- **Owner decisions at close:** (1) AC2's tolerance gates the solo traces only; bot traces are classified by diagnosis. (2) Dungeon AC1 (and AC10 on the HEAD builder) deferred to story 061; the tripwire test turns red when 061 changes the five gates. *Superseded by owner decision D14 (2026-12-11): fixed in this story by Dungeon's checkpoint override; Dungeon AC1 and AC10 PASS at HEAD and the tripwire is replaced (section "D14" below).*

## D14 (owner decision 2026-12-11)

The owner's own decision: story 034 fixes Dungeon Depths itself (not story 061), by an explicit per-track data override
that moves checkpoint 2's key to its fork gate and checkpoint 8's key to its merge gate. All runs below are in the main
checkout (`lanes/d14/run_header.txt`), each Godot run inside the Godot lock, every gdUnit run with `--continue`.

**The row** (`tools/parity/course_equivalence.json` `legacy_waivers.checkpoint_s_override.dungeon_depths`, with reason
and decision strings): `set` {1: 210.71128845214844, 8: 1014.0576171875}, `frozen` {1: 219.1204376220703, 8:
986.0419311523438}. Index 1 is the owner's checkpoint 2. Index 8 is the checkpoint behind key gate 175 / 260, the one
that failed at fork 144. The values are the exact main-vertex s from the extracted JSON's main `cumulative`: vertex 169
is fork 36's own gate at HEAD (s 210.711, the last main gate before the halls' s_in 214.461, not s_in itself). Vertex
812 is the lava_gap merge gate (gate 181 at HEAD, s 1014.058, the first main gate after s_out 1013.807). The gate numbers at HEAD are in
`lanes/d14/before/dungeon_gates_head.txt` and the after-state in `lanes/d14/dungeon_gates_d14.txt` (both printed by
`lanes/d14/d14_gates.gd.txt`, run from `build/d14/`): gate 36 is now
FORK + KEY (group 72), gate 179 KEY (group 358) is the lava_gap merge, and no hall branch key gate is left. The lava_gap
branch keeps one key gate (239, index 7, s 876.48), which passes the check.

**Code** (7adae546). `tools/legacy_test_bake.gd` `checkpoint_doc(doc, track_id, waivers)` returns the doc the course
half authors from. A track with no row (Castle, a fixture's empty id) gets the doc back unchanged. The listed track
gets a shallow copy with `checkpoint_s` replaced. The JSON on disk, the frozen track and golden s are not changed.
The whole table is checked on every call, and a bad row sets `CourseBuild.problem` (plus `push_error`), so nothing is
built. Refused rows: a key that is not a frozen legacy track, an empty reason, empty / non-integer / non-numeric
`set`, `frozen` indices that differ from `set`. For the built track's row it also refuses an index out of range,
a `frozen` s that is not the extracted checkpoint (0.001 m), and checkpoints that are not strictly ascending inside
(0, main_length). `build_course` applies it and records `checkpoint_override` in the stats (Dungeon only).
`tools/course_equivalence.gd`'s `--measure-despite` rebuild now passes the track id, so the override also holds there.

**AC1, Dungeon at HEAD** (`lanes/d14/oracle/`, exit 0, `PASS course_equivalence: 0 failure(s)`): 27 CourseBuilder lines,
none FAIL or NOT_ASSESSED. **`lane_key_separation` PASS.** Stats: gates 260 (was 263), key_gates 11 (was 14), main
186, branch 74. The 4 native respawn repairs are the same mine_rail gates as in the D6 run, renumbered 226-229.

**AC2, Dungeon** (solo gated at 3.22 m): solo bike 2.255 m, solo cart 0.709 m, bots 18.528 m (not gated). Laps
exact on every trace. **Every number is identical to the D6 run of record** (`lanes/fresh_dungeon_d6/oracle/summary.json`,
same max raw / normalised / p99 to the last digit; lap_length_built 1095.9225 both): moving two key gates changes no s.

**AC10** (`lanes/d14/three_laps/`). Dungeon: laps **1, 2, 3, 4** at ticks 240 / 2860 / 5468 / 8074, rejected_crossings
0, distance never decreases: **PASS** (the same ticks as the D6 run). Castle: PASS, laps 1-4.

**Castle identical.** `cmp` of every Castle oracle file, D14 against `lanes/fresh_head/oracle/`:
`castle_circuit_build.txt`, `bots_castle_circuit.json`, `bots_castle_circuit_ticks.csv`, `solo_castle_circuit_bike.json`,
`solo_castle_circuit_bike_ticks.csv`, `solo_castle_circuit_cart.json` and `solo_castle_circuit_cart_ticks.csv` are byte
IDENTICAL. In `summary.json` the Castle track entry is equal. The stamp differs only in the three files of 7adae546.
`three_laps_castle_circuit.json` differs only in its stamp lines. Story 035's four Castle tool outputs are identical
except for their header and stamp lines (`lanes/d14/before/tool_*.txt` against `core-rebuild-story-035/tool/`).

**Tests.** `tests/unit/course/legacy_checkpoint_override_test.gd` (new, 5 tests on built tables: listed indices only,
unlisted tracks byte-identical, absent table, ascending refusal, bad rows refuse). In
`tests/integration/course/generator_course_equivalence_test.gd`, both tracks now read `lanes/d14/` with no accepted
stamp difference: the D6 exception (`D6_BUILDER_FILES` / `ACCEPTED`) is removed. The story-061 tripwire became
`test_real_tracks_at_head_dungeon_builds_with_lane_key_separation_passing_under_the_d14_override`. There are two new
tests: `test_d14_checkpoint_override_row_lists_only_dungeon_indices_1_and_8_with_a_reason` and
`test_fixture_course_is_byte_identical_with_and_without_the_checkpoint_override_for_an_unlisted_track`. The second
compares the packed native course bytes with and without the shipped table, plus a listed row that must change them.
`tests/unit/course/fork_lane_fixtures.gd` `DUNGEON_DEPTHS` was re-measured from the D14 run: forks 36 / 83 / 143,
merges 50 / 108 / 179 (was 36 / 84 / 144 and 51 / ...). In `tests/integration/course/mesh_track_check_test.gd`, only
the Dungeon tripwire changed. It became `test_dungeon_passes_every_builder_and_mesh_line_under_the_d14_checkpoint_override_in_fresh_retained_output`;
the Dungeon builder PASS count went 26 -> 27 and its standing gap became gates 185 -> 0. Watched failing first:
the before runs (`lanes/d14/before/`) of the new unit suite and the equivalence suite fail (exit 105, the API did not
exist yet). The first gate run of the equivalence suite also failed the new Dungeon test on a real defect of the test
(JSON indices read as floats; fixed, `gates/integration_course_after_fix.txt`).

**Mesh track_check on Dungeon** (story 035 `tool/dungeon_depths.txt`, re-run): now that a course is built, every mesh line
is assessed. `RESULT PASS`: 35 PASS, 2 WARN, **0 FAIL**, 0 NOT_ASSESSED. The new WARN is `mesh.step_up_road`: 6 of 24452
off-line road sample steps rise over 0.5 m (main samples 17, 411, 700 x2, 927, +1; up to 8.3 m within one sample, "on an
authored track put them on the wall layer"). The other WARN is the standing `mesh.main_gate_gap`, gates 185 -> 0, 51.5 m.
The four Castle tool outputs were re-run because their stamp hashes `legacy_test_bake.gd`. Their bodies are unchanged.

**Mutation (`lanes/d14/mutation/`).** Each mutant was applied to `tools/legacy_test_bake.gd`, tested and restored in
one lock hold. Afterwards `cmp` showed the file equal to the installed copy, and the restored suite passed 5/5.

| Mutant | Edit | Killed by | Result |
|---|---|---|---|
| MC1 override ignored | `if not rows.has(track_id)` -> `if true` | `test_checkpoint_override_replaces_only_the_listed_indices_of_the_listed_track` (and the ascending / bad-row tests) | KILLED (15 failures) |
| MC2 applied to Castle too | an unlisted track takes the first row | `test_checkpoint_override_leaves_every_unlisted_track_byte_identical`; in the suite `test_d14_checkpoint_override_row_lists_only_dungeon_indices_1_and_8_with_a_reason`, `test_fixture_course_is_byte_identical_...` | KILLED |
| MC3 ascending check removed | the `s <= cps[k - 1]` clause dropped | `test_checkpoint_override_that_breaks_strict_ascending_order_is_refused` | KILLED (only that test) |

**Gates (`lanes/d14/gates/`, `exits.txt`).**

| Gate | Result |
|---|---|
| parse (6 changed scripts) | exit 0 |
| unit `res://tests/unit` | 1639 / 0 failures, exit 0 |
| integration course | first run 55 cases, 1 failure (the float/int defect above); after the fix **55 / 0, exit 0** (equivalence suite 15/15 in it; `integration_course_after_fix.txt`, parse exit 0 `parse_after_fix.txt`) |
| mesh_track_check suite | 30 / 0, exit 0 |
| integration race | 54 cases, 0 failures, 6 skipped |
| integration pipeline | 155 cases, 17 failures, all in story 042/069 `castle_bootstrap_test` / `castle_import_rules_test`: "stale evidence" of the story-042 run of record. Its input stamp hashes `tools/legacy_test_bake.gd` and `tools/parity/course_equivalence.json` (this change), and story 069's uncommitted edits (`tools/legacy_blend_source.gd`, the blend) were changing it in the same tree. The run of record is story 042/069's to re-make after 7adae546. It was not re-run here. |
| `tools/build_native.sh --check`, `tools/core_greps.sh` | exit 0, exit 0 |
| `tools/regression.sh` | RESULT FAIL, 1 of 11: `track_check_mesh castle_circuit` (the known Castle `mesh.slope` FAIL at sample 767, story 069 AC10). **`track_check_mesh dungeon_depths` now PASSES.** Trace compare vs golden PASS (golden 49451054...6226 unchanged, never re-captured). Every other check PASS. |

**Not done here.** The stamp-scope follow-up from the close-out notes (collision folders and input JSONs in
`STAMP_DIRS` / `STAMP_FILES`) and the two misplaced doc comments in `tools/course_equivalence.gd` were left as they are,
to keep D14 to the override. They are still open.
The review receipts in `stamp.txt` (round 2) name `tools/course_equivalence.gd`, the equivalence test and
`fork_lane_fixtures.gd`, and D14 changed all three. The D14 changes (7adae546, a7003a42) have not been reviewed, so
`stamp.txt` was not re-stamped.
