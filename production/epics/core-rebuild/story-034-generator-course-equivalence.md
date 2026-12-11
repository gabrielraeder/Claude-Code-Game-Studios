# Story 034: Generator-course equivalence oracle

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-11

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 §15 (consumer 1) and Validation Criteria (equivalence); Course Data AC1, AC10
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Consumer 1, course half.** `tools/legacy_test_bake.gd` produces a `CourseAuthoring` from the extractor JSON and calls `CourseBuilder`; Castle Circuit and Dungeon Depths build with no FAIL and no NOT_ASSESSED line (ADR-0004 §15; Course Data AC1).
- [ ] **Equivalence.** On the generator-baked course, `CourseProgress.s` follows the golden traces' `track_s` within a tolerance this story sets and records, and lap counts match exactly (ADR-0004 Validation Criteria).
- [ ] **Three laps.** The story-025 pilot driving the main line for 3 laps gets `lap` 1, 2, 3, 4 at the four crossings, `rejected_crossings = 0`, and `distance` never decreases (Course Data AC10).

---

## Implementation Notes

- Do not start until the owner approves the ADR-0001 §9 amendment (ADR-0004 §15).
- Golden CSV columns: `x`, `z`, `height`, `track_s`, `lap`.

### Coordinator decisions 2026-12-05 (for owner review)

- **D1, first_corner waiver (implemented).** GDD 3.5.5 "first corner >= 60 m" is a proposal for the MVP cup (intent unknown); the frozen tracks turn earlier (Castle gate 7 at s 35.015 m, Dungeon gate 4 at s 21.223 m) and moving the line would break golden s. `tools/parity/course_equivalence.json` `legacy_waivers` lists per track the first_corner_min_m the legacy bake uses (35.0 and 21.2, the measured s rounded down to 0.1 m, so the check still runs and a track whose geometry moved earlier would FAIL). The CourseBuilder / CourseBuildSettings default (60 m) is unchanged. AC1 now passes on both tracks without `--measure-despite`.
- **D2, CourseProgress fork fix (NOT implemented; stopped, needs the owner).** The decision asked for a re-evaluation of the sibling sectors that share the current sector's start gate. That does not reach the real defect: by the time the kart leaves the main corridor the cursor has advanced to a later main gate (Castle 98/99/100 link 0), whose sector has no sibling. Two variants were built and measured (`production/qa/evidence/core-rebuild-story-034/README.md`, `gates_fix/proposed_fork_fix/`): unrestricted, it broke the solo traces (max 5.5 / 14.3 / 7.9 m, over the 3.22 m tolerance); restricted to in-span sectors, the unit tests passed but the oracle numbers were unchanged. A working fix needs a lane concept (the other route between a fork and its merge) in ADR-0004 section 4, so it was stopped. AC2 stays open (bots Dungeon kart 8 lap count; fixture branch drive).

### Coordinator decisions 2026-12-11 (under owner delegation; for owner review)

- **D3, branch-drive expectation follows ADR-0004 v3.5 step 2b (implemented, c29b1cf8).** Past the fork mouth the branch and main corridors overlap for about 10 m; main's outside is 0 there and a tie keeps the current sector, so the cursor stays on main. `test_fixture_branch_drive_stays_on_main_in_the_overlap_then_follows_the_linear_branch_s` asserts: (1) while on main, main's corridor contains the kart, s is main's s and distance is non-decreasing (0.05 m); (2) the switch comes at the edge of the overlap, main outside in (0, one tick's travel]; (3) from the switch on, the linear branch s within 0.05 m (not loosened). Measured: 67 overlap ticks, switch at main outside 0.0615 m; (1) and (2) PASS. (3) failed at 0.409 m in the merge sector (branch gate 80 to main gate 43), from the accepted ADR-0004 interpolation of t between two non-parallel gates, not from lanes.
- **D4, merge-sector bound (implemented in the test; the assertion FAILS, needs a coordinator decision).** On the branch outside the merge sector: 0.05 m against the linear branch s. In the merge sector: distance non-decreasing, and the error against the linear branch s grows by at most (`sector_metric_max` - 1) x the distance travelled in the sector, `sector_metric_max` read from the shipped `track_import_limits.tres` (1.1). Past the merge gate: main s within 0.05 m. Result: branch PASS, distance non-decreasing PASS (0 drops), past the merge PASS (32 ticks, 0.0000 m), the growth bound FAILS by 0.078 m (error 0.278 m after 2.0 m, tick 237). Cause (`production/qa/evidence/core-rebuild-story-034/lanes/d4_merge_sector_diag.txt`): the bound assumes the reference advances 1 per metre, but the linear branch s advances 0.894 per metre (70 m span over the branch arc), so a sector at 1.065 per metre, inside [0.9, 1.1], drifts 0.171 per metre from it. ADR-0005 I18 also exempts branch routes from the metric. Not loosened.
- **D5, corrected merge-sector bound (coordinator decision, 2026-12-11, under owner delegation).** D4's bound assumed the reference s advances 1 per metre; the linear branch s advances r = 0.894 per metre (main's 70 m span spread over the longer branch arc), so D4 measured the reference rate, not our error. Option (a) of the diagnosis: in the merge sector the error may grow by at most max(`sector_metric_max` - r, r - `sector_metric_min`) x the distance travelled, both bounds read from `TrackImportLimits.CORE_PATH`, r measured from the reference itself on each step (the linear branch rate 0.8941 /m on the branch, 1 on main; no literal). The distance non-decreasing check and the 0.05 m check past the merge are kept. Result: the test PASSES, worst excess -0.0139 m (tick 233); mutants r = 1 (excess 0.078 m) and max() reduced to r - `sector_metric_min` (0.437 m) fail it; max() reduced to `sector_metric_max` - r is equivalent on this fixture (r <= 1 on every merge step). Evidence: `production/qa/evidence/core-rebuild-story-034/lanes/d5/`, `lanes/equivalence_suite_d5.txt` (12/12 PASS). TD-029 resolved.
- **D6, lane_key_separation at HEAD (coordinator decision, 2026-12-11, under owner delegation).** Story 069's CourseBuilder check (dc55cef3, lane_key_margin_m 2.0) FAILed the stadium fixture (fork 31, key gates 34 / 71) and Dungeon Depths. The check, its margin and ADR-0004 s13 are unchanged. (b) The fixture is test-authored data, so its second checkpoint moved from 0.45 to 0.49 of the lap (the branch apex, about 36 m past the fork mouth instead of 18 m): lane_key_separation PASSes, the key group is unchanged, the branch geometry is unchanged, the branch gains one plain gate (69-81, so `FIXTURE_STADIUM` in `tests/unit/course/fork_lane_fixtures.gd` gains (81, 0)), and the D3 / D5 numbers are identical (switch tick 67 at 0.0615 m; 29 merge ticks, worst excess -0.0139 m). (c) `tools/course_equivalence.gd` RELAXABLE gains lane_key_separation (the measuring rebuild sets lane_key_margin_m 0.001 m, recorded in measured_with). Dungeon still FAILs at 0.001 m (key gates 38, 188, 204 of fork 36 and 175, 260 of fork 144 overlap the other lane's corridor outright), so Dungeon's equivalence of record stays 61d5ab9d + D5 (native/ byte-identical to HEAD) and Dungeon AC10 cannot run at HEAD; the Dungeon data fix is story 061's. Evidence: `lanes/d6/`, `lanes/three_laps/`. *Superseded for Dungeon by owner decision D14 (2026-12-11): this story fixes Dungeon with a per-track checkpoint override (index 1 on fork 36's gate, index 8 on the lava_gap merge gate); Dungeon builds at HEAD with lane_key_separation PASS and AC10 PASS (evidence README "D14", `lanes/d14/`).*

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 042: the Blender bootstrap of the same tracks.

---

## Files

*Files changed by the implementation (commits de77cd6c, 7de68282, 56f30055).*

- `tools/legacy_test_bake.gd`: the course half (build_course, course_authoring, print_course, `--course-out`).
- `tools/course_equivalence.gd` (new): the equivalence oracle, plus the AC10 `--make-main-line` and `--three-laps` modes.
- `tools/parity/course_equivalence.json` (new): the equivalence tolerance and its derivation.
- D14 (owner decision 2026-12-11): `tools/legacy_test_bake.gd` `checkpoint_doc` and the `legacy_waivers.checkpoint_s_override` row in `tools/parity/course_equivalence.json`; `tests/unit/course/legacy_checkpoint_override_test.gd` (new); `tests/integration/course/mesh_track_check_test.gd` (Dungeon tripwire only; a story 069 file).
- `tests/integration/course/generator_course_equivalence_test.gd` (new): the fixture course in process, plus checks on the retained real-track outputs.
- `production/qa/evidence/core-rebuild-story-034/`: README.md (the equivalence report and branch diagnosis), `oracle/` (the run of record), `three_laps/` (AC10), `analysis/`, `gates/`, `mutation/`.

*Fork lanes, ADR-0004 v3.5 step 2b (commits 7b78be2f, c29b1cf8, 61d5ab9d, de904672, and the D6 / evidence commit):*

- `native/src/course/course_tables.h`, `course_tables.cpp`: derive_lanes at load (fork, merge, lane and per-sector lane tables) and lane_reassign (step 2b) in step_progress.
- `native/src/course/course_runtime.h`, `course_runtime.cpp`: bound `CourseRuntime.fork_lanes()`.
- `tests/unit/course/fork_lane_fixtures.gd` (new): the shared lane tables (ring, Castle, Dungeon, stadium fixture).
- `tests/unit/course/course_progress_test.gd`: 5 lane tests (ring fixture).
- `tests/integration/course/course_progress_bench_test.gd`: the fork bench case.
- `tests/integration/course/generator_course_equivalence_test.gd`: D3 / D4 / D5 branch drive, the two lane-table tests, D6 checkpoint.
- `tools/course_equivalence.gd`: writes fork_lanes; D6 lane_key_separation in RELAXABLE.
- `production/qa/evidence/core-rebuild-story-034/lanes/`: d4, d5, d6, three_laps (AC10 at HEAD), mutation (M1-M4), gates; `stamp.txt`.

*D8 Q1-Q4 (agent 7):*

- `tools/course_equivalence.gd`: `stamp()` (input hashes) written to `summary.json` and `three_laps_<track>.json`.
- `tests/integration/course/generator_course_equivalence_test.gd`: uses `course_fixture_docs.gd`; real-track tests read the newest run per track through `_assert_fresh` (D6 builder files accepted for Dungeon only); story-061 tripwire test.
- `tests/integration/course/course_fixture_docs.gd`: `CHECKPOINT_FRACTIONS` [0.2, 0.49, 0.8] (D6).
- `production/qa/evidence/core-rebuild-story-034/`: `lanes/fresh_head/`, `lanes/fresh_dungeon_d6/`, `lanes/q3/`, `lanes/mutation_q1/`, `lanes/gates_d8/`, `lanes/native_diff_61d5ab9d_head.txt`, `analysis/q3_geo.py`.

## QA Test Cases

*Written at close (2026-12-11, coordinator, from the QL-TEST-COVERAGE round 2 mapping); QL-STORY-READY was not run before implementation.*

- **AC1, both real tracks build with no FAIL:** `test_real_tracks_build_with_no_fail_or_not_assessed` and `test_real_tracks_at_head_dungeon_builds_with_lane_key_separation_passing_under_the_d14_override` (D14; replaced the story-061 tripwire); the override itself: `tests/unit/course/legacy_checkpoint_override_test.gd`, `test_d14_checkpoint_override_row_lists_only_dungeon_indices_1_and_8_with_a_reason`, `test_fixture_course_is_byte_identical_with_and_without_the_checkpoint_override_for_an_unlisted_track`; evidence `lanes/d14/oracle/` (both tracks at HEAD).
- **AC2, equivalence within the tolerance, laps exact:** `test_real_tracks_solo_traces_within_the_recorded_tolerance`, `test_real_tracks_lap_counts_match_exactly`, the fixture branch-drive test (D3/D4/D5) and the lane-table tests; lane unit tests in `tests/unit/course/course_progress_test.gd`; bots over tolerance by diagnosis (`lanes/q3/q3_geo.txt`, README branch sections).
- **AC10, three laps of the main line give laps 1 to 4:** `test_real_tracks_three_main_line_laps_give_laps_one_to_four`; evidence `lanes/d14/three_laps/` (both tracks at HEAD, D14).

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/course/generator_course_equivalence_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-034/`
**D8 (2026-12-11)**: lane unit tests 37/37; mutants M1, M3, M5 (no off-course re-assignment) and M6 (tie `<=`) each killed by a named test (`lanes/mutation_d8/`). Performance: fork bench p95 22 us per tick (gate run; 37 us first run) against the 150 us race-logic row; step 2b scans O(sectors in other lanes) only while outside the corridor and inside the span. See the evidence README "D8 review fixes".
**D8 Q1-Q4 (2026-12-11)**: every real-track test reads a stamped run and fails "stale evidence" on a changed input (Castle: `lanes/fresh_head/` at HEAD; Dungeon: `lanes/fresh_dungeon_d6/`, HEAD with only the pre-dc55cef3 builder files, D6). Dungeon AC10 PASS on that setup (laps 1-4, 0 rejected, no decrease). Story-061 tripwire: Dungeon at HEAD FAILs only lane_key_separation at fork 36 gates 38/188/204 and fork 144 gates 175/260. Suite 13/13; guard mutants MQ1-MQ3 killed; Q3 geometric check: ours 0.02 m from the mine_rail nearest point, golden 18.3 / 18.5 m. See the evidence README "D8 QA-lead items Q1-Q4".
**D14 (owner decision 2026-12-11)**: Dungeon's checkpoint override (`tools/parity/course_equivalence.json` `legacy_waivers.checkpoint_s_override`, applied by `legacy_test_bake.gd` `checkpoint_doc`). At HEAD both tracks build with no FAIL (Dungeon lane_key_separation PASS); Dungeon solo 2.255 / 0.709 m, laps exact, AC10 laps 1-4 PASS, every Dungeon number identical to the D6 run; Castle's oracle outputs byte-identical to `lanes/fresh_head/`. Mutants MC1-MC3 killed (`lanes/d14/mutation/`); gates `lanes/d14/gates/exits.txt`. Dungeon AC1/AC10 are no longer deferred to story 061. See the evidence README "D14".
**Status**: [x] Created and run. Equivalence suite 13/13 PASS (`lanes/gates_d8/equivalence_suite*.txt`); lane unit tests 37/37; mutants M1-M6 and MQ1-MQ3 each killed by a named test (`lanes/mutation/`, `lanes/mutation_d8/`, `lanes/mutation_q1/`); AC10 PASS for Castle at HEAD and for Dungeon on the D6 builder files; gates in `lanes/gates_d8/exits.txt`. Reviews round 2: LP-CODE-REVIEW APPROVE, QL-TEST-COVERAGE ADEQUATE (2026-12-11). D14 (owner decision 2026-12-11): Dungeon builds at HEAD with no FAIL (lane_key_separation PASS), AC2 solo 2.255 / 0.709 m, laps exact, AC10 laps 1-4 PASS; Castle byte-identical; `legacy_checkpoint_override_test.gd` 5 tests, mutants MC1-MC3 killed; gates in `lanes/d14/gates/` (unit 1639/0, course 55/0, regression 10/11 with Castle mesh.slope known). D14 reviews: LP-CODE-REVIEW APPROVE, QL-TEST-COVERAGE ADEQUATE.

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-008-legacy-extractor-and-test-mesh.md`, `production/epics/core-rebuild/story-026-parity-run-rebuilt-kart.md`, `production/epics/core-rebuild/story-033-race-ranking-and-progress-budget.md`; owner approval of the ADR-0001 §9 amendment (ADR-0004 §15)
- Unlocks: `production/epics/core-rebuild/story-035-mesh-track-check.md`

## Completion Notes
**Completed**: 2026-12-11
**Criteria**: all passing on Castle Circuit and Dungeon Depths at HEAD (Dungeon by owner decision D14); AC2's 3.22 m tolerance gates the solo traces only, bot traces are checked for exact laps and explained by diagnosis (owner decision 2026-12-11)
**Deviations**: advisory, logged as TD-030 to TD-034: `checkpoint_doc` 45 lines; checkpoint index/number wording mixed in the `legacy_test_bake.gd` header; two misplaced doc comments in `tools/course_equivalence.gd`; the evidence stamp does not cover the collision folders or input JSONs; Dungeon `mesh.step_up_road` WARN (6 off-line road steps, up to 8.2 m) with no owner yet
**Test Evidence**: `tests/integration/course/generator_course_equivalence_test.gd`, `tests/unit/course/legacy_checkpoint_override_test.gd`, `production/qa/evidence/core-rebuild-story-034/` (README, `lanes/d14/`)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW APPROVE, round 2 and D14), qa-lead (QL-TEST-COVERAGE ADEQUATE, round 2 and D14)

## Calls beyond the design
- D1: the frozen tracks keep their measured first corner (Castle 35.0 m, Dungeon 21.2 m) through `legacy_waivers.first_corner_min_m` in `tools/parity/course_equivalence.json`; new tracks keep the 60 m minimum · kept 2026-12-11
- D3/D5: a kart entering a branch stays on `main` through the ~10 m overlap, then switches; in the merge sector the progress error may grow only within the [0.9, 1.1] metric bounds (`generator_course_equivalence_test.gd` branch-drive test) · kept 2026-12-11
- D6: the test stadium's second checkpoint at 0.49 of the lap instead of 0.45 (`tests/integration/course/course_fixture_docs.gd` `CHECKPOINT_FRACTIONS`) · kept 2026-12-11
- D8: retained evidence is refused when any file it was made from changed (`_assert_fresh`, `tools/course_equivalence.gd` `stamp()`) · kept 2026-12-11
- D14 details: the two Dungeon checkpoints sit exactly on existing gates (s 210.711 and 1014.058); the row records the extracted values (`frozen`) so a re-extracted track refuses it; the override applies on every legacy build path, including the oracle's `--measure-despite` rebuild · kept 2026-12-11
