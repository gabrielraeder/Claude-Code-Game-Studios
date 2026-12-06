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
