# Story 031: CourseProgress sector cursor, smoothing, wrong way and off course

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Validation Criteria (sectors, smoothing, wrong way, off course)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Sectors.** The fraction is monotone along a sector, and `s` is continuous at a fork and at a merge (ADR-0004 Validation Criteria).
- [x] **Smoothing.** `distance` never changes by more than `progress_rate_cap × moved + progress_slack` except on a snap event, and is continuous across a valid line crossing (ADR-0004 Validation Criteria).
- [x] **Wrong way.** Set after `wrong_way_distance` of backward travel and cleared after `wrong_way_clear` (ADR-0004 Validation Criteria).
- [x] **Off course.** Progress is held and no gate is credited during a full search; full searches are staggered by slot (ADR-0004 Validation Criteria and Benchmark).

---

## Implementation Notes

- O(1) amortised sector cursor; no per-call scan of a whole route (`architecture.md` rule).
- From story 030 (2026-12-04): measure a point's distance outside a sector per plane, `max(0, -d_a) + max(0, d_b)` (the builder's `_sector_of`), not from `t = d_a / (d_a - d_b)`, which goes negative past both planes of non-parallel gates. The ADR-0004 test "respawning at gate 0's wrapped respawn changes neither progress nor lap" has its runtime half here (story 030 covered the builder half).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 032: laps, respawn and grid.
- Story 033: benchmark.

---

## Files

*Changed by story 031 (native per ADR-0007 section 1: the planned `course_progress.gd` / `route_cursor.gd` became native; RouteCursor is not built here).*

- `native/src/course/course_tables.h`, `native/src/course/course_tables.cpp` (new): tables, tuning, per-kart state, packed validation, the per-tick progress rule
- `native/src/course/course_progress.h`, `native/src/course/course_progress.cpp` (new): `CourseProgress`
- `native/src/course/course_runtime.h`, `native/src/course/course_runtime.cpp` (new): `CourseRuntime` (create, validate_packed, validate_config, reload_config, progress, relocate, sector_of, sector_fraction, sector_outside, dispose)
- `native/src/register_types.cpp`: registers `CourseProgress` and `CourseRuntime`
- `src/core/course/course_data.gd`: `NATIVE_SCHEMA_VERSION`, `pack_native()` (gate tables)
- `src/core/course/course_tuning.gd`: `NATIVE_SCHEMA_VERSION`, `pack_native()`
- `tests/unit/course/course_progress_test.gd` (new)
- `production/qa/evidence/core-rebuild-story-031/` (mutation, final gates)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_progress_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-030-course-builder-routes-spans-invariants.md`
- Unlocks: `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-05): (1) scope change accepted: story 031 brought forward the basic ADR-0004 §5 lap rule (`cross_forward` / `cross_backward`), which the smoothing and snap criteria need, and story 032 then extended it (LapCounter cases, `max_lap`, respawn, grid); (2) the `pack_native` schema is approved, v1 here (`CourseData.pack_native()` gate tables, `CourseTuning.pack_native()`) and v2 in story 032; (3) wrong way is LATCHED: it clears only after `wrong_way_clear` of forward travel since the last backward step, and ADR-0004 v3.4 and GDD course-data 0.2 were amended to match (commit a22e5af); (4) `relocate` resets `back_run`, `forward_run` and `wrong_way` (kept).
**Test Evidence**: tests/unit/course/course_progress_test.gd (30 tests, at least one per criterion: sectors `test_fraction_is_monotone_along_a_sector`, `test_s_is_continuous_through_a_fork_and_a_merge`; smoothing `test_smoothing_clamps_to_rate_cap_times_moved_plus_slack`, `test_distance_moves_at_most_allow_and_is_continuous_across_a_valid_line_crossing`; wrong way `test_wrong_way_sets_at_wrong_way_distance_of_backward_travel`, `test_wrong_way_clears_after_wrong_way_clear_of_forward_travel`; off course `test_off_course_holds_progress_and_a_full_search_credits_no_gate`, `test_full_searches_are_staggered_by_slot`); production/qa/evidence/core-rebuild-story-031/: revise_final_unit_summary.txt (1333/1333, 51/51 suites, 0 failures), revise_mutation/summary.txt (30/30 native mutants killed by their named tests, then restored, rebuild 0, check 0), mutation_revise/ (M13 re-run, killed), revise_final_regression.txt (10/10), revise_final_core_greps.txt, revise_final_exit_safety.txt, revise_final_check.txt, revise_final_parse.txt, revise_final_codes.txt (every gate 0). Commits 047d8db, 0a89523.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 0a89523); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 0a89523 with the backward-walk and recovery tests); engine check by godot-gdextension-specialist: no blocking problems

## Calls beyond the design
- Lap rule brought forward (`native/src/course/course_tables.cpp`, `cross_forward` / `cross_backward`): the full ADR-0004 §5 rule lives here because the smoothing and snap criteria need it; story 032 kept the LapCounter cases and `max_lap` · kept 2026-12-05
- `relocate` built here (`relocate_progress`): sets the cursor, keeps the key state, snaps distance, and resets `back_run`, `forward_run` and `wrong_way`; story 032 kept `respawn_pose`, `respawn_sector`, `init_grid_progress`, `relocate_search` and the respawn rule · kept 2026-12-05
- Not wired into RaceSim: `CourseProgress` / `CourseRuntime` are bound and unit-tested only, since story 024 was editing the setup layout · kept 2026-12-05
- RouteCursor not built: no criterion needs it; the sector cursor is `CourseProgress` (gate, link) · kept 2026-12-05
- Wrap reading (`raw_distance`, ADR-0004 §9 v3.3): in a sector ending on a group-0 gate, a kart with `key_next == 0` and key groups present reads `s - lap_length`, so a respawn behind the line gains no progress; a course with no key groups falls back to the literal ADR reading · kept 2026-12-05
- Wrong way latched (`wrong_way_update`): forward travel lowers `back_run`, but the flag clears only after `wrong_way_clear` metres of forward travel since the last backward step, and that clear zeroes `back_run`; set and clear both use `>=` · kept 2026-12-05
- Snap and held ticks do not feed wrong way (`step_progress`), so a rejected crossing's drop of about one lap cannot set it · kept 2026-12-05
- Lost check inside the walk (`step_progress`): a crossing whose best candidate is beyond `lost_distance` is not crossed and credits nothing, and the kart goes off course; the distance past the candidate's own end gate (or behind its start gate, going backward) is left out, since the walk crosses that gate next · kept 2026-12-05
- Off course is `outside > lost_distance`; exactly `lost_distance` stays on course · kept 2026-12-05
- Searches (`search_around`, `course_tables.cpp`; `LOCAL_SEARCH_LINKS` doc in `course_tables.h`): the local search covers the cursor gate and the gates within 2 links taken either way (the two-way reading is the revise's bug fix); off-course search ties go to the lowest gate, then the lowest link; neither search credits a gate, recovery is smoothed, not snapped; the first off-course tick only holds and searches start on the next tick · kept 2026-12-05
- Stagger is `((tick + slot) mod N + N) mod N == 0`; `tick` and `slot` are extra arguments on the bound `progress` · kept 2026-12-05
- Degenerate sectors (|d_a - d_b| <= 1e-5, matching the builder's `is_zero_approx`) get outside = +inf; non-finite input holds the state and the queries refuse a non-finite position; a negative `moved` reads as 0 · kept 2026-12-05
- A new `CourseProgress` is lap 1, key_next 0, sector (0, 0), distance 0 (a kart just past the line), with no built flag since it owns no server objects · kept 2026-12-05
- `safe_gate` is set whenever `safe` is true, including while off course (the ADR's literal step 7) · kept 2026-12-05
- Extra internal state outputs `forward_run`, `was_snapped`, `was_full_searched`; not snapshot or event fields · kept 2026-12-05
- Packed data (`src/core/course/course_data.gd`, `src/core/course/course_tuning.gd`): `CourseData.pack_native()` (gate tables only, schema v1, axes normalised in GDScript, travel = -basis.z) and `CourseTuning.pack_native()` (schema v1); no stored field changed · kept 2026-12-05
- Tuning goes in through `reload_config(packed) -> String` (ADR-0007 §2), not `create`; `progress` refuses until it is called · kept 2026-12-05
- Load-time checks (`course_tables.cpp` validators): prev/next link consistency, gate 0 in group 0, `gate_s` within [0, lap_length], key group ids above 0 and known, no duplicate or self links · kept 2026-12-05
- Tool and test queries `sector_of`, `sector_fraction`, `sector_outside`; refusals return -1, -1.0 or (-1, -1) · kept 2026-12-05
- Bound safety constants (`course_tables.h`): `MAX_SECTOR_STEPS` 8, `LOCAL_SEARCH_LINKS` 2, `FRACTION_EPSILON` 1e-5, `AXIS_UNIT_TOLERANCE` 1e-3, `AXIS_LENGTH_EPSILON` 1e-12; safety bounds, not tuning · kept 2026-12-05
- `GATE_S_LAP_TOLERANCE` 1e-3 m (`course_tables.h`): a numeric guard for float32 `gate_s` against a double `lap_length` (story 032 later made the loader's slack ulp-scaled) · kept 2026-12-05
- Distance held after a snap that then gets lost (`step_progress`): the lap state shows the rejected crossing while `distance` stays near the old lap's value, and on recovery smoothing drags it down at `allow` per tick, which can add to `back_run` and set wrong way · kept 2026-12-05
- Test tuning fixture (`course_progress_test.gd`): values inside the GDD safe ranges (`lost_distance` 4, wrong way 10 / 5, interval 8); the shipped `.tres` values are unchanged · kept 2026-12-05
- Fork continuity check (`test_s_is_continuous_through_a_fork_and_a_merge`): the change in `s` is measured against the distance driven since the last tick that was not held; at the fork the kart takes main on the tie, is held off course one tick, then the local search finds the branch · kept 2026-12-05
