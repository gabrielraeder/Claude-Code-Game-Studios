# Story 032: CourseProgress lap rule, respawn and grid

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: Course Data AC13; ADR-0004 Validation Criteria (lap rule, `relocate`, respawn, grid)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Lap rule.** Every frozen `LapCounter` case is ported: forward laps; reversing over the line and back (no extra lap); an illegal cut missing a key group (refused, `rejected_crossings` +1, recoverable); a legal shortcut crossing the shared key groups (counted); invalid wraps undone by reversing (ADR-0004 Validation Criteria).
- [x] **Reverse over the line.** `lap` goes n -> n - 1 -> n, `max_lap` is unchanged, and no new lap is emitted (Course Data AC13).
- [x] **Respawn and relocate.** The respawn pose is never ahead of `safe_gate`, the fallback is on main, `lap` is unchanged, and `relocate` keeps the key state (ADR-0004 Validation Criteria).
- [x] **Grid.** The 12 grid karts start at lap 0, and the first crossing gives lap 1 (ADR-0004 Validation Criteria).

---

## Implementation Notes

- Read `src/legacy/test_track/lap_counter.gd` as reference only; nothing imported.
- From story 030 / ADR-0004 §9 (2026-12-04): the QA cases must cover the runtime half of the gate-0 wrap test: a kart whose safe gate is gate 0 on lap n respawns at the gate's wrapped default respawn (behind the line); its lap stays n, its distance does not increase, `max_lap` is unchanged, and its next forward crossing of the line earns no lap (the key groups were not crossed). The wrap allowance covers every group-0 gate (owner decision 2026-12-04).
- From the story 030 engine check: the builder references `CourseBuildContext`, `CourseAuthoring` and `CourseCheckLine` by `class_name`; ADR-0005 NV-15 (fresh clone, empty class cache) is the risk — the pipeline stories (039/041) must confirm the baker loads them by `preload` path or survive a fresh clone.
- From story 031 (2026-12-05, LP review L5): an off-course kart recovered by a search (local or full) does not go through the lap rule, so a recovery across the line leaves `lap` and `key_next` stale and smoothing then drags `distance` towards the new sector's raw value; a legitimate recovery is a respawn through `relocate`. Story 032 decides whether a search recovery across the line must run the lap rule.
- Story 032 revise (QL Q9): the frozen LapCounter's other items (lap times, `lap_completed`, `finished`, `lap_target`, `best_lap`, `total_time`) belong to Lap & Position, story 051; this story ports the lap rule and `max_lap` only.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 051: Lap & Position and Fall & Respawn on a real track.

---

## Files

*Changed by `/dev-story` (2026-12-05). ADR-0007 section 1 puts CourseProgress in the native `dogworks_core` core, so the planned `src/core/course/course_progress.gd` is superseded.*

- `native/src/course/course_tables.h` / `course_tables.cpp`: schema 2 (respawn and grid tables, validation, respawn order check), `max_lap` and `new_lap`, `line_forward` / `line_backward`, the search-recovery line rule, `respawn_index`, `respawn_progress`, `relocate_search`, `init_grid_progress`
- `native/src/course/course_runtime.h` / `course_runtime.cpp`: bound `respawn_index`, `respawn_pose`, `respawn_sector`, `respawn`, `relocate_search`, `init_grid_progress`, `respawn_count`, `GRID_SLOTS`
- `native/src/course/course_progress.h` / `course_progress.cpp`: `get_max_lap`, `was_new_lap`
- `src/core/course/course_data.gd`: `pack_native()` schema 2 (`NATIVE_SCHEMA_VERSION` 2)
- `tests/unit/course/course_progress_test.gd`: schema 2 key pins, respawn and grid fixtures, the full-search test held at 30 degrees
- `tests/unit/course/course_laps_respawn_test.gd` (new, 22 tests)
- `production/qa/evidence/core-rebuild-story-032/` (gates, mutation pass)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_laps_respawn_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-031-course-progress-cursor.md`
- Unlocks: `production/epics/core-rebuild/story-033-race-ranking-and-progress-budget.md`, `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-05): (1) the refused-crossing wiggle takes option (a): the undo restores `key_next` from `refused_key_next`, so a kart that reverses over the line after a refused crossing must cross the missed key again before the lap counts; one saved field means stacked refusals restore `key_next` 0, a limit pinned by `test_stacked_refusals_restore_key_next_0_the_single_field_limit`. This is a deliberate change from the frozen game's rule, implemented in c581857, and ADR-0004 v3.4 §5 and GDD course-data 0.2 §3.3.2 were amended to match (commit a22e5af); (2) the `pack_native` schema v2 (respawn and grid tables) is approved; (3) `max_lap` and the per-tick `new_lap` are held by `CourseProgress`, and Lap & Position consumes them; the docs were amended to match (commit a22e5af); (4) revise item 17 (moving the shared course test helpers out of `course_progress_test.gd`) was skipped for cost, and revise item 4 (respawn refusals named after the calling method) has no automated test because gdUnit cannot capture engine error text; the names show in the test logs.
**Test Evidence**: tests/unit/course/course_laps_respawn_test.gd (31 tests, at least one per criterion: lap rule `test_forward_laps_from_the_grid_give_lap_1_2_3_4_at_four_crossings`, `test_an_illegal_cut_missing_a_key_is_refused_undone_by_reversing_and_recoverable`, `test_a_legal_shortcut_crossing_the_shared_key_groups_counts_the_lap`, `test_two_refused_crossings_need_two_reverses_before_the_lap_lowers`, `test_refused_crossing_wiggle_earns_no_lap_until_the_missed_key_is_crossed`; reverse over the line `test_reverse_over_the_line_and_forward_again_goes_n_n_minus_1_n_with_no_new_lap`; respawn and relocate `test_respawn_uses_the_safe_gate_respawn_never_ahead_of_it_and_keeps_lap_and_keys`, `test_fallback_respawn_is_on_main_and_a_main_respawn_is_its_own_fallback`, `test_relocate_search_places_by_full_search_and_keeps_lap_and_keys`, `test_gate0_wrapped_respawn_keeps_lap_and_distance_and_the_next_crossing_earns_no_lap`; grid `test_every_grid_slot_starts_at_lap_0_and_its_first_crossing_gives_lap_1`, `test_each_grid_slot_is_placed_at_its_own_pose_and_rows_step_back`); production/qa/evidence/core-rebuild-story-032/: wiggle_final_unit_summary.txt (1438/1438, 53/53 suites, 0 failures; all 31 tests of this suite PASSED in wiggle_final_unit.txt), wiggle_final_regression.txt (10/10, including native_negative and the trace compare against golden), wiggle_final_core_greps.txt, wiggle_final_exit_safety.txt, wiggle_final_check.txt, wiggle_final_parse.txt, wiggle_final_codes.txt (every gate 0), mutation/summary.txt (first pass, 17/17 killed), revise_mutation/summary.txt (19/19 killed by named tests), wiggle_mutation/summary.txt (4/4 killed), each followed by a clean rebuild. Golden hash 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged. Commits 80f72b4, 0827dc7, c581857.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW), qa-lead (QL-TEST-COVERAGE) and engine check by godot-gdextension-specialist; their findings were closed in the revise 0827dc7, and the wiggle question they raised was decided by the owner and closed in c581857

## Calls beyond the design
- `pack_native` schema 1 -> 2 (`src/core/course/course_data.gd` `pack_native`, `native/src/course/course_tables.h` `COURSE_SCHEMA_VERSION`): adds `gate_respawn`, respawn origin and basis, respawn sector gate and link, `respawn_fallback`, `grid_origin` and grid sector gate and link; no stored `CourseData` field changed · kept 2026-12-05
- Respawn poses packed as origin plus basis columns, so `respawn_pose()` returns the `CourseData` pose bit for bit; the grid packs origins only, since callers read the grid pose from `CourseData.grid_pose_at` (`course_data.gd` `pack_native`) · kept 2026-12-05
- Search recovery across the line (story 031 L5; `course_tables.cpp` `recovery_line_rule`): a search still credits no gate it skipped, but when the recovered distance, read with the wrap allowance, differs from the held distance by more than half a lap the line rule runs once in that direction: forward with every key counts the lap, forward with a key missing is refused, backward lowers the lap or undoes a refusal · kept 2026-12-05
- `LINE_JUMP_FRACTION` 0.5 (`course_tables.h`): a named rule constant, the frozen LapCounter's `ds < -L/2` test, not tuning; exactly half a lap is unreachable, so `<` and `<=` are equivalent · kept 2026-12-05
- `max_lap` and the per-tick `new_lap` live in the native `ProgressState` (`course_tables.h`); a fresh `.new()` progress has `max_lap` 1 and grid setup gives 0 · kept 2026-12-05
- Story 031's `test_off_course_holds_progress_and_a_full_search_credits_no_gate` now holds at 30 degrees instead of 20, since its 20 -> 200 degree jump sat exactly on half a lap; the test's intent is unchanged (`tests/unit/course/course_progress_test.gd`) · kept 2026-12-05
- Load-time respawn order check (`course_tables.cpp` `respawn_order_problem`): a line gate whose respawn sector does not end on group 0 is refused, and any other gate whose respawn or fallback has s greater than `gate_s` is refused, so "never ahead of `safe_gate`" is a runtime guarantee · kept 2026-12-05
- `S_TOLERANCE_FLOOR` 1e-3 m and `S_TOLERANCE_ULPS` 4 (`course_tables.h`): `s_tolerance(s)` = max(1e-3, 4 x ulp32(|s|)), used by the `gate_s <= lap_length` and respawn `s <= gate_s` checks; the revise merged story 031's `GATE_S_LAP_TOLERANCE` and the first pass's `RESPAWN_S_TOLERANCE` (both fixed 1e-3 m) into it, so long laps load · kept 2026-12-05
- "Fallback on main" is checked structurally at load: every fallback must be its own fallback, so a fallback never loops; "on main" itself is checked at bake time by story 030's `track_check`, since the runtime cannot see route kinds (`course_tables.cpp`; the first pass's `respawn_tables_problem` was split by the revise into `respawn_sizes_problem`, `respawn_rows_problem` and `gate_respawn_problem`) · kept 2026-12-05
- Grid validation requires exactly 12 poses, each in a sector that ends on group 0, so the first crossing always gives lap 1 (`course_tables.cpp` `grid_tables_problem`) · kept 2026-12-05
- `relocate_search` accepts the best finite full-search sector even beyond `lost_distance`, and the next progress tick marks the kart off course; it refuses only a non-finite position or all-degenerate sectors (`course_tables.cpp` `relocate_search`) · kept 2026-12-05
- `relocate`, and with it respawn and grid setup, keeps story 031's wrong-way reset (`course_tables.cpp` `relocate_progress`) · kept 2026-12-05
- Extra bindings beyond the requested `respawn_pose` / `respawn_sector`: `respawn(p, fallback)` (lookup plus `relocate`), `respawn_index`, `respawn_count` (`course_runtime.cpp`) · kept 2026-12-05
- Bound static `CourseRuntime.s_tolerance(s)` for tools and tests, through which the probes read the real tolerance (`course_runtime.h` / `course_runtime.cpp`) · kept 2026-12-05
- C++ `respawn_progress_at(tables, state, respawn)` (`course_tables.h` / `course_tables.cpp`), so the binding looks the respawn up once; RaceSim can use it later · kept 2026-12-05
- Respawn refusals name the method the caller used, through a private `respawn_lookup(p, fallback, method)` (`course_runtime.h` / `course_runtime.cpp`); not covered by an automated test (see Deviations) · kept 2026-12-05
- The new suite reuses story 031's static fixtures by `preload` of `course_progress_test.gd` rather than duplicating them (`course_laps_respawn_test.gd` `_P`) · kept 2026-12-05
- `refused_key_next` has no GDScript getter; the tests observe the wiggle rule through `key_next` (`course_tables.h` `ProgressState`) · kept 2026-12-05
