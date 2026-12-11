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
